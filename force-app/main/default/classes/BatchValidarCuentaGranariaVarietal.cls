/**
 * Batch de VALIDACIÓN de camiones varietales (trigo/cebada, SE-345 / SE-376).
 *
 * Toma los Movimiento_BolsaTech__c varietales en estado 'Creado' o, para
 * reintentar errores transitorios, los 'Con error' que aún no alcanzaron el
 * máximo (Configuracion_Varietal__mdt.Max_Reintentos_Validacion__c). Los
 * errores de dato pasan directo a 'Con error definitivo' y NO se reintentan.
 * Delega en CuentaGranariaVarietalValidator.validate(). Al terminar encadena
 * el débito lanzando ActualizarCuentaGranariaVarietalBatch y envía email con
 * cada camión en error, su motivo y si queda en reintento o definitivo.
 */
public class BatchValidarCuentaGranariaVarietal implements Database.Batchable<SObject>, Database.Stateful {
  List<String> errors = new List<String>();
  List<String> detalleErrores = new List<String>();
  Integer maxReintentos = 3;

  /**
   * QueryLocator de camiones varietales a validar.
   * - 'Creado': primera validación (siempre entra).
   * - 'Con error': solo si aún no alcanzó el tope de reintentos (transitorio).
   * - 'Con error definitivo' NO se reintenta (queda fuera del scope).
   */
  public Database.QueryLocator start(Database.BatchableContext bc) {
    maxReintentos = obtenerMaxReintentos();
    List<String> cultivos = EstadoVarietal.getCultivosVarietales();
    return Database.getQueryLocator(
      [
        SELECT
          Name,
          Codigo_de_Muestra__c,
          CUIT_Titular__c,
          Cuit_Destinatario__c,
          Peso_Neto__c,
          Fecha_de_Analisis__c,
          Cultivo__c,
          Tecnologia__c,
          CTG__c,
          Estado__c,
          Resultado__c,
          Ingesta__r.Nombre_Archivo__c,
          Reintentos_Validacion__c
        FROM Movimiento_BolsaTech__c
        WHERE
          Cultivo__c IN :cultivos
          AND (Estado__c = 'Creado'
          OR (Estado__c = 'Con error'
          AND (Reintentos_Validacion__c = NULL
          OR Reintentos_Validacion__c < :maxReintentos)))
      ]
    );
  }

  /**
   * Valida cada camión del scope. Los errores de dato quedan en
   * 'Con error definitivo' (no se reintentan). Los transitorios incrementan
   * el contador de reintentos. Acumula el detalle para el email.
   */
  public void execute(
    Database.BatchableContext bc,
    List<Movimiento_BolsaTech__c> scope
  ) {
    Map<Id, Boolean> eraConError = new Map<Id, Boolean>();
    for (Movimiento_BolsaTech__c m : scope) {
      eraConError.put(m.Id, m.Estado__c == 'Con error');
    }

    CuentaGranariaVarietalValidator.validate(scope);

    for (Movimiento_BolsaTech__c m : scope) {
      if (m.Estado__c == 'Con error definitivo') {
        detalleErrores.add(armarDetalle(m) + ' — Con error definitivo');
      } else if (m.Estado__c == 'Con error') {
        Integer reintentos = m.Reintentos_Validacion__c == null
          ? 0
          : Integer.valueOf(m.Reintentos_Validacion__c);
        if (eraConError.get(m.Id) != null && eraConError.get(m.Id)) {
          reintentos++;
        }
        m.Reintentos_Validacion__c = reintentos;
        detalleErrores.add(
          armarDetalle(m) +
            ' — Reintento ' +
            reintentos +
            ' de ' +
            maxReintentos
        );
      }
    }

    errors.addAll(
      BatchErrorHelper.getErrors(Database.update(scope, false), scope)
    );
  }

  /**
   * Envía email con el detalle (camión + archivo + motivo + reintento/definitivo)
   * y encadena el débito varietal.
   */
  public void finish(Database.BatchableContext bc) {
    String cuerpo = construirCuerpoMail(detalleErrores);
    if (!errors.isEmpty()) {
      cuerpo += '\n\nErrores de sistema:\n' + BatchErrorHelper.getError(errors);
    }

    if (!detalleErrores.isEmpty() || !errors.isEmpty()) {
      BatchErrorHelper.sendEmail(
        cuerpo,
        'Ingesta varietal: ' +
          detalleErrores.size() +
          ' MBT con error (' +
          Date.today().format() +
          ')',
        BatchErrorHelper.getDestinatariosErroresVarietal()
      );
    }

    // Encadenado: al terminar la validación, dispara el débito varietal.
    Database.executeBatch(new ActualizarCuentaGranariaVarietalBatch(), 200);
  }

  private static String armarDetalle(Movimiento_BolsaTech__c m) {
    String idMbt = m.Name;
    if (String.isNotBlank(m.Codigo_de_Muestra__c)) {
      idMbt += ' (' + m.Codigo_de_Muestra__c + ')';
    }
    String archivo = String.isNotBlank(m.Ingesta__r.Nombre_Archivo__c)
      ? m.Ingesta__r.Nombre_Archivo__c
      : '—';
    return idMbt + ' — archivo: ' + archivo + ' — ' + m.Resultado__c;
  }

  /**
   * Construye el cuerpo del email listando cada camión con error y su motivo.
   */
  @testVisible
  public static String construirCuerpoMail(List<String> detalle) {
    if (detalle == null || detalle.isEmpty()) {
      return '';
    }
    String cuerpo = 'Los siguientes camiones varietales quedaron en error:\n\n';
    for (String linea : detalle) {
      cuerpo += ' - ' + linea + '\n';
    }
    return cuerpo;
  }

  /**
   * Máximo de reintentos desde Configuracion_Varietal__mdt (default 3).
   */
  private static Integer obtenerMaxReintentos() {
    List<Configuracion_Varietal__mdt> cfgs = Configuracion_Varietal__mdt.getAll()
      .values();
    if (cfgs.isEmpty()) {
      return 3;
    }
    Configuracion_Varietal__mdt cfg = cfgs[0];
    return cfg.Max_Reintentos_Validacion__c != null
      ? Integer.valueOf(cfg.Max_Reintentos_Validacion__c)
      : 3;
  }
}
