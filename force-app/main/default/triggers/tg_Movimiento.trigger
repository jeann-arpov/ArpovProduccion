trigger tg_Movimiento on Movimientos__c(before insert, before update) {
  new MovimientoTriggerHandler().run();
}
