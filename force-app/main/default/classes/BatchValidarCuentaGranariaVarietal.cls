/**
 * Batch de VALIDACIÓN de camiones varietales (trigo, SE-345 / SE-376).
 *
 * Toma los Movimiento_BolsaTech__c varietales en estado 'Creado' o, para
 * reintentar, los 'Con error' que aún no alcanzaron el máximo de reintentos
 * (Configuracion_Varietal__mdt.Max_Reintentos_Validacion__c). Delega en
 * CuentaGranariaVarietalValidator.validate(). Al terminar encadena el débito
 * lanzando ActualizarCuentaGranariaVarietalBatch y envía email listando cada
 * camión con error y su motivo.
 */
public class BatchValidarCuentaGranariaVarietal implements Database.Batchable<SObject>, Database.Stateful {
  List<String> errors = new List<String>();
  List<String> detalleErrores = new List<String>();

  /**
   * QueryLocator de camiones varietales a validar.
   * - 'Creado': primera validación (siempre entra).
   * - 'Con error': solo si aún no alcanzó el tope de reintentos.
   */
  public Database.QueryLocator start(Database.BatchableContext bc) {
    Integer maxReintentos = obtenerMaxReintentos();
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
          Reintentos_Validacion__c
        FROM Movimiento_BolsaTech__c
        WHERE
          Cultivo_Varietal__c = TRUE
          AND (Estado__c = 'Creado'
          OR (Estado__c = 'Con error'
          AND (Reintentos_Validacion__c = NULL
          OR Reintentos_Validacion__c < :maxReintentos)))
      ]
    );
  }

  /**
   * Valida cada camión del scope, incrementa el contador de reintentos de los
   * que quedan 'Con error' (solo si ya venían de un reintento, no en la
   * validación inicial) y acumula el detalle para el email.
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
      if (m.Estado__c != 'Con error') {
        continue;
      }

      Integer reintentos = m.Reintentos_Validacion__c == null
        ? 0
        : Integer.valueOf(m.Reintentos_Validacion__c);
      if (eraConError.get(m.Id) != null && eraConError.get(m.Id)) {
        reintentos++;
      }
      m.Reintentos_Validacion__c = reintentos;

      String idMbt = m.Name;
      if (String.isNotBlank(m.Codigo_de_Muestra__c)) {
        idMbt += ' (' + m.Codigo_de_Muestra__c + ')';
      } else if (String.isNotBlank(m.CTG__c)) {
        idMbt += ' (CTG ' + m.CTG__c + ')';
      }
      detalleErrores.add(idMbt + ' — ' + m.Resultado__c);
    }

    errors.addAll(
      BatchErrorHelper.getErrors(Database.update(scope, false), scope)
    );
  }

  /**
   * Envía email con el detalle (camión + motivo) y encadena el débito varietal.
   */
  public void finish(Database.BatchableContext bc) {
    String cuerpo = construirCuerpoMail(detalleErrores);
    if (!errors.isEmpty()) {
      cuerpo += '\n\nErrores de sistema:\n' + BatchErrorHelper.getError(errors);
    }

    if (!detalleErrores.isEmpty() || !errors.isEmpty()) {
      BatchErrorHelper.sendEmail(
        cuerpo,
        'Arpov: ' +
          detalleErrores.size() +
          ' MBT de trigo con error — ' +
          Date.today().format()
      );
    }

    // Encadenado: al terminar la validación, dispara el débito varietal.
    Database.executeBatch(new ActualizarCuentaGranariaVarietalBatch(), 200);
  }

  /**
   * Construye el cuerpo del email listando cada camión con error y su motivo.
   */
  @testVisible
  public static String construirCuerpoMail(List<String> detalle) {
    if (detalle == null || detalle.isEmpty()) {
      return '';
    }
    String cuerpo = 'Los siguientes camiones de trigo quedaron en estado "Con error":\n\n';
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
