/**
 * Batch de backfill del CRÉDITO varietal en forma BULKIFICADA (SE-345).
 *
 * Solo recalcula la acreditación (crédito): suma las Toneladas de crédito
 * (Compra SF / Compra HT) y escribe Credito_Variedad__c en Detalle_Variedad_CG__c.
 * El saldo por variedad queda igual al crédito (sin débito) y Saldo_Cuenta__c
 * queda como la suma del crédito de sus sub-cuentas. Recomendado para volúmenes altos.
 */
public with sharing class RecalcularCreditoVarietalBulkBatch implements Database.Batchable<SObject>, Database.Stateful {
  private static final String ORIGEN_COMPRA_SF = EstadoVarietal.ORIGEN_COMPRA_SF;
  private static final String ORIGEN_COMPRA_HT = EstadoVarietal.ORIGEN_COMPRA_HT;
  private static final String TIPO_COMPRA_FUTURA = 'Futura';
  // SE-428: reglas centralizadas en EstadoVarietal.
  private static final Set<String> ORIGENES_CREDITO = EstadoVarietal.ORIGENES_CREDITO;
  private static final Set<String> ORIGENES_SIN_PENDIENTE = EstadoVarietal.ORIGENES_SIN_PENDIENTE;
  private static final Set<String> ORIGENES_CREDITO_CON_SIGNO = EstadoVarietal.ORIGENES_CREDITO_CON_SIGNO;
  private static final Set<String> ETAPAS_VARIETALES = EstadoVarietal.ETAPAS_CREDITO_COMPRA;

  private Integer cuentasProcesadas = 0;
  private Integer errores = 0;

  /**
   * QueryLocator de cuentas varietales (cultivo configurado, p.ej. TRIGO)
   * con productor y cultivo.
   */
  public Database.QueryLocator start(Database.BatchableContext bc) {
    String tecnologia = CuentaGranariaVarietalCreditoService.obtenerTecnologiaVarietal();
    List<String> nombres = new List<String>();
    for (
      String nombre : CuentaGranariaVarietalCreditoService.obtenerCultivosVarietales()
    ) {
      nombres.add('\'' + String.escapeSingleQuotes(nombre) + '\'');
    }
    String inClausula = nombres.isEmpty() ? '\'\'' : String.join(nombres, ',');
    String consulta =
      'SELECT Id, Productor__c, Cultivo__c, Campania__c FROM Cuenta_Granaria__c ' +
      'WHERE Tecnologia__c = \'' +
      String.escapeSingleQuotes(tecnologia) +
      '\' AND Productor__c != NULL AND Cultivo__c != NULL ' +
      'AND Cultivo__r.Name IN (' +
      inClausula +
      ')';
    return Database.getQueryLocator(consulta);
  }

  /**
   * Recalcula el crédito de todas las cuentas del scope en bloque:
   * crédito por variedad, persistencia de Credito_Variedad__c y Saldo_Variedad__c
   * (= crédito) en Detalle_Variedad_CG__c, Saldo_Cuenta__c (= crédito total) y
   * vínculo de HT de crédito a su Detalle. No recalcula débito.
   */
  public void execute(
    Database.BatchableContext bc,
    List<Cuenta_Granaria__c> scope
  ) {
    Set<Id> cgIds = new Set<Id>();
    Map<String, Id> cgIdPorClave = new Map<String, Id>();
    Set<Id> productorIds = new Set<Id>();
    Set<Id> cultivoIds = new Set<Id>();
    for (Cuenta_Granaria__c cg : scope) {
      cgIds.add(cg.Id);
      cgIdPorClave.put(
        claveCg(cg.Productor__c, cg.Cultivo__c, cg.Campania__c),
        cg.Id
      );
      productorIds.add(cg.Productor__c);
      cultivoIds.add(cg.Cultivo__c);
    }

    // Crédito por variedad (desde Toneladas de crédito).
    Map<String, Decimal> creditoPorClave = new Map<String, Decimal>();
    for (Tonelada__c tn : [
      SELECT
        Productor__c,
        Cultivo__c,
        Campania__c,
        Variedad__c,
        Cantidad_con_Signo__c,
        Etapa__c,
        Origen__c
      FROM Tonelada__c
      WHERE
        Productor__c IN :productorIds
        AND Cultivo__c IN :cultivoIds
        AND Origen__c IN :ORIGENES_CREDITO
        AND ((Origen__c = :ORIGEN_COMPRA_SF
        AND Etapa__c != 'Pendiente'
        AND Cantidad_con_Signo__c > 0
        AND Fecha_Inicio__c <= TODAY)
        OR (Origen__c IN :ORIGENES_CREDITO_CON_SIGNO
        AND Etapa__c != 'Pendiente'
        AND Fecha_Inicio__c <= TODAY)
        OR (Origen__c = :ORIGEN_COMPRA_HT
        AND Etapa__c IN :ETAPAS_VARIETALES
        AND (HT_Id__r.Linea_de_Compra_HT__r.Tipo_de_Compra__c != :TIPO_COMPRA_FUTURA
        OR Fecha_Inicio__c <= TODAY)))
        AND Variedad__c != NULL
    ]) {
      Id cgId = cgIdPorClave.get(
        claveCg(tn.Productor__c, tn.Cultivo__c, tn.Campania__c)
      );
      if (cgId == null) {
        continue;
      }
      Decimal toneladas = tn.Cantidad_con_Signo__c != null
        ? tn.Cantidad_con_Signo__c
        : 0;
      String clave = claveVariedad(cgId, tn.Variedad__c);
      creditoPorClave.put(
        clave,
        (creditoPorClave.get(clave) != null ? creditoPorClave.get(clave) : 0) +
        toneladas
      );
    }

    // Detalles existentes.
    Map<String, Detalle_Variedad_CG__c> detallePorClave = new Map<String, Detalle_Variedad_CG__c>();
    for (Detalle_Variedad_CG__c sc : [
      SELECT Id, Cuenta_Granaria__c, Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Cuenta_Granaria__c IN :cgIds
    ]) {
      detallePorClave.put(
        claveVariedad(sc.Cuenta_Granaria__c, sc.Variedad__c),
        sc
      );
    }

    Set<String> clavesVariedades = new Set<String>();
    clavesVariedades.addAll(creditoPorClave.keySet());

    List<Detalle_Variedad_CG__c> aActualizar = new List<Detalle_Variedad_CG__c>();
    List<Detalle_Variedad_CG__c> aCrear = new List<Detalle_Variedad_CG__c>();
    for (String clave : clavesVariedades) {
      List<String> partes = clave.split('\\|');
      Id cgId = partes[0];
      Id variedadId = partes[1];
      Decimal credito = creditoPorClave.get(clave) != null
        ? creditoPorClave.get(clave)
        : 0;

      if (detallePorClave.containsKey(clave)) {
        aActualizar.add(
          new Detalle_Variedad_CG__c(
            Id = detallePorClave.get(clave).Id,
            Credito_Variedad__c = credito,
            Saldo_Variedad__c = credito
          )
        );
      } else {
        aCrear.add(
          new Detalle_Variedad_CG__c(
            Clave_Varietal__c = clave,
            Cuenta_Granaria__c = cgId,
            Variedad__c = variedadId,
            Credito_Variedad__c = credito,
            Saldo_Variedad__c = credito
          )
        );
      }
    }
    if (!aActualizar.isEmpty()) {
      Database.update(aActualizar, false);
    }
    if (!aCrear.isEmpty()) {
      Database.insert(aCrear, false);
    }

    // Resetear detalles que ya no tienen crédito (crédito y saldo a 0).
    List<Detalle_Variedad_CG__c> aResetear = new List<Detalle_Variedad_CG__c>();
    for (String clave : detallePorClave.keySet()) {
      if (!clavesVariedades.contains(clave)) {
        aResetear.add(
          new Detalle_Variedad_CG__c(
            Id = detallePorClave.get(clave).Id,
            Credito_Variedad__c = 0,
            Saldo_Variedad__c = 0
          )
        );
      }
    }
    if (!aResetear.isEmpty()) {
      Database.update(aResetear, false);
    }

    // Saldo de cuenta = crédito total de sus sub-cuentas (sin débito).
    Map<Id, Decimal> creditoPorCg = new Map<Id, Decimal>();
    for (String clave : creditoPorClave.keySet()) {
      Id cgId = clave.split('\\|')[0];
      creditoPorCg.put(
        cgId,
        (creditoPorCg.get(cgId) != null ? creditoPorCg.get(cgId) : 0) +
        creditoPorClave.get(clave)
      );
    }
    List<Cuenta_Granaria__c> cgsAActualizar = new List<Cuenta_Granaria__c>();
    for (Id cgId : cgIds) {
      Decimal credito = creditoPorCg.get(cgId) != null
        ? creditoPorCg.get(cgId)
        : 0;
      cgsAActualizar.add(
        new Cuenta_Granaria__c(Id = cgId, Saldo_Cuenta__c = credito)
      );
    }
    if (!cgsAActualizar.isEmpty()) {
      Database.update(cgsAActualizar, false);
    }

    // Vincular HT de crédito a su Detalle (para la related list).
    Map<String, Id> detalleIdPorClave = new Map<String, Id>();
    for (Detalle_Variedad_CG__c sc : [
      SELECT Id, Cuenta_Granaria__c, Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Cuenta_Granaria__c IN :cgIds
    ]) {
      detalleIdPorClave.put(
        claveVariedad(sc.Cuenta_Granaria__c, sc.Variedad__c),
        sc.Id
      );
    }
    List<Hectareas_Tecnologicas__c> htsAActualizar = new List<Hectareas_Tecnologicas__c>();
    for (Hectareas_Tecnologicas__c ht : [
      SELECT
        Id,
        Productor__c,
        Cultivo__c,
        Campania__c,
        Variedad__c,
        Detalle_Variedad_CG__c
      FROM Hectareas_Tecnologicas__c
      WHERE
        Productor__c IN :productorIds
        AND Cultivo__c IN :cultivoIds
        AND Origen__c IN :ORIGENES_CREDITO
        AND Signo__c = 1
        AND Variedad__c != NULL
    ]) {
      Id cgId = cgIdPorClave.get(
        claveCg(ht.Productor__c, ht.Cultivo__c, ht.Campania__c)
      );
      if (cgId == null) {
        continue;
      }
      Id detalleId = detalleIdPorClave.get(claveVariedad(cgId, ht.Variedad__c));
      if (detalleId != null && ht.Detalle_Variedad_CG__c != detalleId) {
        htsAActualizar.add(
          new Hectareas_Tecnologicas__c(
            Id = ht.Id,
            Detalle_Variedad_CG__c = detalleId
          )
        );
      }
    }
    if (!htsAActualizar.isEmpty()) {
      Database.update(htsAActualizar, false);
    }

    cuentasProcesadas += scope.size();
  }

  /**
   * Log de cierre del batch.
   */
  public void finish(Database.BatchableContext bc) {
    System.debug(
      'RecalcularCreditoVarietalBulkBatch finalizado: cuentas=' +
      cuentasProcesadas
    );
  }

  /**
   * Clave compuesta de una Cuenta Granaria: productor|cultivo|campaña.
   */
  private static String claveCg(Id productor, Id cultivo, Id campania) {
    return String.valueOf(productor) +
      '|' +
      String.valueOf(cultivo) +
      '|' +
      String.valueOf(campania);
  }

  /**
   * Clave compuesta de una sub-cuenta por variedad: cgId|variedadId.
   */
  private static String claveVariedad(Id cgId, Id variedadId) {
    return String.valueOf(cgId) + '|' + String.valueOf(variedadId);
  }
}
