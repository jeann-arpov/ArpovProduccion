public with sharing class BatchApexConvertirVentasInformadas implements Database.Batchable<sObject>, Database.Stateful {
  // Ticket 1916: no convertir ventas con 0 bolsas SF; dejar en Preprocesado para revisión del operador.
  @TestVisible
  private static final String MSG_CANTIDAD_BOLSAS_CERO = ConvertirVentasInformadasResumenUtil.MSG_CANTIDAD_BOLSAS_CERO;

  // Incidente 3473: el flow "Venta CRM - Crear Hectárea Tecnológica" fallaba con
  // QueryException tmpVar1 en un insert masivo. Quedó corregido en septiembre 2026
  // (entra solo en Sembrá Evolución sin HT). Incidente 4497: lote 10 para bajar el
  // tiempo de Convertir Ventas. No subir de golpe; validar este tamaño antes.
  public static final Integer BATCH_SIZE = 10;

  // Lookup filter de Venta__c.Plataforma_Interface__c (isOptional=false).
  // Si el CreatedBy no es un perfil de portal/interfaz, no copiar el lookup:
  // si no, Database.insert falla con FIELD_FILTER_VALIDATION_EXCEPTION
  // y no se convierte (p. ej. carga manual con perfil Administrador).
  @TestVisible
  private static final Set<String> PERFILES_PLATAFORMA_INTERFACE = new Set<String>{
    'Interfaz Ventas',
    'Distribuidor',
    'Interfaces',
    'Obtentor',
    'Líder de Comunidad',
    'Distribuidor Plus',
    'Obtentor Plus',
    'Sembra Evolucion - Lider',
    'Sembra Evolucion - Operador'
  };

  public List<String> errors = new List<String>();
  public Integer convertedCount = 0;
  public Integer skippedBolsasCeroCount = 0;
  @TestVisible
  public Integer skippedNcSinOrigenCount = 0;
  public Integer insertErrorCount = 0;
  private Lote__c lote;
  private Set<Id> recordIds;
  private Set<String> clavesCreditoPendientes = new Set<String>();
  private Set<Id> htsSinCampaniaPendientes = new Set<Id>();

  public BatchApexConvertirVentasInformadas(Lote__c lote) {
    this.lote = lote;
  }

  public BatchApexConvertirVentasInformadas(Lote__c lote, Set<Id> recordIds) {
    this.lote = lote;
    this.recordIds = recordIds;
    System.debug(this.recordIds);
  }

  public Database.QueryLocator start(Database.BatchableContext BC) {
    String qry = 'SELECT Campana_Agricola__c,Campana_de_Ventas__c,Cantidad_de_Bolsas__c,Cantidad_Bolsas_40__c,Categoria__c,Categoria_Portal__c,CreatedById,CreatedDate,CUIT_Destinatario__c,CUIT_Originante__c,Cultivo__c,Destinatario__c,Estado__c,Fecha_de_Facturacion__c,FC_Origen__c,Id,IsDeleted,Kilos_por_Bolsa__c,LastActivityDate,LastModifiedById,LastModifiedDate,Linea_Facturacion__c,Localidad_Destino__c,Name,N_de_Comprobante__c,Originante__c,OwnerId,Producto__c,Provincia_Destino__c,Razon_Social_Destinatario__c,Resultado__c,SystemModstamp,Tipo_de_Comprobante__c,Variedad__c,Venta__c,Venta_Interna__c,Rol_Destinatario__c,Rol_Originante__c FROM Ventas_Informadas__c WHERE Venta__c = null and (Estado__c = null OR Estado__c =\'Preprocesado\') AND Resultado__c = \'OK\' AND Estado__c != \'Pendiente de Validar\' ';

    if (recordIds != null)
      qry += ' AND id in: recordIds';

    return Database.getQueryLocator(qry);
  }

  public void execute(
    Database.BatchableContext BC,
    List<Ventas_Informadas__c> scope
  ) {
    List<Venta__c> ventasToInsert = new List<Venta__c>();

    List<Ventas_Informadas__c> ventasInformadasToUpdate = new List<Ventas_Informadas__c>();

    Map<Id, User> createdByUsers = usuariosCreatedBy(scope);

    for (Ventas_Informadas__c vInformadas : scope) {
      if (
        VentasInformadasExclusionUtil.esPendienteValidarAutoventa(
          vInformadas
        ) ||
        VentasInformadasExclusionUtil.esAutoventaCategoriaNoConvertible(
          vInformadas
        )
      ) {
        continue;
      }
      if (ConvertirVentasInformadasResumenUtil.tieneBolsasCero(vInformadas)) {
        skippedBolsasCeroCount++;
        ventasInformadasToUpdate.add(
          new Ventas_Informadas__c(
            Id = vInformadas.Id,
            Estado__c = 'Preprocesado',
            Resultado__c = MSG_CANTIDAD_BOLSAS_CERO
          )
        );
        continue;
      }
      // NC / Remito de Devolución: no convertir si no hay FC de origen (kilos NC ≤ FC).
      if (
        VentasInformadasNcOrigenUtil.requiereFcOrigenParaConvertir(
          vInformadas
        ) && !VentasInformadasNcOrigenUtil.tieneFcOrigen(vInformadas)
      ) {
        skippedNcSinOrigenCount++;
        ventasInformadasToUpdate.add(
          new Ventas_Informadas__c(
            Id = vInformadas.Id,
            Estado__c = 'Preprocesado',
            Resultado__c = VentasInformadasNcOrigenUtil.MSG_NC_SIN_ORIGEN,
            FC_Origen__c = null
          )
        );
        continue;
      }

      Venta__c venta = new Venta__c();
      venta.Lote__c = lote.Id;
      venta.Campana_Agricola__c = vInformadas.Campana_Agricola__c;
      venta.Canal__c = 'Interfaz';
      venta.Cantidad__c = vInformadas.Cantidad_Bolsas_40__c;
      venta.Cargado_desde_Archivo__c = false;
      venta.Cultivo__c = vInformadas.Cultivo__c;
      venta.Estado__c = 'Completa';
      venta.Fecha__c = Date.newInstance(
        vInformadas.CreatedDate.year(),
        vInformadas.CreatedDate.month(),
        vInformadas.CreatedDate.day()
      );
      venta.Fecha_Facturacion__c = vInformadas.Fecha_de_Facturacion__c;
      venta.Gestor__c = 'ARPOV';
      venta.Nro_de_Comprobante__c = vInformadas.N_de_Comprobante__c;
      venta.Plataforma_Interface__c = plataformaInterfaceSiPasaFiltro(
        vInformadas.CreatedById,
        createdByUsers
      );
      venta.Producto__c = vInformadas.Producto__c;
      venta.Destinatario__c = (vInformadas.Tipo_de_Comprobante__c == 'NC')
        ? vInformadas.Originante__c
        : vInformadas.Destinatario__c;
      venta.Originante__c = (vInformadas.Tipo_de_Comprobante__c == 'NC')
        ? vInformadas.Destinatario__c
        : vInformadas.Originante__c;
      venta.Rol_Destinatario__c = (vInformadas.Tipo_de_Comprobante__c == 'NC')
        ? vInformadas.Rol_Originante__c
        : vInformadas.Rol_Destinatario__c;
      venta.Rol_Originante__c = (vInformadas.Tipo_de_Comprobante__c == 'NC')
        ? vInformadas.Rol_Destinatario__c
        : vInformadas.Rol_Originante__c;
      //venta.Tipo_de_Comprobante__c = vInformadas.Tipo_de_Comprobante__c;
      venta.Origen__c = vInformadas.Id;
      venta.Tipo_de_Comprobante__c = vInformadas.Tipo_de_Comprobante__c;
      venta.Linea_Facturacion__c = vInformadas.Linea_Facturacion__c;
      venta.Provincia_Destino__c = vInformadas.Provincia_Destino__c;
      venta.Localidad_Destino__c = vInformadas.Localidad_Destino__c;
      ventasToInsert.add(venta);
    }

    Boolean diferirCuentas = !ventasToInsert.isEmpty();
    if (diferirCuentas) {
      CuentaGranariaVarietalCreditoService.activarDiferido();
    }

    List<Database.SaveResult> svsrs = new List<Database.SaveResult>();
    try {
      if (diferirCuentas) {
        svsrs = Database.insert(ventasToInsert, false);
      }

    Integer i = 0;

    for (Database.SaveResult svr : svsrs) {
      Venta__c venta = ventasToInsert.get(i);

      if (!svr.isSuccess()) {
        insertErrorCount++;
        this.errors.add(
          String.format(
            'Record {0} : Error {1}',
            new List<String>{ venta.Origen__c, svr.getErrors()[0].getMessage() }
          )
        );
      } else {
        convertedCount++;
        ventasInformadasToUpdate.add(
          new Ventas_Informadas__c(
            Estado__c = 'Procesado',
            Id = venta.Origen__c,
            Venta__c = svr.getId()
          )
        );
      }

      i++;
    }

    if (!ventasInformadasToUpdate.isEmpty()) {
      update ventasInformadasToUpdate;
    }
    } finally {
      if (diferirCuentas) {
        if (clavesCreditoPendientes == null) {
          clavesCreditoPendientes = new Set<String>();
        }
        if (htsSinCampaniaPendientes == null) {
          htsSinCampaniaPendientes = new Set<Id>();
        }
        clavesCreditoPendientes.addAll(
          CuentaGranariaVarietalCreditoService.tomarClavesDiferidas()
        );
        htsSinCampaniaPendientes.addAll(
          CuentaGranariaVarietalCreditoService.tomarHtsSinCampania()
        );
        CuentaGranariaVarietalCreditoService.desactivarDiferido();
      }
    }
  }

  private static Map<Id, User> usuariosCreatedBy(
    List<Ventas_Informadas__c> scope
  ) {
    Set<Id> userIds = new Set<Id>();
    for (Ventas_Informadas__c vi : scope) {
      if (vi.CreatedById != null) {
        userIds.add(vi.CreatedById);
      }
    }
    if (userIds.isEmpty()) {
      return new Map<Id, User>();
    }
    return new Map<Id, User>(
      [SELECT Id, Profile.Name FROM User WHERE Id IN :userIds]
    );
  }

  @TestVisible
  private static Id plataformaInterfaceSiPasaFiltro(
    Id createdById,
    Map<Id, User> createdByUsers
  ) {
    if (createdById == null || createdByUsers == null) {
      return null;
    }
    User createdBy = createdByUsers.get(createdById);
    if (
      createdBy == null ||
      createdBy.Profile == null ||
      !PERFILES_PLATAFORMA_INTERFACE.contains(createdBy.Profile.Name)
    ) {
      return null;
    }
    return createdById;
  }

  public void finish(Database.BatchableContext BC) {
    actualizarCuentasAlFinal();
    guardarResumenEnLote();
    BatchErrorHelper.sendEmail(
      BC.getJobId(),
      errors,
      'Arpov: Errores en BatchApexConvertirVentasInformadas'
    );
  }

  private void actualizarCuentasAlFinal() {
    if (htsSinCampaniaPendientes != null && !htsSinCampaniaPendientes.isEmpty()) {
      try {
        CuentaGranariaVarietalCreditoService.completarCampaniaYAcreditar(
          htsSinCampaniaPendientes
        );
      } catch (Exception ex) {
        errors.add(
          'No se pudo completar la campaña de las HT: ' + ex.getMessage()
        );
      }
    }

    if (clavesCreditoPendientes == null || clavesCreditoPendientes.isEmpty()) {
      return;
    }

    for (String clave : clavesCreditoPendientes) {
      List<String> partes = clave.split('\\|');
      if (partes.size() != 3) {
        continue;
      }
      try {
        CuentaGranariaVarietalCreditoService.recalcularCreditos(
          partes[0],
          partes[1],
          partes[2]
        );
      } catch (Exception ex) {
        errors.add(
          'No se pudo actualizar la cuenta granaria: ' + ex.getMessage()
        );
      }
    }
  }

  private void guardarResumenEnLote() {
    if (lote == null || lote.Id == null) {
      return;
    }

    String resumen = ConvertirVentasInformadasResumenUtil.formatearMensajeResultado(
      convertedCount,
      skippedBolsasCeroCount,
      insertErrorCount,
      insertErrorCount > 0 ? errors : null
    );
    if (String.isBlank(resumen)) {
      return;
    }
    // Text(255) no guarda saltos de línea. El monitor los repone.
    resumen = resumen.replace('\n', ' || ');
    if (resumen.length() > 255) {
      resumen = resumen.substring(0, 252) + '...';
    }

    try {
      update new Lote__c(Id = lote.Id, Descripcion__c = resumen);
    } catch (Exception ex) {
      errors.add('No se pudo guardar el resumen en el lote: ' + ex.getMessage());
    }
  }
}
