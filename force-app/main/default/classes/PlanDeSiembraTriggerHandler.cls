public with sharing class PlanDeSiembraTriggerHandler extends TriggerHandler {
  public override void afterInsert() {
    marcarCuentaGranariaAdherida((List<Plan_de_Siembra__c>) Trigger.new, null);
    encolarSincronizacionCasoAlerta(
      (List<Plan_de_Siembra__c>) Trigger.new,
      null
    );
  }

  public override void beforeUpdate() {
    registrarFechaDeteccionAlerta(
      (List<Plan_de_Siembra__c>) Trigger.new,
      (Map<Id, Plan_de_Siembra__c>) Trigger.oldMap
    );
  }

  public override void afterUpdate() {
    marcarCuentaGranariaAdherida(
      (List<Plan_de_Siembra__c>) Trigger.new,
      (Map<Id, Plan_de_Siembra__c>) Trigger.oldMap
    );
    notificarResultadoAlProductor(
      (List<Plan_de_Siembra__c>) Trigger.new,
      (Map<Id, Plan_de_Siembra__c>) Trigger.oldMap
    );
    encolarSincronizacionCasoAlerta(
      (List<Plan_de_Siembra__c>) Trigger.new,
      (Map<Id, Plan_de_Siembra__c>) Trigger.oldMap
    );
  }

  private static void marcarCuentaGranariaAdherida(
    List<Plan_de_Siembra__c> planes,
    Map<Id, Plan_de_Siembra__c> oldMap
  ) {
    List<Plan_de_Siembra__c> planesRecienAdheridos = new List<Plan_de_Siembra__c>();
    Set<Id> parametroIds = new Set<Id>();

    for (Plan_de_Siembra__c plan : planes) {
      if (
        !pasoAAdherido(plan, oldMap) ||
        plan.Productor__c == null ||
        plan.Parametro_PPH__c == null
      ) {
        continue;
      }
      planesRecienAdheridos.add(plan);
      parametroIds.add(plan.Parametro_PPH__c);
    }

    if (planesRecienAdheridos.isEmpty()) {
      return;
    }

    Map<Id, Id> campanaPorParametro = new Map<Id, Id>();
    for (Parametro_PPH__c parametro : [
      SELECT Id, Campana__c
      FROM Parametro_PPH__c
      WHERE Id IN :parametroIds AND Campana__c != NULL
    ]) {
      campanaPorParametro.put(parametro.Id, parametro.Campana__c);
    }

    Set<String> clavesProductorCampania = new Set<String>();
    for (Plan_de_Siembra__c plan : planesRecienAdheridos) {
      Id campaniaId = campanaPorParametro.get(plan.Parametro_PPH__c);
      if (campaniaId != null) {
        clavesProductorCampania.add(plan.Productor__c + '|' + campaniaId);
      }
    }

    if (clavesProductorCampania.isEmpty()) {
      return;
    }

    Set<Id> productorIds = new Set<Id>();
    Set<Id> campaniaIds = new Set<Id>();
    for (String clave : clavesProductorCampania) {
      List<String> partes = clave.split('\\|', -1);
      productorIds.add((Id) partes[0]);
      campaniaIds.add((Id) partes[1]);
    }

    List<Cuenta_Granaria__c> cuentasAActualizar = new List<Cuenta_Granaria__c>();
    for (Cuenta_Granaria__c cg : [
      SELECT Id, Productor__c, Campania__c, PPH_Adherida__c
      FROM Cuenta_Granaria__c
      WHERE Productor__c IN :productorIds AND Campania__c IN :campaniaIds
    ]) {
      String clave = cg.Productor__c + '|' + cg.Campania__c;
      if (
        clavesProductorCampania.contains(clave) && cg.PPH_Adherida__c != true
      ) {
        cuentasAActualizar.add(
          new Cuenta_Granaria__c(Id = cg.Id, PPH_Adherida__c = true)
        );
      }
    }

    if (!cuentasAActualizar.isEmpty()) {
      update cuentasAActualizar;
    }
  }

  private static Boolean pasoAAdherido(
    Plan_de_Siembra__c plan,
    Map<Id, Plan_de_Siembra__c> oldMap
  ) {
    if (plan.Estado__c != 'Adherido') {
      return false;
    }
    if (oldMap == null) {
      return true;
    }
    Plan_de_Siembra__c anterior = oldMap.get(plan.Id);
    return anterior == null || anterior.Estado__c != 'Adherido';
  }

  private static void registrarFechaDeteccionAlerta(
    List<Plan_de_Siembra__c> planes,
    Map<Id, Plan_de_Siembra__c> oldMap
  ) {
    for (Plan_de_Siembra__c plan : planes) {
      if (String.isBlank(plan.Criterio_Alerta__c)) {
        continue;
      }

      if (plan.Fecha_Detectada_Alerta__c == null) {
        plan.Fecha_Detectada_Alerta__c = Date.today();
        plan.Fecha_Limite_Resolucion__c = Date.today().addDays(30);
      }
    }
  }

  private static void encolarSincronizacionCasoAlerta(
    List<Plan_de_Siembra__c> planes,
    Map<Id, Plan_de_Siembra__c> oldMap
  ) {
    Set<Id> planIds = new Set<Id>();
    for (Plan_de_Siembra__c plan : planes) {
      String criterioNuevo = plan.Criterio_Alerta__c == null
        ? ''
        : plan.Criterio_Alerta__c;
      Plan_de_Siembra__c anterior = oldMap == null ? null : oldMap.get(plan.Id);
      String criterioAnterior = anterior == null ||
        anterior.Criterio_Alerta__c == null
        ? ''
        : anterior.Criterio_Alerta__c;

      if (criterioNuevo != criterioAnterior) {
        planIds.add(plan.Id);
      }
    }

    if (!planIds.isEmpty()) {
      System.enqueueJob(new CasoAlertaPPHQueueable(new List<Id>(planIds)));
    }
  }

  private static void notificarResultadoAlProductor(
    List<Plan_de_Siembra__c> planes,
    Map<Id, Plan_de_Siembra__c> oldMap
  ) {
    List<Plan_de_Siembra__c> planesAprobados = new List<Plan_de_Siembra__c>();
    List<Plan_de_Siembra__c> planesRechazados = new List<Plan_de_Siembra__c>();

    for (Plan_de_Siembra__c plan : planes) {
      if (plan.Productor__c == null) {
        continue;
      }

      String estadoAnterior = oldMap.get(plan.Id) != null
        ? oldMap.get(plan.Id).Estado__c
        : null;

      if (plan.Estado__c == 'Adherido' && estadoAnterior != 'Adherido') {
        planesAprobados.add(plan);
      } else if (
        plan.Estado__c == 'Rechazado' &&
        estadoAnterior != 'Rechazado'
      ) {
        planesRechazados.add(plan);
      }
    }

    if (planesAprobados.isEmpty() && planesRechazados.isEmpty()) {
      return;
    }

    Set<Id> productorIds = new Set<Id>();
    for (Plan_de_Siembra__c plan : planesAprobados) {
      productorIds.add(plan.Productor__c);
    }
    for (Plan_de_Siembra__c plan : planesRechazados) {
      productorIds.add(plan.Productor__c);
    }

    Map<Id, Account> productores = new Map<Id, Account>(
      [
        SELECT Id, Direccion_de_Correo_electronico_del_CUIT__c, N_CUIT__c
        FROM Account
        WHERE Id IN :productorIds
      ]
    );

    Map<Id, Id> contactoPorProductor = new Map<Id, Id>();
    for (Contact contacto : [
      SELECT Id, AccountId
      FROM Contact
      WHERE AccountId IN :productorIds
      ORDER BY CreatedDate ASC
    ]) {
      if (!contactoPorProductor.containsKey(contacto.AccountId)) {
        contactoPorProductor.put(contacto.AccountId, contacto.Id);
      }
    }

    List<PPH_NotificacionService.Envio> envios = new List<PPH_NotificacionService.Envio>();

    for (Plan_de_Siembra__c plan : planesAprobados) {
      Account productor = productores.get(plan.Productor__c);
      PPH_NotificacionService.Envio envio = PPH_NotificacionService.crearEnvio(
        'PPH_Aprobado',
        'Adherido',
        plan,
        contactoPorProductor.get(plan.Productor__c),
        productor != null
          ? productor.Direccion_de_Correo_electronico_del_CUIT__c
          : null,
        productor != null ? productor.N_CUIT__c : null
      );
      if (envio != null) {
        envios.add(envio);
      }
    }

    for (Plan_de_Siembra__c plan : planesRechazados) {
      Account productor = productores.get(plan.Productor__c);
      PPH_NotificacionService.Envio envio = PPH_NotificacionService.crearEnvio(
        'PPH_Rechazado',
        'Rechazado',
        plan,
        contactoPorProductor.get(plan.Productor__c),
        productor != null
          ? productor.Direccion_de_Correo_electronico_del_CUIT__c
          : null,
        productor != null ? productor.N_CUIT__c : null
      );
      if (envio != null) {
        envios.add(envio);
      }
    }

    PPH_NotificacionService.send(envios);
  }
}
