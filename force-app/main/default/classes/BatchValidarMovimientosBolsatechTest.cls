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
  static void startExcluyeVarietales() {
    BatchValidarMovimientosBolsatech batch = new BatchValidarMovimientosBolsatech();
    String query = batch.start(null).getQuery();
    System.assert(
      query.toUpperCase().contains('CULTIVO__C NOT IN'),
      'El batch de soja debe excluir los cultivos varietales: ' + query
    );
  }
}
