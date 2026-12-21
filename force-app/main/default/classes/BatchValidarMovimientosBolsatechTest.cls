@isTest
public class BatchValidarMovimientosBolsatechTest {
  public static testMethod void main() {
    BatchValidarMovimientosBolsatech batch = new BatchValidarMovimientosBolsatech();
    batch.execute(
      null,
      new List<Movimiento_BolsaTech__c>{ new Movimiento_BolsaTech__c() }
    );
    new ScheduleValidarMovimientosBolsatech().execute(null);
  }

  @isTest
  static void startExcluyeTrigo() {
    BatchValidarMovimientosBolsatech batch = new BatchValidarMovimientosBolsatech();
    String query = batch.start(null).getQuery();
    System.assert(
      query.toUpperCase().contains('CULTIVO_VARIETAL__C = FALSE'),
      'El batch de soja debe excluir el trigo varietal: ' + query
    );
  }
}
