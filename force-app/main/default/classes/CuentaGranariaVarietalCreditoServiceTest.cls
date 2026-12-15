/**
 * Tests del servicio de crédito varietal: vínculo de HT a Detalle,
 * acreditación de toneladas de crédito y cálculo de crédito por etapa.
 */
@isTest
private class CuentaGranariaVarietalCreditoServiceTest {
  /**
   * Verifica que recalcularCreditos vincule la HT de crédito a su Detalle_Variedad_CG.
   */
  @isTest
  static void testVincularHtAlDetalleVariedad() {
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
      Name = 'TIPATEST',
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

    CuentaGranariaVarietalCreditoService.recalcularCreditos(
      productor.Id,
      cultivo.Id,
      campaniaReal
    );
    Test.stopTest();

    Hectareas_Tecnologicas__c htActualizada = [
      SELECT Id, Detalle_Variedad_CG__c, Detalle_Variedad_CG__r.Variedad__c
      FROM Hectareas_Tecnologicas__c
      WHERE Id = :ht.Id
    ];
    System.assertNotEquals(
      null,
      htActualizada.Detalle_Variedad_CG__c,
      'La HT debe quedar vinculada al Detalle_Variedad_CG'
    );
    System.assertEquals(
      variedad.Id,
      htActualizada.Detalle_Variedad_CG__r.Variedad__c,
      'El Detalle debe corresponder a la variedad de la HT'
    );
  }

  /**
   * Verifica que acreditarToneladasCredito vincule a la CG solo las toneladas
   * en etapa de crédito (Cobrada), sin modificar etapa y dejando Pendiente fuera.
   */
  @isTest
  static void testAcreditarToneladasCredito() {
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
      Name = 'TIPATEST2',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert variedad;

    insert new Cuenta_Granaria__c(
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

    Tonelada__c tnCobrada = new Tonelada__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
      Biotecnologia__c = 'Convencional',
      Origen__c = 'Compra SF',
      Cantidad__c = 20,
      Signo__c = 1,
      Etapa__c = 'Cobrada',
      Fecha_Inicio__c = Date.today().addDays(-1),
      Fecha_Fin__c = Date.today().addDays(300)
    );
    Tonelada__c tnPendiente = new Tonelada__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
      Biotecnologia__c = 'Convencional',
      Origen__c = 'Compra SF',
      Cantidad__c = 8,
      Signo__c = -1,
      Etapa__c = 'Pendiente',
      Fecha_Inicio__c = Date.today().addDays(-1),
      Fecha_Fin__c = Date.today().addDays(300)
    );
    insert new List<Tonelada__c>{ tnCobrada, tnPendiente };

    Test.startTest();
    CuentaGranariaVarietalCreditoService.acreditarToneladasCredito(
      new List<Tonelada__c>{ tnCobrada, tnPendiente }
    );
    Test.stopTest();

    Tonelada__c tnCobradaActualizada = [
      SELECT Id, Cuenta_Granaria__c, Etapa__c
      FROM Tonelada__c
      WHERE Id = :tnCobrada.Id
    ];
    System.assertNotEquals(
      null,
      tnCobradaActualizada.Cuenta_Granaria__c,
      'La tonelada Cobrada debe quedar vinculada a la CG'
    );
    System.assertEquals(
      'Cobrada',
      tnCobradaActualizada.Etapa__c,
      'La tonelada Cobrada debe conservar su etapa'
    );

    Tonelada__c tnPendienteActualizada = [
      SELECT Id, Cuenta_Granaria__c, Etapa__c
      FROM Tonelada__c
      WHERE Id = :tnPendiente.Id
    ];
    System.assertEquals(
      null,
      tnPendienteActualizada.Cuenta_Granaria__c,
      'La tonelada no Cobrada no debe vincularse a la CG'
    );
    System.assertEquals(
      'Pendiente',
      tnPendienteActualizada.Etapa__c,
      'La tonelada no Cobrada no debe forzarse a Cobrada'
    );
  }

  /**
   * Verifica el crédito por etapa (SE-392): solo Cobrada acredita;
   * Cancelada por NC y Aplicada no participan del crédito.
   */
  @isTest
  static void testCalcularCreditoPorEtapa() {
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
      Name = 'TIPATEST3',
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

    Hectareas_Tecnologicas__c htCobrada = new Hectareas_Tecnologicas__c(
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
    insert htCobrada;

    Hectareas_Tecnologicas__c htCancelada = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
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

    Hectareas_Tecnologicas__c htAplicadaRelacionada = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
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
    insert htAplicadaRelacionada;

    Hectareas_Tecnologicas__c htAplicadaSuelta = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
      Origen__c = 'Compra HT',
      Cantidad__c = 2,
      Signo__c = -1,
      Valor_Conversion__c = 4000,
      Biotecnologia__c = 'Convencional',
      Etapa__c = 'Aplicada',
      Fecha_Inicio__c = Date.today().addDays(-5),
      Fecha_Fin__c = Date.today().addDays(300)
    );
    insert htAplicadaSuelta;

    Id campaniaReal = [
      SELECT Campania__c
      FROM Hectareas_Tecnologicas__c
      WHERE Id = :htCobrada.Id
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

    insert new List<Tonelada__c>{
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campaniaReal,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Compra HT',
        Cantidad__c = 20,
        Signo__c = 1,
        Etapa__c = 'Cobrada',
        HT_Id__c = htCobrada.Id,
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campaniaReal,
        Variedad__c = variedad.Id,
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
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Compra HT',
        Cantidad__c = 4,
        Signo__c = -1,
        Etapa__c = 'Aplicada',
        HT_Id__c = htAplicadaRelacionada.Id,
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campaniaReal,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Compra HT',
        Cantidad__c = 8,
        Signo__c = -1,
        Etapa__c = 'Aplicada',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      )
    };

    CuentaGranariaVarietalCreditoService.recalcularCreditos(
      productor.Id,
      cultivo.Id,
      campaniaReal
    );
    Test.stopTest();

    Detalle_Variedad_CG__c detalle = [
      SELECT Credito_Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Variedad__c = :variedad.Id
      LIMIT 1
    ];
    System.assertEquals(
      20,
      detalle.Credito_Variedad__c,
      'Crédito = 20 (Cobrada); Cancelada por NC y Aplicada no participan (SE-392)'
    );
  }

  /**
   * Verifica obtenerCreditos (listado para el front): SE-392, solo devuelve
   * compras Cobrada; Cancelada por NC y Aplicada no aparecen.
   */
  @isTest
  static void testObtenerCreditos() {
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
      Name = 'TIPA A',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    Variedad__c variedadB = new Variedad__c(
      Name = 'TIPA B',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert new List<Variedad__c>{ variedadA, variedadB };

    Linea_de_Compra_HT__c linea = [
      SELECT Id
      FROM Linea_de_Compra_HT__c
      WHERE Tipo_de_Compra__c = 'Disponible'
      LIMIT 1
    ];
    Hectareas_Tecnologicas__c htCobrada = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedadA.Id,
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
    insert htCobrada;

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

    // Devolución: variedad propia B, pero HT_Original apunta a la cancelada (variedad A)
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
      WHERE Id = :htCobrada.Id
    ]
    .Campania__c;

    List<CuentaGranariaVarietalCreditoService.CreditoVariedad> creditos = CuentaGranariaVarietalCreditoService.obtenerCreditos(
      productor.Id,
      cultivo.Id,
      campaniaReal
    );

    System.assertEquals(
      1,
      creditos.size(),
      'Solo debe traer la compra Cobrada (SE-392: sin Cancelada por NC ni Aplicada)'
    );

    CuentaGranariaVarietalCreditoService.CreditoVariedad cobrada = creditos[0];
    System.assertEquals(
      variedadA.Id,
      cobrada.variedadId,
      'El crédito Cobrada usa su propia variedad'
    );
    System.assertEquals(
      20,
      cobrada.toneladas,
      'toneladas = Toneladas (20) * Signo (1)'
    );
  }

  /**
   * Cubre completar campaña (B-01): una HT sin campaña toma la campaña de la
   * CG varietal existente.
   */
  @isTest
  static void testCompletarCampania() {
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
      Name = 'TIPACAMP',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert variedad;

    insert new Cuenta_Granaria__c(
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

    Hectareas_Tecnologicas__c ht = new Hectareas_Tecnologicas__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = null,
      Variedad__c = variedad.Id,
      Origen__c = 'Compra HT',
      Cantidad__c = 5,
      Signo__c = 1,
      Valor_Conversion__c = 4000,
      Biotecnologia__c = 'Convencional',
      Etapa__c = 'Cobrada',
      Fecha_Inicio__c = Date.today().addDays(-5),
      Fecha_Fin__c = Date.today().addDays(300)
    );

    Test.startTest();
    insert ht;
    Test.stopTest();

    Hectareas_Tecnologicas__c htActualizada = [
      SELECT Campania__c
      FROM Hectareas_Tecnologicas__c
      WHERE Id = :ht.Id
    ];
    System.assertEquals(
      campana.Id,
      htActualizada.Campania__c,
      'La HT sin campaña debe completar la campaña de la CG varietal existente'
    );
  }

  /**
   * SE-413 (CES-4b): la tonelada de cesión entrante (Origen 'Cesión HT',
   * Etapa 'Recibida', Signo +1) del receptor suma como crédito en su variedad.
   */
  @isTest
  static void testSumarCesionEntranteComoCredito() {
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
      Name = 'TIPARECIBIDA',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert variedad;

    insert new Cuenta_Granaria__c(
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

    insert new Tonelada__c(
      Productor__c = productor.Id,
      Cultivo__c = cultivo.Id,
      Campania__c = campana.Id,
      Variedad__c = variedad.Id,
      Biotecnologia__c = 'Convencional',
      Origen__c = 'Cesión HT',
      Cantidad__c = 20,
      Signo__c = 1,
      Etapa__c = 'Recibida',
      Fecha_Inicio__c = Date.today(),
      Fecha_Fin__c = Date.today().addDays(300)
    );

    Test.startTest();
    CuentaGranariaVarietalCreditoService.recalcularCreditos(
      productor.Id,
      cultivo.Id,
      campana.Id
    );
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
      'La cesión entrante (Recibida) debe sumar como crédito (CES-4b)'
    );
    System.assertEquals(
      20,
      detalle.Saldo_Variedad__c,
      'El saldo debe reflejar el crédito de la cesión entrante'
    );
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

  /**
   * SE-428: Semilla Original y Semilla Pre Básica acreditan con signo (todas las
   * etapas menos Pendiente). La NC es la tonelada 'Aplicada' (Signo -1, como la
   * crea Venta_CRM_Crear_HT) y resta en el crédito de la variedad.
   * La original 'Cancelada por NC' suma (regla: todas las etapas menos Pendiente).
   */
  @isTest
  static void testCreditoSemillaOriginalYPreBasica() {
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
      Name = 'SEMILLA428',
      Cultivo__c = cultivo.Id,
      Biotecnologia__c = 'Convencional',
      Uso_Comercial_Dureza__c = 'PAN'
    );
    insert variedad;

    insert new Cuenta_Granaria__c(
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

    insert new List<Tonelada__c>{
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campana.Id,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Semilla Original',
        Cantidad__c = 10,
        Signo__c = 1,
        Etapa__c = 'Facturada',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campana.Id,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Semilla Pre Básica',
        Cantidad__c = 6,
        Signo__c = 1,
        Etapa__c = 'Cobrada',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campana.Id,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Semilla Original',
        Cantidad__c = 4,
        Signo__c = -1,
        Etapa__c = 'Aplicada',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campana.Id,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Semilla Original',
        Cantidad__c = 100,
        Signo__c = 1,
        Etapa__c = 'Pendiente',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      ),
      new Tonelada__c(
        Productor__c = productor.Id,
        Cultivo__c = cultivo.Id,
        Campania__c = campana.Id,
        Variedad__c = variedad.Id,
        Biotecnologia__c = 'Convencional',
        Origen__c = 'Semilla Original',
        Cantidad__c = 50,
        Signo__c = 1,
        Etapa__c = 'Cancelada por NC',
        Fecha_Inicio__c = Date.today().addDays(-5),
        Fecha_Fin__c = Date.today().addDays(300)
      )
    };

    Test.startTest();
    CuentaGranariaVarietalCreditoService.recalcularCreditos(
      productor.Id,
      cultivo.Id,
      campana.Id
    );
    Test.stopTest();

    Detalle_Variedad_CG__c detalle = [
      SELECT Credito_Variedad__c, Saldo_Variedad__c
      FROM Detalle_Variedad_CG__c
      WHERE Variedad__c = :variedad.Id
      LIMIT 1
    ];
    System.assertEquals(
      62,
      detalle.Credito_Variedad__c,
      'Crédito = SO (10) + SPB (6) + original Cancelada por NC (50) - NC Aplicada (4); Pendiente no suma'
    );
    System.assertEquals(
      62,
      detalle.Saldo_Variedad__c,
      'Saldo = crédito neto (62)'
    );

    Cuenta_Granaria__c cg = [
      SELECT Saldo_Cuenta__c
      FROM Cuenta_Granaria__c
      WHERE Productor__c = :productor.Id AND Campania__c = :campana.Id
      LIMIT 1
    ];
    System.assertEquals(
      62,
      cg.Saldo_Cuenta__c,
      'Saldo_Cuenta debe ser la suma de las variedades'
    );
  }
}
