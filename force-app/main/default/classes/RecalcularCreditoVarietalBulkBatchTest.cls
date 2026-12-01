/**
 * Test del backfill bulkificado de crédito (RecalcularCreditoVarietalBulkBatch):
 * 5 HT x 4 t = crédito de 20 t (no recalcula débito ni saldo).
 */
@isTest
private class RecalcularCreditoVarietalBulkBatchTest {
  @isTest
  static void testRecalculaCreditoYSaldo() {
    Test_TestUtils.disableFlows();

    Cultivo__c cultivo = Test_TestUtils.crearCultivo('TRIGO', 1, true);
    Campana_Agricola__c campana = Test_TestUtils.crearCampanaAgricola(
      '2025',
      cultivo,
      Date.today().addDays(-10),
      Date.today().addDays(10),
      '2025 - TRIGO',
      true
    );
    Account productor = Test_TestUtils.crearProductor();

    Variedad__c variedad = new Variedad__c(
      Name = 'TIPABULK',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert variedad;

    Linea_de_Compra_HT__c linea = [
      SELECT Id
      FROM Linea_de_Compra_HT__c
      WHERE Tipo_de_Compra__c = 'Disponible'
      LIMIT 1
    ];

    Test.startTest();

    Hectareas_Tecnologicas__c ht = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
      Origen__c = 'Compra HT',
      Cantidad__c = 5,
      Signo__c = 1,
      Valor_Conversion__c = 4000,
      Biotecnologia__c = 'Convencional',
      Etapa__c = 'Cobrada',
      Fecha_Inicio__c = Date.today().addDays(-5),
      Fecha_Fin__c = Date.today().addDays(300),
      Linea_de_Compra_HT__c = linea.Id
    );
    insert ht;

    Id campaniaReal = [
      SELECT Campania__c
      FROM Hectareas_Tecnologicas__c
      WHERE Id = :ht.Id
    ]
    .Campania__c;

    insert new Cuenta_Granaria__c(
      Productor__c = productor.Id,
      Campania__c = campaniaReal,
      Cultivo__c = cultivo.Id,
      Tecnologia__c = 'RR1/RR2 - BT/Convencional',
      Clave_Unica__c = productor.Id +
        '|' +
        campaniaReal +
        '|' +
        cultivo.Id +
        '|RR1/RR2 - BT/Convencional'
    );

    insert new Tonelada__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campaniaReal,
      Variedad__c = variedad.Id,
      Biotecnologia__c = 'Convencional',
      Origen__c = 'Compra HT',
      Cantidad__c = 20,
      Signo__c = 1,
      Etapa__c = 'Cobrada',
      HT_Id__c = ht.Id,
      Fecha_Inicio__c = Date.today().addDays(-5),
      Fecha_Fin__c = Date.today().addDays(300)
    );

    Database.executeBatch(new RecalcularCreditoVarietalBulkBatch(), 50);
    Test.stopTest();

    Detalle_Variedad_CG__c detalle = [
      SELECT Credito_Variedad__c, Saldo_Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Variedad__c = :variedad.Id
      LIMIT 1
    ];
    System.assertEquals(
      20,
      detalle.Credito_Variedad__c,
      'El crédito debe ser 20 (Tonelada de crédito)'
    );
    System.assertEquals(
      20,
      detalle.Saldo_Variedad__c,
      'El saldo debe ser 20 (crédito 20 + débito 0)'
    );

    Cuenta_Granaria__c cgAfter = [
      SELECT Saldo_Cuenta__c
      FROM Cuenta_Granaria__c
      WHERE
        Productor__c = :productor.Id
        AND Cultivo__c = :cultivo.Id
        AND Campania__c = :campaniaReal
      LIMIT 1
    ];
    System.assertEquals(
      20,
      cgAfter.Saldo_Cuenta__c,
      'El saldo de cuenta debe ser el crédito total (20)'
    );
  }

  /**
   * Verifica que el batch NO toca el débito: un escáner varietal existente no
   * modifica Saldo_Variedad__c ni duplica el Detalle (débito desactivado).
   */
  @isTest
  static void testNoTocaDebito() {
    Test_TestUtils.disableFlows();

    Cultivo__c cultivo = Test_TestUtils.crearCultivo('TRIGO', 1, true);
    Campana_Agricola__c campana = Test_TestUtils.crearCampanaAgricola(
      '2025',
      cultivo,
      Date.today().addDays(-10),
      Date.today().addDays(10),
      '2025 - TRIGO',
      true
    );
    Account productor = Test_TestUtils.crearProductor();

    Variedad__c variedad = new Variedad__c(
      Name = 'TIPABULK2',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert variedad;

    Cuenta_Granaria__c cg = new Cuenta_Granaria__c(
      Productor__c = productor.Id,
      Campania__c = campana.Id,
      Cultivo__c = cultivo.Id,
      Tecnologia__c = 'RR1/RR2 - BT/Convencional',
      Clave_Unica__c = productor.Id +
        '|' +
        campana.Id +
        '|' +
        cultivo.Id +
        '|RR1/RR2 - BT/Convencional'
    );
    insert cg;

    Detalle_Variedad_CG__c detalle = new Detalle_Variedad_CG__c(
      Cuenta_Granaria__c = cg.Id,
      Variedad__c = variedad.Id,
      Clave_Varietal__c = cg.Id + '|' + variedad.Id,
      Credito_Variedad__c = 0,
      Saldo_Variedad__c = 0
    );
    insert detalle;

    insert new Tonelada__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
      Cuenta_Granaria__c = cg.Id,
      Origen__c = 'Escáner varietal',
      Cantidad__c = 13,
      Signo__c = -1,
      Etapa__c = 'Cobrada',
      Fecha_Inicio__c = Date.today(),
      Fecha_Fin__c = Date.today().addDays(300)
    );

    Test.startTest();
    Database.executeBatch(new RecalcularCreditoVarietalBulkBatch(), 50);
    Test.stopTest();

    Detalle_Variedad_CG__c d = [
      SELECT Id, Saldo_Variedad__c, Credito_Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Id = :detalle.Id
    ];
    System.assertEquals(
      0,
      d.Saldo_Variedad__c,
      'Saldo = crédito (0); el débito no se considera en el batch'
    );
    System.assertEquals(
      1,
      [
        SELECT COUNT()
        FROM Detalle_Variedad_CG__c
        WHERE Cuenta_Granaria__c = :cg.Id
      ],
      'No debe duplicar el detalle existente'
    );
  }

  /**
   * Verifica (SE-392) que Cancelada por NC y Aplicada no suman crédito, y que el
   * reseteo limpia crédito y saldo a 0.
   */
  @isTest
  static void testDevolucionYReseteo() {
    Test_TestUtils.disableFlows();

    Cultivo__c cultivo = Test_TestUtils.crearCultivo('TRIGO', 1, true);
    Campana_Agricola__c campana = Test_TestUtils.crearCampanaAgricola(
      '2025',
      cultivo,
      Date.today().addDays(-10),
      Date.today().addDays(10),
      '2025 - TRIGO',
      true
    );
    Account productor = Test_TestUtils.crearProductor();

    Variedad__c variedadA = new Variedad__c(
      Name = 'TIPABULK_A',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    Variedad__c variedadB = new Variedad__c(
      Name = 'TIPABULK_B',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert new List<Variedad__c>{ variedadA, variedadB };

    Hectareas_Tecnologicas__c htCancelada = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedadA.Id,
      Origen__c = 'Compra HT',
      Cantidad__c = 3,
      Signo__c = 1,
      Valor_Conversion__c = 4000,
      Biotecnologia__c = 'Convencional',
      Etapa__c = 'Cancelada por NC',
      Fecha_Inicio__c = Date.today().addDays(-5),
      Fecha_Fin__c = Date.today().addDays(300)
    );
    insert htCancelada;

    Hectareas_Tecnologicas__c htAplicada = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedadB.Id,
      Origen__c = 'Compra HT',
      Cantidad__c = 1,
      Signo__c = -1,
      Valor_Conversion__c = 4000,
      Biotecnologia__c = 'Convencional',
      Etapa__c = 'Aplicada',
      HT_Original__c = htCancelada.Id,
      Fecha_Inicio__c = Date.today().addDays(-5),
      Fecha_Fin__c = Date.today().addDays(300)
    );
    insert htAplicada;

    Id campaniaReal = [
      SELECT Campania__c
      FROM Hectareas_Tecnologicas__c
      WHERE Id = :htCancelada.Id
    ]
    .Campania__c;

    Cuenta_Granaria__c cg = new Cuenta_Granaria__c(
      Productor__c = productor.Id,
      Campania__c = campaniaReal,
      Cultivo__c = cultivo.Id,
      Tecnologia__c = 'RR1/RR2 - BT/Convencional',
      Clave_Unica__c = productor.Id +
        '|' +
        campaniaReal +
        '|' +
        cultivo.Id +
        '|RR1/RR2 - BT/Convencional'
    );
    insert cg;

    insert new List<Tonelada__c>{
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campaniaReal,
        Variedad__c = variedadA.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Compra HT',
        Cantidad__c = 12,
        Signo__c = 1,
        Etapa__c = 'Cancelada por NC',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campaniaReal,
        Variedad__c = variedadB.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Compra HT',
        Cantidad__c = 4,
        Signo__c = -1,
        Etapa__c = 'Aplicada',
        HT_Id__c = htAplicada.Id,
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      )
    };

    // Detalle de variedadB que quedará sin crédito ni débito → se resetea.
    Detalle_Variedad_CG__c detalleB = new Detalle_Variedad_CG__c(
      Cuenta_Granaria__c = cg.Id,
      Variedad__c = variedadB.Id,
      Clave_Varietal__c = cg.Id + '|' + variedadB.Id,
      Credito_Variedad__c = 100,
      Saldo_Variedad__c = 100
    );
    insert detalleB;

    Test.startTest();
    Database.executeBatch(new RecalcularCreditoVarietalBulkBatch(), 50);
    Test.stopTest();

    Detalle_Variedad_CG__c dB = [
      SELECT Id, Saldo_Variedad__c, Credito_Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Id = :detalleB.Id
    ];
    System.assertEquals(
      0,
      dB.Credito_Variedad__c,
      'El crédito del detalle sin crédito debe resetearse a 0'
    );
    System.assertEquals(
      0,
      dB.Saldo_Variedad__c,
      'El saldo se resetea a 0 junto con el crédito'
    );

    Integer countA = [
      SELECT COUNT()
      FROM Detalle_Variedad_CG__c
      WHERE Variedad__c = :variedadA.Id
    ];
    System.assertEquals(
      0,
      countA,
      'No debe existir Detalle para variedad A (Cancelada por NC y Aplicada no participan, SE-392)'
    );
  }

  /**
   * Cubre start() y finish() del batch.
   */
  @isTest
  static void testStartYFinish() {
    Test_TestUtils.disableFlows();
    RecalcularCreditoVarietalBulkBatch b = new RecalcularCreditoVarietalBulkBatch();

    Test.startTest();
    Database.QueryLocator ql = b.start(null);
    b.finish(null);
    Test.stopTest();

    System.assertNotEquals(null, ql, 'El QueryLocator no debe ser null');
  }

  @TestSetup
  static void setup() {
    Test_TestUtils.disableFlows();
    Localidad__c localidad = new Localidad__c(Zona_Bolsa_Cereales__c = 'Test');
    insert localidad;
    Account productorDummy = new Account(
      Name = 'Productor Setup Test',
      RecordTypeId = RecordTypeTool.GetRecordTypeIdsByDeveloperName(
          Account.SObjectType
        )
        .get('Productor'),
      Clave_Unica__c = 'productor-setup-test',
      N_CUIT__c = '30999999995',
      Direccion_de_Correo_electronico_del_CUIT__c = 'setup@test.com',
      Localidad_Envio__c = localidad.Id,
      Condicion_Impositiva__c = 'No Aplica',
      Type = 'Productor'
    );
    insert productorDummy;
    crearLineaDisponible(productorDummy.Id);
  }

  private static Linea_de_Compra_HT__c crearLineaDisponible(Id productorId) {
    Account obtentor = new Account(
      Name = 'Obtentor Test',
      RecordTypeId = RecordTypeTool.GetRecordTypeIdsByDeveloperName(
          Account.SObjectType
        )
        .get('Obtentor'),
      Type = 'Obtentor',
      Id_Obtentor__c = '99',
      Nombre_Obtentor__c = 'Test'
    );
    insert obtentor;

    Cultivo__c cultivoSoja = Test_TestUtils.crearCultivo('SOJA', 1, true);

    Variedad__c varHelper = new Variedad__c(
      Name = 'Var Helper Disponible',
      Biotecnologia__c = 'RR1'
    );
    insert varHelper;

    Product2 prod = new Product2(
      Name = 'Producto Helper Disponible',
      IsActive = true,
      Cultivo__c = cultivoSoja.Id,
      Variedad__c = varHelper.Id,
      Variedad2__c = varHelper.Id
    );
    insert prod;

    PricebookEntry entry = new PricebookEntry(
      Pricebook2Id = Test.getStandardPricebookId(),
      Product2Id = prod.Id,
      UnitPrice = 100,
      IsActive = true
    );
    insert entry;

    Compra_HT__c compra = new Compra_HT__c(
      Lista_de_Precios__c = Test.getStandardPricebookId(),
      Cuenta_Productor__c = productorId,
      Estado__c = 'Creada'
    );
    insert compra;

    Licencia__c lic = new Licencia__c(
      Cuenta_Obtentor__c = obtentor.Id,
      Estado__c = 'Aprobada'
    );
    insert lic;

    Linea_de_Compra_HT__c linea = new Linea_de_Compra_HT__c(
      Cantidad__c = 1,
      Precio_de_Lista__c = 10,
      Compra_HT__c = compra.Id,
      Estado__c = 'Creada',
      Licencia__c = lic.Id,
      Tipo_de_cambio__c = 14,
      Tipo_de_Compra__c = 'Disponible',
      Id_Producto_de_Lista_de_Precio__c = entry.Id
    );
    insert linea;
    return linea;
  }
}
