@isTest
private class EstadoVarietalTest {
  @isTest
  static void aplicaOrdenYUmbral() {
    Decimal umbral = EstadoVarietal.umbral();
    System.assertEquals(
      'Debe regularizar',
      EstadoVarietal.calcular(umbral - 36, 0),
      'Saldo negativo sin entregas regulariza'
    );
    System.assertEquals(
      'Debe regularizar',
      EstadoVarietal.calcular(umbral - 1, -10)
    );
    System.assertEquals(
      'Sin entregas',
      EstadoVarietal.calcular(umbral, 0),
      'En el umbral no regulariza'
    );
    System.assertEquals('En regla', EstadoVarietal.calcular(umbral + 1, -20));
    System.assertEquals('Sin entregas', EstadoVarietal.calcular(500, 0));
    System.assertEquals('Sin entregas', EstadoVarietal.calcular(500, null));
    System.assertEquals('En regla', EstadoVarietal.calcular(100, -80));
    System.assertEquals(true, EstadoVarietal.esEntrega('Escáner varietal'));
    System.assertEquals(true, EstadoVarietal.esEntrega('BolsaTech'));
    System.assertEquals(false, EstadoVarietal.esEntrega('Compra SF'));
  }

  @isTest
  static void umbralDesdeConfiguracion() {
    Decimal esperado = EstadoVarietal.UMBRAL_POR_DEFECTO;
    for (
      Configuracion_Varietal__mdt cfg : Configuracion_Varietal__mdt.getAll()
        .values()
    ) {
      if (
        cfg.Umbral_Apertura_Expediente__c != null &&
        (String.isBlank(cfg.Cultivos_Varietales__c) ||
        cfg.Cultivos_Varietales__c.toUpperCase().contains('TRIGO'))
      ) {
        esperado = cfg.Umbral_Apertura_Expediente__c;
        break;
      }
    }
    System.assertEquals(esperado, EstadoVarietal.umbral());
  }

  /**
   * SE-428: regla centralizada de crédito por origen/etapa.
   * Compra HT solo etapas de crédito; Compra SF, Semilla Original y
   * Semilla Pre Básica todas menos Pendiente.
   */
  @isTest
  static void acreditaCreditoPorOrigenYEtapa() {
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCredito('Compra SF', 'Facturada')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Compra SF', 'Pendiente')
    );
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCredito('Semilla Original', 'Facturada')
    );
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCredito('Semilla Pre Básica', 'Cobrada')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Semilla Original', 'Pendiente')
    );
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCredito('Compra HT', 'Cobrada')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Compra HT', 'Recibida')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Compra HT', 'Acreditada')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Compra HT', 'Reacreditada')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Compra HT', 'Aplicada')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Compra HT', 'Cancelada por NC')
    );
    System.assertEquals(
      false,
      EstadoVarietal.acreditaCredito('Cesión HT', 'Cobrada')
    );
    System.assertEquals(
      true,
      EstadoVarietal.ORIGENES_CREDITO_CON_SIGNO.contains('Semilla Original')
    );
    System.assertEquals(
      true,
      EstadoVarietal.ORIGENES_CREDITO_CON_SIGNO.contains('Semilla Pre Básica')
    );
    System.assertEquals(
      false,
      EstadoVarietal.ORIGENES_CREDITO_CON_SIGNO.contains('Compra SF')
    );
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCredito('Semilla Original', 'Aplicada')
    );
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCredito('Semilla Original', 'Cancelada por NC')
    );
    System.assertEquals(
      true,
      EstadoVarietal.acreditaCompra('Semilla Original', 'Cancelada por NC')
    );
  }

  /**
   * Cobertura de helpers de estado/saldo usados por la vista varietal.
   */
  @isTest
  static void helpersDeEstadoYSaldo() {
    System.assertEquals(
      EstadoVarietal.DEBE_REGULARIZAR,
      EstadoVarietal.calcularVista(-1, 0)
    );
    System.assertEquals(
      EstadoVarietal.SIN_ENTREGAS,
      EstadoVarietal.calcularVista(10, 0)
    );
    System.assertEquals(
      EstadoVarietal.EN_REGLA,
      EstadoVarietal.calcularVista(10, -5)
    );
    System.assertEquals(true, EstadoVarietal.saldoNegativo(-1));
    System.assertEquals(false, EstadoVarietal.saldoNegativo(0));
    System.assertEquals(3, EstadoVarietal.tnEntera(2.5));
    System.assertEquals(7, EstadoVarietal.saldoMostrado(10, 3));
    System.assertEquals(5, EstadoVarietal.toneladasMostradasARegularizar(0, 5));
    System.assertEquals(
      0,
      EstadoVarietal.toneladasMostradasARegularizar(10, 5)
    );
  }
}
