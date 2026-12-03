/**
 * Lectura de la tabla de prueba de comisión de Sembrá Evolución (SE-321).
 *
 * Los valores salen de Configuracion_Comision_SE__mdt. Esta clase no la llama
 * el flujo MOV.Calcula Comision ARPOV SE ni el coeficiente de DUP y AUD.
 * Si no hay fila vigente, devuelve null: no hay porcentaje por defecto.
 */
public with sharing class ConfiguracionComisionSE {
  public static final String TIPO_PORCENTAJE = 'Porcentaje';
  public static final String TIPO_FIJO_POR_HT = 'Fijo por HT';
  public static final String ALCANCE_CAMPANIA = 'Por campania';
  public static final String ALCANCE_CIERRE_ANUAL = 'Cierre anual';

  public class Regla {
    public String cultivo;
    public String campana;
    public Integer anoCalendario;
    public String tipo;
    public Decimal valor;
    public String alcance;
    public Boolean esPrueba;
    public String observacion;
  }

  public static Regla porCultivoYCampana(String cultivo, String campana) {
    String cultivoClave = normalizar(cultivo);
    String campanaClave = normalizarCampana(campana);
    if (String.isBlank(cultivoClave) || String.isBlank(campanaClave)) {
      return null;
    }
    for (Configuracion_Comision_SE__mdt fila : vigentes()) {
      if (
        fila.Alcance__c == ALCANCE_CAMPANIA &&
        normalizar(fila.Cultivo__c) == cultivoClave &&
        normalizarCampana(fila.Campana__c) == campanaClave
      ) {
        return aRegla(fila);
      }
    }
    return null;
  }

  public static Regla cierreAnual(Integer ano) {
    if (ano == null) {
      return null;
    }
    for (Configuracion_Comision_SE__mdt fila : vigentes()) {
      if (
        fila.Alcance__c == ALCANCE_CIERRE_ANUAL &&
        fila.Ano_Calendario__c != null &&
        fila.Ano_Calendario__c.intValue() == ano
      ) {
        return aRegla(fila);
      }
    }
    return null;
  }

  private static List<Configuracion_Comision_SE__mdt> vigentes() {
    List<Configuracion_Comision_SE__mdt> filas = new List<Configuracion_Comision_SE__mdt>();
    for (
      Configuracion_Comision_SE__mdt fila : Configuracion_Comision_SE__mdt.getAll()
        .values()
    ) {
      if (fila.Vigente__c == true) {
        filas.add(fila);
      }
    }
    return filas;
  }

  private static String normalizar(String valor) {
    return String.isBlank(valor) ? null : valor.trim().toLowerCase();
  }

  private static String normalizarCampana(String valor) {
    String clave = normalizar(valor);
    if (clave == null) {
      return null;
    }
    if (clave.length() == 4 && clave.startsWith('20')) {
      return clave.substring(2);
    }
    return clave;
  }

  private static Regla aRegla(Configuracion_Comision_SE__mdt fila) {
    Regla regla = new Regla();
    regla.cultivo = fila.Cultivo__c;
    regla.campana = fila.Campana__c;
    regla.anoCalendario = fila.Ano_Calendario__c == null
      ? null
      : fila.Ano_Calendario__c.intValue();
    regla.tipo = fila.Tipo__c;
    regla.valor = fila.Valor__c;
    regla.alcance = fila.Alcance__c;
    regla.esPrueba = fila.Es_Prueba__c;
    regla.observacion = fila.Observacion__c;
    return regla;
  }
}
