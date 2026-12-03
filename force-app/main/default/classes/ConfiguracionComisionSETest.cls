@IsTest
private class ConfiguracionComisionSETest {
  @IsTest
  static void devuelveLosValoresDePruebaPorCampana() {
    System.assertEquals(7, valor('Soja', '25'));
    System.assertEquals(7, valor('TRIGO', '2026'));
    System.assertEquals(4, valor('soja', '26'));
    System.assertEquals(10, valor('Trigo', '27'));
  }

  @IsTest
  static void laFilaDeCampanaEsPorcentajeDePrueba() {
    ConfiguracionComisionSE.Regla regla = ConfiguracionComisionSE.porCultivoYCampana(
      'Soja',
      '25'
    );

    System.assertEquals(ConfiguracionComisionSE.TIPO_PORCENTAJE, regla.tipo);
    System.assertEquals(ConfiguracionComisionSE.ALCANCE_CAMPANIA, regla.alcance);
    System.assertEquals(true, regla.esPrueba);
  }

  @IsTest
  static void elCierre2026EsSietePorciento() {
    ConfiguracionComisionSE.Regla regla = ConfiguracionComisionSE.cierreAnual(2026);

    System.assertEquals(7, regla.valor);
    System.assertEquals(ConfiguracionComisionSE.ALCANCE_CIERRE_ANUAL, regla.alcance);
    System.assertEquals(2026, regla.anoCalendario);
  }

  @IsTest
  static void sinFilaNoHayValorPorDefecto() {
    System.assertEquals(null, ConfiguracionComisionSE.porCultivoYCampana('Cebada', '25'));
    System.assertEquals(null, ConfiguracionComisionSE.porCultivoYCampana('Soja', null));
    System.assertEquals(null, ConfiguracionComisionSE.cierreAnual(2027));
    System.assertEquals(null, ConfiguracionComisionSE.cierreAnual(null));
  }

  private static Decimal valor(String cultivo, String campana) {
    return ConfiguracionComisionSE.porCultivoYCampana(cultivo, campana).valor;
  }
}
