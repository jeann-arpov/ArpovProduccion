public with sharing class MovimientoTriggerHandler extends TriggerHandler {
  private static final String TIPO_APSE = 'APSE';

  public override void beforeInsert() {
    validarAplicacionAPSE((List<Movimientos__c>) Trigger.new, null);
  }

  public override void beforeUpdate() {
    validarAplicacionAPSE(
      (List<Movimientos__c>) Trigger.new,
      (Map<Id, Movimientos__c>) Trigger.oldMap
    );
  }

  private static void validarAplicacionAPSE(
    List<Movimientos__c> nuevos,
    Map<Id, Movimientos__c> oldMap
  ) {
    Set<Id> oppsAValidar = new Set<Id>();
    for (Movimientos__c mov : nuevos) {
      if (
        mov.Tipo_de_Movimiento__c != TIPO_APSE ||
        mov.Oportunidad__c == null
      ) {
        continue;
      }
      if (oldMap != null) {
        Movimientos__c old = oldMap.get(mov.Id);
        if (old != null && !cambioRelevante(mov, old)) {
          continue;
        }
      }
      oppsAValidar.add(mov.Oportunidad__c);
    }

    if (oppsAValidar.isEmpty()) {
      return;
    }

    Map<Id, String> divisaPorOpp = new Map<Id, String>();
    for (Opportunity opp : [
      SELECT Id, Divisa_Comprobante__c
      FROM Opportunity
      WHERE Id IN :oppsAValidar
      FOR UPDATE
    ]) {
      divisaPorOpp.put(opp.Id, opp.Divisa_Comprobante__c);
    }

    Map<Id, Decimal> saldoPorOpp = saldoDisponiblePorOportunidad(
      oppsAValidar,
      oldMap,
      divisaPorOpp
    );

    for (Movimientos__c mov : nuevos) {
      if (
        mov.Oportunidad__c == null || !oppsAValidar.contains(mov.Oportunidad__c)
      ) {
        continue;
      }

      Decimal importeComprobante = importeMonedaComprobante(
        mov,
        divisaPorOpp.get(mov.Oportunidad__c)
      );

      Boolean esAPSERelevante =
        mov.Tipo_de_Movimiento__c == TIPO_APSE &&
        (oldMap == null ||
        oldMap.get(mov.Id) == null ||
        cambioRelevante(mov, oldMap.get(mov.Id)));

      Decimal saldoActual = saldoPorOpp.containsKey(mov.Oportunidad__c)
        ? saldoPorOpp.get(mov.Oportunidad__c)
        : 0;

      if (esAPSERelevante && importeComprobante < 0) {
        Decimal importeAplicado = -importeComprobante;
        if (importeAplicado - saldoActual > 0.005) {
          mov.addError(
            'No se puede aplicar el APSE: el importe (' +
              String.valueOf(importeAplicado) +
              ') supera el saldo disponible de la oportunidad (' +
              String.valueOf(saldoActual) +
              ').'
          );
          continue;
        }
      }

      saldoPorOpp.put(mov.Oportunidad__c, saldoActual + importeComprobante);
    }
  }

  private static Map<Id, Decimal> saldoDisponiblePorOportunidad(
    Set<Id> oppIds,
    Map<Id, Movimientos__c> oldMap,
    Map<Id, String> divisaPorOpp
  ) {
    Map<Id, Decimal> saldoPorOpp = new Map<Id, Decimal>();

    List<Movimientos__c> movimientos;
    if (oldMap == null || oldMap.isEmpty()) {
      movimientos = [
        SELECT
          Oportunidad__c,
          Tipo_de_Movimiento__c,
          Importe__c,
          Moneda__c,
          Tipo_de_Cambio__c
        FROM Movimientos__c
        WHERE Oportunidad__c IN :oppIds
      ];
    } else {
      Id[] idsEnTrigger = new List<Id>(oldMap.keySet());
      movimientos = [
        SELECT
          Oportunidad__c,
          Tipo_de_Movimiento__c,
          Importe__c,
          Moneda__c,
          Tipo_de_Cambio__c
        FROM Movimientos__c
        WHERE Oportunidad__c IN :oppIds AND Id NOT IN :idsEnTrigger
      ];
    }

    for (Movimientos__c mov : movimientos) {
      Decimal importe = importeMonedaComprobante(
        mov,
        divisaPorOpp.get(mov.Oportunidad__c)
      );
      Decimal actual = saldoPorOpp.containsKey(mov.Oportunidad__c)
        ? saldoPorOpp.get(mov.Oportunidad__c)
        : 0;
      saldoPorOpp.put(mov.Oportunidad__c, actual + importe);
    }

    return saldoPorOpp;
  }

  private static Boolean cambioRelevante(
    Movimientos__c nuevo,
    Movimientos__c anterior
  ) {
    return nuevo.Oportunidad__c != anterior.Oportunidad__c ||
      nuevo.Tipo_de_Movimiento__c != anterior.Tipo_de_Movimiento__c ||
      nuevo.Importe__c != anterior.Importe__c ||
      nuevo.Moneda__c != anterior.Moneda__c ||
      nuevo.Tipo_de_Cambio__c != anterior.Tipo_de_Cambio__c;
  }

  private static Decimal importeMonedaComprobante(
    Movimientos__c mov,
    String divisaComprobante
  ) {
    if (mov.Importe__c == null) {
      return 0;
    }

    String tipo = mov.Tipo_de_Movimiento__c;
    Decimal multiplicador = multiplicadorMovimiento(tipo);
    Boolean comprobanteNoARS = divisaComprobante != 'ARS';

    if (
      tipo == 'NCT' ||
      tipo == 'NDT' ||
      (tipo == TIPO_APSE &&
      mov.Moneda__c == 'ARS' &&
      comprobanteNoARS)
    ) {
      return 0;
    }

    if (mov.Moneda__c == 'ARS' && comprobanteNoARS) {
      if (mov.Tipo_de_Cambio__c == null || mov.Tipo_de_Cambio__c == 0) {
        return 0;
      }
      return (mov.Importe__c *
        multiplicador /
        mov.Tipo_de_Cambio__c)
        .setScale(2, RoundingMode.HALF_UP);
    }

    return (mov.Importe__c * multiplicador).setScale(2, RoundingMode.HALF_UP);
  }

  private static Decimal multiplicadorMovimiento(String tipo) {
    if (tipo == null) {
      return 0;
    }
    if (
      tipo == 'FC' ||
      tipo == 'LQ' ||
      tipo == 'ND' ||
      tipo == 'NDT' ||
      tipo == 'NDP' ||
      tipo == 'NDA' ||
      tipo == 'DAP' ||
      tipo == 'DAPSE'
    ) {
      return 1;
    }
    if (
      tipo == 'NC' ||
      tipo == 'NCT' ||
      tipo == 'NCP' ||
      tipo == 'NCA' ||
      tipo == 'AP' ||
      tipo == TIPO_APSE ||
      tipo == 'VA'
    ) {
      return -1;
    }
    return 0;
  }
}
