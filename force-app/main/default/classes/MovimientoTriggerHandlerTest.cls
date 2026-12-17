@IsTest
private class MovimientoTriggerHandlerTest {
  @IsTest
  static void permiteAPSEHastaElSaldo() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');

    Test.startTest();
    insert crearMovimiento(opp, 'APSE', 100, 'USD');
    Test.stopTest();

    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Movimientos__c
        WHERE Oportunidad__c = :opp.Id AND Tipo_de_Movimiento__c = 'APSE'
      ]
    );
  }

  @IsTest
  static void rechazaAPSECuandoSuperaSaldo() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    insert crearMovimiento(opp, 'APSE', 100, 'USD');

    Test.startTest();
    try {
      insert crearMovimiento(opp, 'APSE', 1, 'USD');
      System.assert(false, 'Debió rechazar el APSE que supera el saldo');
    } catch (DmlException e) {
      System.assert(
        e.getMessage().contains('supera el saldo disponible'),
        'Mensaje inesperado: ' + e.getMessage()
      );
    }
    Test.stopTest();

    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Movimientos__c
        WHERE Oportunidad__c = :opp.Id AND Tipo_de_Movimiento__c = 'APSE'
      ]
    );
  }

  @IsTest
  static void rechazaMultiplesAPSEEnMismaTransaccion() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');

    List<Movimientos__c> apses = new List<Movimientos__c>{
      crearMovimiento(opp, 'APSE', 60, 'USD'),
      crearMovimiento(opp, 'APSE', 60, 'USD')
    };

    Test.startTest();
    List<Database.SaveResult> results = Database.insert(apses, false);
    Test.stopTest();

    System.assertEquals(true, results[0].isSuccess());
    System.assertEquals(false, results[1].isSuccess());
    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Movimientos__c
        WHERE Oportunidad__c = :opp.Id AND Tipo_de_Movimiento__c = 'APSE'
      ]
    );
  }

  @IsTest
  static void permiteAPSEConDAPSERestaurandoSaldo() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    insert crearMovimiento(opp, 'APSE', 100, 'USD');
    insert crearMovimiento(opp, 'DAPSE', 100, 'USD');

    Test.startTest();
    insert crearMovimiento(opp, 'APSE', 100, 'USD');
    Test.stopTest();

    System.assertEquals(
      2,
      [
        SELECT COUNT()
        FROM Movimientos__c
        WHERE Oportunidad__c = :opp.Id AND Tipo_de_Movimiento__c = 'APSE'
      ]
    );
  }

  @IsTest
  static void noRevalidaCuandoSoloCambiaCampoNoRelevante() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    Movimientos__c apse = crearMovimiento(opp, 'APSE', 100, 'USD');
    insert apse;

    apse.Observaciones_PB_y_Flows__c = 'Actualización no relevante';
    Test.startTest();
    update apse;
    Test.stopTest();

    System.assertEquals(
      'Actualización no relevante',
      [
        SELECT Observaciones_PB_y_Flows__c
        FROM Movimientos__c
        WHERE Id = :apse.Id
      ]
      .Observaciones_PB_y_Flows__c
    );
  }

  @IsTest
  static void permiteAPSEEnARSSobreComprobanteUSD() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    insert crearMovimiento(opp, 'APSE', 100, 'USD');

    Test.startTest();
    insert crearMovimiento(opp, 'APSE', 5000, 'ARS');
    Test.stopTest();

    System.assertEquals(
      2,
      [
        SELECT COUNT()
        FROM Movimientos__c
        WHERE Oportunidad__c = :opp.Id AND Tipo_de_Movimiento__c = 'APSE'
      ]
    );
  }

  @IsTest
  static void rechazaActualizacionDeAPSEQueSuperaSaldo() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    Movimientos__c apse = crearMovimiento(opp, 'APSE', 100, 'USD');
    insert apse;

    apse.Importe__c = 150;
    Test.startTest();
    try {
      update apse;
      System.assert(false, 'Debió rechazar el APSE actualizado');
    } catch (DmlException e) {
      System.assert(
        e.getMessage().contains('supera el saldo disponible'),
        'Mensaje inesperado: ' + e.getMessage()
      );
    }
    Test.stopTest();
  }

  @IsTest
  static void tieneEnCuentaNotaDeCreditoEnElSaldo() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    insert crearMovimiento(opp, 'NC', 40, 'USD');

    Test.startTest();
    try {
      insert crearMovimiento(opp, 'APSE', 70, 'USD');
      System.assert(false, 'Debió rechazar el APSE que supera el saldo neto');
    } catch (DmlException e) {
      System.assert(
        e.getMessage().contains('supera el saldo disponible'),
        'Mensaje inesperado: ' + e.getMessage()
      );
    }
    insert crearMovimiento(opp, 'APSE', 60, 'USD');
    Test.stopTest();

    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Movimientos__c
        WHERE Oportunidad__c = :opp.Id AND Tipo_de_Movimiento__c = 'APSE'
      ]
    );
  }

  @IsTest
  static void permiteActualizacionDeAPSEQueNoSuperaSaldo() {
    Opportunity opp = crearOportunidad(100, 'USD');
    insert crearMovimiento(opp, 'FC', 100, 'USD');
    Movimientos__c apse = crearMovimiento(opp, 'APSE', 100, 'USD');
    insert apse;

    apse.Importe__c = 50;
    Test.startTest();
    update apse;
    Test.stopTest();

    System.assertEquals(
      50,
      [SELECT Importe__c FROM Movimientos__c WHERE Id = :apse.Id].Importe__c
    );
  }

  private static Opportunity crearOportunidad(Decimal total, String divisa) {
    Account productor = Test_TestUtils.crearProductor();
    Opportunity opp = new Opportunity(
      Name = 'OPP TEST APSE',
      StageName = 'Pedido de Facturacion',
      CloseDate = Date.today(),
      AccountId = productor.Id,
      Divisa_Comprobante__c = divisa,
      N_de_Comprobante__c = 'A-0001-00000001',
      Fecha_Emision_Comprobante__c = Date.today(),
      Total_Comprobante__c = total,
      Saldo_a_Cobrar_Comprobante__c = total,
      Saldo_a_Gestionar__c = total
    );
    insert opp;
    return opp;
  }

  private static Movimientos__c crearMovimiento(
    Opportunity opp,
    String tipo,
    Decimal importe,
    String moneda
  ) {
    return new Movimientos__c(
      Oportunidad__c = opp.Id,
      Cuenta__c = opp.AccountId,
      Tipo_de_Movimiento__c = tipo,
      Importe__c = importe,
      Moneda__c = moneda,
      Tipo_de_Cambio__c = 0,
      Comprobante__c = 'TEST-0001',
      Fecha__c = Date.today()
    );
  }
}
