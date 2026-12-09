/**
 * Servicio de EXPEDIENTES DE NEGATIVOS varietales (SE-345).
 *
 * Abre expedientes para las sub-cuentas (Detalle_Variedad_CG__c) cuyo
 * Saldo_Variedad__c cae por debajo del umbral configurable
 * (Configuracion_Varietal__mdt.Umbral_Apertura_Expediente__c, default -4) y
 * cierra (Finalizado) aquellos cuyo saldo se regularizó (>= umbral).
 */
public with sharing class CuentaGranariaVarietalExpedienteService {
  private static final String ORIGEN_ESCANER = 'Escáner varietal';
  private static final String ORIGEN_BOLSATECH = 'BolsaTech';
  private static final String ORIGEN_CESION = 'Cesión HT';

  /**
   * Resultado del procesamiento: expedientes creados, cerrados y errores.
   */
  public class ResultadoExpedientes {
    public Integer expedientesCreados = 0;
    public Integer expedientesCerrados = 0;
    public Integer errores = 0;
  }

  /**
   * Indica si la apertura/cierre automático de expedientes está habilitado
   * (Configuracion_Varietal__mdt.Habilitar_Expedientes__c).
   */
  @TestVisible
  private static Boolean forzarExpedientesHabilitados = null;

  private static Boolean expedientesHabilitados() {
    if (forzarExpedientesHabilitados != null) {
      return forzarExpedientesHabilitados;
    }
    for (
      Configuracion_Varietal__mdt cfg : Configuracion_Varietal__mdt.getAll()
        .values()
    ) {
      if (cfg.Habilitar_Expedientes__c == true) {
        return true;
      }
    }
    return false;
  }

  /**
   * Ejecuta cierre y apertura de expedientes en un solo paso.
   */
  public static ResultadoExpedientes procesarAperturasYCierres() {
    ResultadoExpedientes resultado = new ResultadoExpedientes();
    if (!expedientesHabilitados()) {
      return resultado;
    }
    resultado.expedientesCerrados = cerrarExpedientesRegularizados();
    resultado.expedientesCreados = abrirExpedientesVarietales();
    return resultado;
  }

  /**
   * Abre expedientes de negativos para sub-cuentas con Saldo_Variedad__c < umbral
   * y sin expediente activo. El nombre sigue la forma EXP-CUIT-Campaña-Variedad.
   * Devuelve la cantidad creada.
   */
  public static Integer abrirExpedientesVarietales() {
    if (!expedientesHabilitados()) {
      return 0;
    }
    Set<Id> subCuentasConExpedienteActivo = obtenerSubCuentasConExpedienteActivo();
    Map<String, Decimal> umbralPorCultivo = obtenerUmbralPorCultivo();
    String campanaAno = obtenerCampanaEnCurso();
    if (campanaAno == null) {
      return 0;
    }
    Set<String> subCuentasConUltimaEntrega = obtenerSubCuentasConUltimaEntrega(
      campanaAno
    );

    List<Expediente_de_Negativos__c> expedientes = new List<Expediente_de_Negativos__c>();
    for (Detalle_Variedad_CG__c sc : [
      SELECT
        Id,
        Variedad__c,
        Variedad__r.Name,
        Variedad__r.Obtentor_Comercializa__c,
        Cuenta_Granaria__c,
        Saldo_Variedad__c,
        Cuenta_Granaria__r.Productor__c,
        Cuenta_Granaria__r.Campania__c,
        Cuenta_Granaria__r.Cultivo__r.Name,
        Cuenta_Granaria__r.Productor__r.N_CUIT__c,
        Cuenta_Granaria__r.Campania__r.Ano__c
      FROM Detalle_Variedad_CG__c
      WHERE
        Saldo_Variedad__c < 0
        AND Cuenta_Granaria__r.Campania__r.Ano__c = :campanaAno
    ]) {
      if (subCuentasConExpedienteActivo.contains(sc.Id)) {
        continue;
      }
      if (
        !subCuentasConUltimaEntrega.contains(
          String.valueOf(sc.Cuenta_Granaria__c) +
            '|' +
            String.valueOf(sc.Variedad__c)
        )
      ) {
        continue;
      }
      Decimal umbral = obtenerUmbralParaCultivo(
        umbralPorCultivo,
        sc.Cuenta_Granaria__r.Cultivo__r.Name
      );
      if (umbral == null || sc.Saldo_Variedad__c >= umbral) {
        continue;
      }
      expedientes.add(
        new Expediente_de_Negativos__c(
          Name = construirNombre(sc),
          Detalle_Variedad_CG__c = sc.Id,
          Cuenta_Granaria__c = sc.Cuenta_Granaria__c,
          Variedad__c = sc.Variedad__c,
          Obtentor__c = sc.Variedad__r.Obtentor_Comercializa__c,
          Campania__c = sc.Cuenta_Granaria__r.Campania__c,
          Cuenta__c = sc.Cuenta_Granaria__r.Productor__c,
          Tipo_expendiente__c = 'EXP',
          Estado_de_la_Etapa__c = 'No empezado',
          Etapa__c = 'Llamar',
          Fecha_Cambio_Etapa__c = Date.today(),
          Saldo_Previo_al_Expediente__c = sc.Saldo_Variedad__c,
          Saldo_Expediente__c = sc.Saldo_Variedad__c,
          Gestionar__c = true
        )
      );
    }

    Integer creados = 0;
    Map<Id, Id> expedientePorSubCuenta = new Map<Id, Id>();
    if (!expedientes.isEmpty()) {
      List<Database.SaveResult> saves = Database.insert(expedientes, false);
      for (Integer i = 0; i < saves.size(); i++) {
        if (saves[i].isSuccess()) {
          creados++;
          Id subCuentaId = expedientes[i].Detalle_Variedad_CG__c;
          if (subCuentaId != null) {
            expedientePorSubCuenta.put(subCuentaId, saves[i].getId());
          }
        }
      }
    }

    vincularToneladasAExpedientes(expedientePorSubCuenta);

    return creados;
  }

  /**
   * Vincula las Toneladas (débito por variedad) de cada sub-cuenta al expediente
   * de negativos recién abierto, para que la Tonelada quede relacionada al EXP.
   */
  private static void vincularToneladasAExpedientes(
    Map<Id, Id> expedientePorSubCuenta
  ) {
    if (expedientePorSubCuenta.isEmpty()) {
      return;
    }
    List<Tonelada__c> aVincular = new List<Tonelada__c>();
    for (Tonelada__c tn : [
      SELECT Id, Detalle_Variedad_CG__c
      FROM Tonelada__c
      WHERE
        Detalle_Variedad_CG__c IN :expedientePorSubCuenta.keySet()
        AND Expediente_de_Negativos__c = NULL
    ]) {
      Id expedienteId = expedientePorSubCuenta.get(tn.Detalle_Variedad_CG__c);
      if (expedienteId != null) {
        aVincular.add(
          new Tonelada__c(Id = tn.Id, Expediente_de_Negativos__c = expedienteId)
        );
      }
    }
    if (!aVincular.isEmpty()) {
      Database.update(aVincular, false);
    }
  }

  /**
   * Cierra (Finalizado) los expedientes varietales cuyo saldo actual ya es >= umbral.
   * Devuelve la cantidad cerrada.
   */
  public static Integer cerrarExpedientesRegularizados() {
    if (!expedientesHabilitados()) {
      return 0;
    }
    Map<String, Decimal> umbralPorCultivo = obtenerUmbralPorCultivo();
    String campanaAno = obtenerCampanaEnCurso();
    if (campanaAno == null) {
      return 0;
    }
    List<Expediente_de_Negativos__c> aCerrar = new List<Expediente_de_Negativos__c>();
    for (Expediente_de_Negativos__c exp : [
      SELECT
        Id,
        Detalle_Variedad_CG__c,
        Detalle_Variedad_CG__r.Saldo_Variedad__c,
        Detalle_Variedad_CG__r.Cuenta_Granaria__r.Cultivo__r.Name
      FROM Expediente_de_Negativos__c
      WHERE
        Detalle_Variedad_CG__c != NULL
        AND Detalle_Variedad_CG__r.Cuenta_Granaria__r.Campania__r.Ano__c = :campanaAno
        AND Estado_de_la_Etapa__c NOT IN ('Finalizado', 'Vencido')
    ]) {
      Decimal saldo = exp.Detalle_Variedad_CG__r.Saldo_Variedad__c;
      Decimal umbral = obtenerUmbralParaCultivo(
        umbralPorCultivo,
        exp.Detalle_Variedad_CG__r.Cuenta_Granaria__r.Cultivo__r.Name
      );
      if (saldo != null && umbral != null && saldo >= umbral) {
        aCerrar.add(
          new Expediente_de_Negativos__c(
            Id = exp.Id,
            Estado_de_la_Etapa__c = 'Finalizado',
            Fecha_de_finalizacion__c = Date.today(),
            Saldo_del_Expediente_al_Cierre__c = saldo
          )
        );
      }
    }

    Integer cerrados = 0;
    if (!aCerrar.isEmpty()) {
      List<Database.SaveResult> saves = Database.update(aCerrar, false);
      for (Database.SaveResult sr : saves) {
        if (sr.isSuccess()) {
          cerrados++;
        }
      }
    }
    return cerrados;
  }

  /**
   * Cierra (Finalizado) los expedientes varietales de un conjunto puntual de
   * sub-cuentas cuyo saldo actual ya es >= umbral. Versión dirigida (barata)
   * para ejecutar de forma síncrona cuando cambia el saldo por un crédito,
   * sin barrer todas las sub-cuentas.
   *
   * @param subCuentaIds Sub-cuentas (Detalle_Variedad_CG__c) a evaluar.
   * @return Cantidad de expedientes cerrados.
   */
  public static Integer cerrarExpedientesRegularizadosPorSubCuentas(
    Set<Id> subCuentaIds
  ) {
    if (subCuentaIds == null || subCuentaIds.isEmpty()) {
      return 0;
    }
    if (!expedientesHabilitados()) {
      return 0;
    }
    Map<String, Decimal> umbralPorCultivo = obtenerUmbralPorCultivo();
    List<Expediente_de_Negativos__c> aCerrar = new List<Expediente_de_Negativos__c>();
    for (Expediente_de_Negativos__c exp : [
      SELECT
        Id,
        Detalle_Variedad_CG__c,
        Detalle_Variedad_CG__r.Saldo_Variedad__c,
        Detalle_Variedad_CG__r.Cuenta_Granaria__r.Cultivo__r.Name
      FROM Expediente_de_Negativos__c
      WHERE
        Detalle_Variedad_CG__c IN :subCuentaIds
        AND Estado_de_la_Etapa__c NOT IN ('Finalizado', 'Vencido')
    ]) {
      Decimal saldo = exp.Detalle_Variedad_CG__r.Saldo_Variedad__c;
      Decimal umbral = obtenerUmbralParaCultivo(
        umbralPorCultivo,
        exp.Detalle_Variedad_CG__r.Cuenta_Granaria__r.Cultivo__r.Name
      );
      if (saldo != null && umbral != null && saldo >= umbral) {
        aCerrar.add(
          new Expediente_de_Negativos__c(
            Id = exp.Id,
            Estado_de_la_Etapa__c = 'Finalizado',
            Fecha_de_finalizacion__c = Date.today(),
            Saldo_del_Expediente_al_Cierre__c = saldo
          )
        );
      }
    }

    Integer cerrados = 0;
    if (!aCerrar.isEmpty()) {
      List<Database.SaveResult> saves = Database.update(aCerrar, false);
      for (Database.SaveResult sr : saves) {
        if (sr.isSuccess()) {
          cerrados++;
        }
      }
    }
    return cerrados;
  }

  /**
   * Sub-cuentas (Detalle_Variedad_CG__c) que ya tienen un expediente varietal
   * activo (no Finalizado ni Vencido).
   */
  private static Set<Id> obtenerSubCuentasConExpedienteActivo() {
    Set<Id> ids = new Set<Id>();
    for (Expediente_de_Negativos__c exp : [
      SELECT Detalle_Variedad_CG__c
      FROM Expediente_de_Negativos__c
      WHERE
        Detalle_Variedad_CG__c != NULL
        AND Estado_de_la_Etapa__c NOT IN ('Finalizado', 'Vencido')
    ]) {
      ids.add(exp.Detalle_Variedad_CG__c);
    }
    return ids;
  }

  /**
   * SE-413 (CES-4a): claves (cgId|variedadId) cuya última transacción de
   * débito vigente (la más reciente por Fecha_Inicio) es una ENTREGA
   * (Escáner varietal o BolsaTech). El expediente se abre solo por entregas:
   * si la última transacción de débito fue una cesión, no abre (aunque exista
   * una entrega anterior).
   */
  private static Set<String> obtenerSubCuentasConUltimaEntrega(
    String campanaAno
  ) {
    Map<String, String> origenUltimoPorClave = new Map<String, String>();
    for (Tonelada__c tn : [
      SELECT Cuenta_Granaria__c, Variedad__c, Origen__c
      FROM Tonelada__c
      WHERE
        Signo__c = -1
        AND Etapa__c != 'Pendiente'
        AND Fecha_Inicio__c <= TODAY
        AND Variedad__c != NULL
        AND Cuenta_Granaria__c != NULL
        AND Cuenta_Granaria__r.Campania__r.Ano__c = :campanaAno
        AND Origen__c IN (:ORIGEN_ESCANER, :ORIGEN_CESION, :ORIGEN_BOLSATECH)
      ORDER BY Fecha_Inicio__c DESC, CreatedDate DESC
    ]) {
      String clave =
        String.valueOf(tn.Cuenta_Granaria__c) +
        '|' +
        String.valueOf(tn.Variedad__c);
      if (!origenUltimoPorClave.containsKey(clave)) {
        origenUltimoPorClave.put(clave, tn.Origen__c);
      }
    }

    Set<String> claves = new Set<String>();
    for (String clave : origenUltimoPorClave.keySet()) {
      String origen = origenUltimoPorClave.get(clave);
      if (origen == ORIGEN_ESCANER || origen == ORIGEN_BOLSATECH) {
        claves.add(clave);
      }
    }
    return claves;
  }

  /**
   * Construye el mapa cultivo -> umbral de apertura de expediente a partir de
   * Configuracion_Varietal__mdt. Cada registro declara uno o más cultivos
   * (Cultivos_Varietales__c, separados por coma) con su umbral.
   *
   * @return Mapa {NOMBRE_CULTIVO_EN_MAYUSCULAS -> Umbral_Apertura_Expediente__c}.
   */
  private static Map<String, Decimal> obtenerUmbralPorCultivo() {
    Map<String, Decimal> umbralPorCultivo = new Map<String, Decimal>();
    for (
      Configuracion_Varietal__mdt cfg : Configuracion_Varietal__mdt.getAll()
        .values()
    ) {
      if (
        cfg.Umbral_Apertura_Expediente__c == null ||
        String.isBlank(cfg.Cultivos_Varietales__c)
      ) {
        continue;
      }
      for (String nombre : cfg.Cultivos_Varietales__c.split(',')) {
        String clave = nombre.trim().toUpperCase();
        if (String.isNotBlank(clave)) {
          umbralPorCultivo.put(clave, cfg.Umbral_Apertura_Expediente__c);
        }
      }
    }
    return umbralPorCultivo;
  }

  /**
   * Busca el umbral de expediente para un cultivo dado en el mapa.
   *
   * @param umbralPorCultivo Mapa cultivo -> umbral.
   * @param cultivoNombre    Nombre del cultivo (se normaliza a mayúsculas).
   * @return Umbral configurado, o null si el cultivo no está configurado.
   */
  private static Decimal obtenerUmbralParaCultivo(
    Map<String, Decimal> umbralPorCultivo,
    String cultivoNombre
  ) {
    if (
      umbralPorCultivo == null ||
      umbralPorCultivo.isEmpty() ||
      String.isBlank(cultivoNombre)
    ) {
      return null;
    }
    return umbralPorCultivo.get(cultivoNombre.trim().toUpperCase());
  }

  /**
   * Devuelve el año de la campaña en curso configurada en
   * Configuracion_Varietal__mdt (campo Campana_Ano__c). Devuelve null si no
   * hay configuración, en cuyo caso no se abren ni cierran expedientes.
   */
  private static String obtenerCampanaEnCurso() {
    for (
      Configuracion_Varietal__mdt cfg : Configuracion_Varietal__mdt.getAll()
        .values()
    ) {
      if (String.isNotBlank(cfg.Campana_Ano__c)) {
        return cfg.Campana_Ano__c;
      }
    }
    return null;
  }

  /**
   * Arma el nombre del expediente: EXP-<CUIT>-<Campaña>-<Variedad>.
   * Sin fallback: los datos (CUIT, campaña y variedad) siempre vienen completos.
   */
  private static String construirNombre(Detalle_Variedad_CG__c sc) {
    return 'EXP-' +
      sc.Cuenta_Granaria__r.Productor__r.N_CUIT__c +
      '-' +
      sc.Cuenta_Granaria__r.Campania__r.Ano__c +
      '-' +
      sc.Variedad__r.Name;
  }
}
