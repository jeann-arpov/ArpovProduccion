/**
 * Ventas_Informadas__c: cultivo de campaña, sync Variedad/Categoría portal,
 * validación cultivo campaña vs variedad y Producto__c al cambiar campaña/variedad/categoría.
 */
public without sharing class VentasInformadasTriggerHandler extends TriggerHandler {
  private static final Map<String, String> EXTERNO_A_INTERNO = new Map<String, String>{
    'FC' => 'FC',
    'NC' => 'NC',
    'Remito' => 'FC',
    'REMITO' => 'FC',
    'Remito de Devolución' => 'NC',
    'Remito de Devolucion' => 'NC'
  };

  // #4129: caches por transacción para catálogos maestros usados en cada chunk de 200
  // registros del trigger (evita repetir queries de Campaña/Variedad/Product2/Account).
  @TestVisible
  private static Map<Id, Campana_Agricola__c> campanaByIdCache = new Map<Id, Campana_Agricola__c>();
  @TestVisible
  private static Map<Id, Variedad__c> variedadByIdCache = new Map<Id, Variedad__c>();
  @TestVisible
  private static Map<String, Variedad__c> variedadByCultivarCache = new Map<String, Variedad__c>();
  @TestVisible
  private static Set<String> cultivaresValidacionConsultados = new Set<String>();
  @TestVisible
  private static Map<String, Id> productoSfByClaveCache = new Map<String, Id>();
  @TestVisible
  private static Set<String> clavesProductoSfConsultadas = new Set<String>();
  @TestVisible
  private static Map<Id, Account> accountRolByIdCache = new Map<Id, Account>();

  // #4129: evita que BeforeUpdate vuelva a correr VentasInformadasNcOrigenUtil.aplicar
  // sobre las NCs que reenlazarNcsHuerfanas acaba de vincular y actualizar.
  @TestVisible
  private static Boolean enActualizacionReenlaceNc = false;

  @TestVisible
  private static void clearTransactionCaches() {
    campanaByIdCache.clear();
    variedadByIdCache.clear();
    variedadByCultivarCache.clear();
    cultivaresValidacionConsultados.clear();
    productoSfByClaveCache.clear();
    clavesProductoSfConsultadas.clear();
    accountRolByIdCache.clear();
  }

  private static Map<Id, Variedad__c> getVariedadesById(Set<Id> variedadIds) {
    Map<Id, Variedad__c> result = new Map<Id, Variedad__c>();
    if (variedadIds == null || variedadIds.isEmpty()) {
      return result;
    }
    Set<Id> faltantes = new Set<Id>();
    for (Id vid : variedadIds) {
      if (vid != null && !variedadByIdCache.containsKey(vid)) {
        faltantes.add(vid);
      }
    }
    if (!faltantes.isEmpty()) {
      for (Variedad__c v : [
        SELECT
          Id,
          Name,
          Cultivar_INASE__c,
          Cultivo__c,
          Cultivo__r.Name,
          Obtentor_Comercializa__c
        FROM Variedad__c
        WHERE Id IN :faltantes
      ]) {
        variedadByIdCache.put(v.Id, v);
      }
      for (Id vid : faltantes) {
        if (!variedadByIdCache.containsKey(vid)) {
          variedadByIdCache.put(vid, null);
        }
      }
    }
    for (Id vid : variedadIds) {
      Variedad__c v = variedadByIdCache.get(vid);
      if (v != null) {
        result.put(vid, v);
      }
    }
    return result;
  }

  public override void beforeInsert() {
    List<Ventas_Informadas__c> ventas = (List<Ventas_Informadas__c>) Trigger.new;
    procesarBeforeSave(ventas, null);
  }

  public override void beforeUpdate() {
    List<Ventas_Informadas__c> ventas = (List<Ventas_Informadas__c>) Trigger.new;
    Map<Id, Ventas_Informadas__c> oldMap = (Map<Id, Ventas_Informadas__c>) Trigger.oldMap;
    procesarBeforeSave(ventas, oldMap);
  }

  public override void afterInsert() {
    reenlazarNcsSiHayFcs((List<Ventas_Informadas__c>) Trigger.new);
  }

  public override void afterUpdate() {
    reenlazarNcsSiHayFcs((List<Ventas_Informadas__c>) Trigger.new);
  }

  /**
   * Enriquecimiento "portal" para Ventas Informadas cargadas por API (backfill).
   * Reutiliza los pasos del before-save sin las validaciones nuevas de import.
   */
  public static void completarEnriquecimientoPortal(
    List<Ventas_Informadas__c> ventas
  ) {
    completarEnriquecimientoPortal(ventas, false);
  }

  public static void completarEnriquecimientoPortal(
    List<Ventas_Informadas__c> ventas,
    Boolean omitirCuit
  ) {
    if (ventas == null || ventas.isEmpty()) {
      return;
    }
    aplicarCultivoDesdeCampana(ventas);
    sincronizarCategoria(ventas, null);
    sincronizarTextoVariedadDesdeLookup(ventas);
    actualizarProducto(ventas, null);
    if (omitirCuit != true) {
      resolverCuentasDesdeCuit(ventas);
      aplicarRolesDesdeCuentas(ventas);
    }
  }

  /**
   * Si entra/actualiza una FC, intenta vincular NCs que quedaron "sin Origen"
   * (caso: primero NC, después FC).
   */
  @TestVisible
  public static void reenlazarNcsSiHayFcs(List<Ventas_Informadas__c> ventas) {
    if (
      VentasInformadasNcOrigenUtil.bypassReenlace ||
      ventas == null ||
      ventas.isEmpty()
    ) {
      return;
    }
    List<Ventas_Informadas__c> ncs = VentasInformadasNcOrigenUtil.reenlazarNcsHuerfanas(
      ventas,
      null
    );
    if (ncs.isEmpty()) {
      return;
    }
    VentasInformadasNcOrigenUtil.bypassReenlace = true;
    enActualizacionReenlaceNc = true;
    try {
      update ncs;
    } finally {
      enActualizacionReenlaceNc = false;
      VentasInformadasNcOrigenUtil.bypassReenlace = false;
    }
  }

  @TestVisible
  private static void procesarBeforeSave(
    List<Ventas_Informadas__c> ventas,
    Map<Id, Ventas_Informadas__c> oldMap
  ) {
    if (ventas == null || ventas.isEmpty()) {
      return;
    }

    sincronizarTipoComprobante(ventas, oldMap);
    VentasInformadasApiNormalizer.normalizarBeforeSave(ventas, oldMap);
    aplicarCultivoDesdeCampana(ventas);
    sincronizarCategoria(ventas, oldMap);
    sincronizarTextoVariedadDesdeLookup(ventas);
    validarCultivoCampanaConVariedad(ventas, oldMap);
    actualizarProducto(ventas, oldMap);
    // Checkbox regalía comercial → Tipo Material + producto RC (o revertir al desmarcar).
    VentasInformadasTipoMaterialUtil.aplicarBeforeSave(ventas, oldMap);
    VentasInformadasExclusionUtil.marcarPendientesValidarSiCorresponde(ventas);
    resolverCuentasDesdeCuit(ventas);
    aplicarRolesDesdeCuentas(ventas);
    // NC: intentar vincular FC Origen ya existente (misma planilla se resuelve en el batch).
    if (!enActualizacionReenlaceNc) {
      VentasInformadasNcOrigenUtil.aplicar(ventas);
    }
    // Incidente 3593: autoventa sin compra previa. Validar autoventa deja el Resultado en OK.
    VentasInformadasAutoventaOrigenUtil.aplicar(ventas, oldMap);
    // Ticket 1916: bolsas SF = 0 → Resultado al crear/editar (no recién al convertir).
    ConvertirVentasInformadasResumenUtil.aplicarValidacionBolsasAlGuardar(
      ventas
    );
  }

  /** Completa Originante / Destinatario / roles desde CUIT cuando el import no pudo resolver lookups. */
  @TestVisible
  private static void resolverCuentasDesdeCuit(
    List<Ventas_Informadas__c> ventas
  ) {
    if (ventas == null || ventas.isEmpty()) {
      return;
    }

    Set<String> cultivares = new Set<String>();
    for (Ventas_Informadas__c venta : ventas) {
      if (String.isNotBlank(venta.Variedad__c)) {
        cultivares.add(venta.Variedad__c);
      }
    }
    Map<String, Id> obtentorComercializaByVariedad = VentasInformadasCuitResolver.mapObtentorComercializaPorVariedad(
      cultivares
    );

    List<Ventas_Informadas__c> ventasAResolver = new List<Ventas_Informadas__c>();
    for (Ventas_Informadas__c venta : ventas) {
      Id obtComId = String.isNotBlank(venta.Variedad__c)
        ? obtentorComercializaByVariedad.get(venta.Variedad__c)
        : null;

      Boolean tieneCuitOrigen = String.isNotBlank(venta.CUIT_Originante__c);
      Boolean tieneCuitDest = String.isNotBlank(venta.CUIT_Destinatario__c);
      Boolean faltaLookup =
        (venta.Destinatario__c == null && tieneCuitDest) ||
        (venta.Originante__c == null && tieneCuitOrigen);

      // Con variedad conocida, re-resolver siempre (corrige flow/lookup que elige la primera cuenta por CUIT).
      if (faltaLookup || obtComId != null) {
        ventasAResolver.add(venta);
      }
    }
    if (!ventasAResolver.isEmpty()) {
      VentasInformadasCuitResolver.aplicarOriginanteYDestinatarioBulk(
        ventasAResolver,
        obtentorComercializaByVariedad
      );
    }
  }

  /** Rol vacío, o Obtentor que puede pasar a Distribuidor si la variedad es de otro. */
  private static Boolean debeAjustarRolOriginante(Ventas_Informadas__c venta) {
    return venta != null &&
      venta.Originante__c != null &&
      (String.isBlank(venta.Rol_Originante__c) ||
      venta.Rol_Originante__c == 'Obtentor');
  }

  /**
   * Completa Rol Originante / Destinatario cuando el lookup ya está informado
   * (p. ej. flow before-save Venta_Informada_Razon_Social_Desde_CUIT setea Destinatario__c).
   * Si el rol ya vino Obtentor y la variedad la comercializa otro obtentor, pasa a Distribuidor.
   */
  @TestVisible
  private static void aplicarRolesDesdeCuentas(
    List<Ventas_Informadas__c> ventas
  ) {
    if (ventas == null || ventas.isEmpty()) {
      return;
    }

    Set<Id> accountIds = new Set<Id>();
    Set<Id> variedadIds = new Set<Id>();
    Set<String> cultivares = new Set<String>();
    for (Ventas_Informadas__c venta : ventas) {
      if (debeAjustarRolOriginante(venta)) {
        accountIds.add(venta.Originante__c);
        if (venta.Variedad_INASE__c != null) {
          variedadIds.add(venta.Variedad_INASE__c);
        }
        if (String.isNotBlank(venta.Variedad__c)) {
          cultivares.add(venta.Variedad__c);
        }
      }
      if (
        venta.Destinatario__c != null &&
        String.isBlank(venta.Rol_Destinatario__c)
      ) {
        accountIds.add(venta.Destinatario__c);
      }
    }
    if (accountIds.isEmpty()) {
      return;
    }

    Set<Id> missingAccountIds = new Set<Id>();
    for (Id accId : accountIds) {
      if (!accountRolByIdCache.containsKey(accId)) {
        missingAccountIds.add(accId);
      }
    }
    if (!missingAccountIds.isEmpty()) {
      for (Account acc : [
        SELECT Id, N_CUIT__c, Type, RecordType.DeveloperName, Name
        FROM Account
        WHERE Id IN :missingAccountIds
      ]) {
        accountRolByIdCache.put(acc.Id, acc);
      }
      for (Id accId : missingAccountIds) {
        if (!accountRolByIdCache.containsKey(accId)) {
          accountRolByIdCache.put(accId, null);
        }
      }
    }
    Map<Id, Account> accountsById = new Map<Id, Account>();
    for (Id accId : accountIds) {
      Account acc = accountRolByIdCache.get(accId);
      if (acc != null) {
        accountsById.put(accId, acc);
      }
    }

    Map<Id, Id> obtentorPorVariedadId = new Map<Id, Id>();
    if (!variedadIds.isEmpty()) {
      for (Variedad__c variedad : getVariedadesById(variedadIds).values()) {
        if (variedad.Obtentor_Comercializa__c != null) {
          obtentorPorVariedadId.put(
            variedad.Id,
            variedad.Obtentor_Comercializa__c
          );
        }
      }
    }
    Map<String, Id> obtentorPorCultivar = VentasInformadasCuitResolver.mapObtentorComercializaPorVariedad(
      cultivares
    );
    Set<Id> obtentoresNeogen = new Set<Id>();
    obtentoresNeogen.addAll(obtentorPorVariedadId.values());
    obtentoresNeogen.addAll(obtentorPorCultivar.values());
    VentaNeogenAca.precargar(ventas, obtentoresNeogen);

    for (Ventas_Informadas__c venta : ventas) {
      venta.CUIT_Originante__c = CrearVentaInformadaLWCController.limpiarCuit(
        venta.CUIT_Originante__c
      );
      venta.CUIT_Destinatario__c = CrearVentaInformadaLWCController.limpiarCuit(
        venta.CUIT_Destinatario__c
      );
      if (venta.Venta_Interna__c != true) {
        venta.Venta_Interna__c =
          venta.CUIT_Destinatario__c == venta.CUIT_Originante__c &&
          String.isNotBlank(venta.CUIT_Originante__c);
      }

      if (debeAjustarRolOriginante(venta)) {
        Account originante = accountsById.get(venta.Originante__c);
        if (originante != null) {
          Id obtComId = venta.Variedad_INASE__c != null
            ? obtentorPorVariedadId.get(venta.Variedad_INASE__c)
            : null;
          if (obtComId == null && String.isNotBlank(venta.Variedad__c)) {
            obtComId = obtentorPorCultivar.get(venta.Variedad__c);
          }
          VentasInformadasCuitResolver.aplicarRolOriginante(
            venta,
            originante,
            obtComId
          );
        }
      }

      if (venta.Venta_Interna__c == true) {
        VentasInformadasCuitResolver.aplicarVentaInterna(venta, accountsById);
        continue;
      }

      if (
        venta.Destinatario__c != null &&
        String.isBlank(venta.Rol_Destinatario__c)
      ) {
        Account destinatario = accountsById.get(venta.Destinatario__c);
        if (destinatario != null) {
          VentasInformadasCuitResolver.aplicarRolDestinatario(
            venta,
            destinatario
          );
        }
      }
    }
  }

  @TestVisible
  private static void aplicarCultivoDesdeCampana(
    List<Ventas_Informadas__c> ventas
  ) {
    if (ventas == null || ventas.isEmpty()) {
      return;
    }

    Set<Id> campanaIdsFaltantes = new Set<Id>();
    for (Ventas_Informadas__c venta : ventas) {
      if (
        venta.Campana_Agricola__c != null &&
        !campanaByIdCache.containsKey(venta.Campana_Agricola__c)
      ) {
        campanaIdsFaltantes.add(venta.Campana_Agricola__c);
      }
    }

    if (!campanaIdsFaltantes.isEmpty()) {
      for (Campana_Agricola__c campana : [
        SELECT Id, Ano__c, Cultivo__c, Cultivo__r.Name
        FROM Campana_Agricola__c
        WHERE Id IN :campanaIdsFaltantes
      ]) {
        campanaByIdCache.put(campana.Id, campana);
      }
      for (Id cid : campanaIdsFaltantes) {
        if (!campanaByIdCache.containsKey(cid)) {
          campanaByIdCache.put(cid, null);
        }
      }
    }

    for (Ventas_Informadas__c venta : ventas) {
      if (venta.Campana_Agricola__c == null) {
        venta.Cultivo_campa_a__c = null;
        venta.Cultivo__c = null;
        continue;
      }

      Campana_Agricola__c campana = campanaByIdCache.get(
        venta.Campana_Agricola__c
      );
      if (campana == null || campana.Cultivo__c == null) {
        venta.Cultivo_campa_a__c = null;
        venta.Cultivo__c = null;
        continue;
      }

      venta.Cultivo__c = campana.Cultivo__c;
      venta.Campana_de_Ventas__c = campana.Ano__c;
      if (
        campana.Cultivo__r != null && String.isNotBlank(campana.Cultivo__r.Name)
      ) {
        venta.Cultivo_campa_a__c = campana.Cultivo__r.Name;
      } else {
        venta.Cultivo_campa_a__c = null;
      }
    }
  }

  /** Categoria_Portal__c (picklist UI) y Categoria__c (texto histórico/import) alineados. */
  @TestVisible
  private static void sincronizarCategoria(
    List<Ventas_Informadas__c> ventas,
    Map<Id, Ventas_Informadas__c> oldMap
  ) {
    for (Ventas_Informadas__c venta : ventas) {
      Ventas_Informadas__c oldV = oldMap != null &&
        venta.Id != null
        ? oldMap.get(venta.Id)
        : null;

      if (String.isNotBlank(venta.Categoria_Portal__c)) {
        venta.Categoria__c = venta.Categoria_Portal__c;
      } else if (
        oldV != null &&
        String.isNotBlank(oldV.Categoria_Portal__c) &&
        String.isBlank(venta.Categoria_Portal__c)
      ) {
        venta.Categoria__c = null;
      } else if (String.isNotBlank(venta.Categoria__c)) {
        venta.Categoria_Portal__c = venta.Categoria__c;
      }

      normalizarCategoriaCanonica(venta);
    }
  }

  /** Plantilla Excel: si llega Original/Fundadora/Origina en Categoria__c, guardar como Original o Fundadora. */
  @TestVisible
  private static void normalizarCategoriaCanonica(Ventas_Informadas__c venta) {
    if (venta == null) {
      return;
    }
    String raw = String.isNotBlank(venta.Categoria_Portal__c)
      ? venta.Categoria_Portal__c
      : venta.Categoria__c;
    if (String.isBlank(raw)) {
      return;
    }
    String canon = lwcVentasImportFromExcel.normalizeCategoria(raw);
    if (String.isNotBlank(canon)) {
      venta.Categoria__c = canon;
      venta.Categoria_Portal__c = canon;
    }
  }

  /** Cultivar INASE (texto) desde el lookup de Variedad cuando falta. */
  @TestVisible
  private static void sincronizarTextoVariedadDesdeLookup(
    List<Ventas_Informadas__c> ventas
  ) {
    Set<Id> variedadIds = new Set<Id>();
    for (Ventas_Informadas__c venta : ventas) {
      Id lookupId = variedadLookupId(venta);
      if (lookupId != null) {
        variedadIds.add(lookupId);
      }
    }

    if (variedadIds.isEmpty()) {
      return;
    }

    Map<Id, Variedad__c> variedadPorId = getVariedadesById(variedadIds);

    for (Ventas_Informadas__c venta : ventas) {
      Id lookupId = variedadLookupId(venta);
      if (lookupId == null) {
        continue;
      }
      Variedad__c variedad = variedadPorId.get(lookupId);
      if (variedad != null && String.isNotBlank(variedad.Cultivar_INASE__c)) {
        venta.Variedad__c = variedad.Cultivar_INASE__c;
      }
    }
  }

  /**
   * Si hay Campaña Agrícola y Variedad, el cultivo de la campaña debe coincidir con el de la variedad.
   * Se ejecuta al insertar o al cambiar campaña / variedad.
   */
  @TestVisible
  private static void validarCultivoCampanaConVariedad(
    List<Ventas_Informadas__c> ventas,
    Map<Id, Ventas_Informadas__c> oldMap
  ) {
    Set<Id> variedadIds = new Set<Id>();
    for (Ventas_Informadas__c venta : ventas) {
      if (!debeValidarCultivo(venta, oldMap)) {
        continue;
      }
      Id lookupId = variedadLookupId(venta);
      if (lookupId != null) {
        variedadIds.add(lookupId);
      }
    }

    Map<Id, Variedad__c> variedadPorId = getVariedadesById(variedadIds);

    Set<String> cultivaresTexto = new Set<String>();
    Set<String> cultivaresTextoFaltantes = new Set<String>();
    for (Ventas_Informadas__c venta : ventas) {
      if (!debeValidarCultivo(venta, oldMap)) {
        continue;
      }
      if (
        variedadLookupId(venta) == null && String.isNotBlank(venta.Variedad__c)
      ) {
        cultivaresTexto.add(venta.Variedad__c);
        if (!cultivaresValidacionConsultados.contains(venta.Variedad__c)) {
          cultivaresTextoFaltantes.add(venta.Variedad__c);
        }
      }
    }

    if (!cultivaresTextoFaltantes.isEmpty()) {
      for (Variedad__c variedad : [
        SELECT Id, Cultivo__c, Name, Cultivar_INASE__c
        FROM Variedad__c
        WHERE Cultivar_INASE__c IN :cultivaresTextoFaltantes
      ]) {
        if (!variedadByCultivarCache.containsKey(variedad.Cultivar_INASE__c)) {
          variedadByCultivarCache.put(variedad.Cultivar_INASE__c, variedad);
        }
      }
      cultivaresValidacionConsultados.addAll(cultivaresTextoFaltantes);
    }

    Map<String, Variedad__c> variedadPorCultivar = new Map<String, Variedad__c>();
    for (String cv : cultivaresTexto) {
      if (variedadByCultivarCache.containsKey(cv)) {
        variedadPorCultivar.put(cv, variedadByCultivarCache.get(cv));
      }
    }

    for (Ventas_Informadas__c venta : ventas) {
      if (!debeValidarCultivo(venta, oldMap)) {
        continue;
      }

      if (venta.Campana_Agricola__c == null || venta.Cultivo__c == null) {
        continue;
      }

      Id variedadId = variedadLookupId(venta);
      Id cultivoVariedad = null;
      String nombreVariedad = null;

      if (variedadId != null) {
        Variedad__c variedad = variedadPorId.get(variedadId);
        if (variedad == null) {
          continue;
        }
        cultivoVariedad = variedad.Cultivo__c;
        nombreVariedad = variedad.Name;
      } else if (String.isNotBlank(venta.Variedad__c)) {
        Variedad__c variedad = variedadPorCultivar.get(venta.Variedad__c);
        if (variedad == null) {
          continue;
        }
        cultivoVariedad = variedad.Cultivo__c;
        nombreVariedad = variedad.Name;
      } else {
        continue;
      }

      if (cultivoVariedad != null && cultivoVariedad != venta.Cultivo__c) {
        venta.addError(
          'La Variedad' +
            (nombreVariedad != null ? ' "' + nombreVariedad + '"' : '') +
            ' no corresponde al cultivo de la Campaña Agrícola seleccionada. ' +
            'Elegí una variedad del mismo cultivo o cambiá la campaña.'
        );
      }
    }
  }

  /**
   * Recalcula Producto__c cuando cambia alguno de los 3 ejes de selección:
   * Campaña Agrícola, Variedad (lookup/texto) o Categoría (Categoria_Portal__c / Categoria__c).
   * Usa Cultivar INASE + Categoría contra Product2 Semilla Fiscalizada (misma lógica que alta LWC / reproceso).
   */
  @TestVisible
  private static void actualizarProducto(
    List<Ventas_Informadas__c> ventas,
    Map<Id, Ventas_Informadas__c> oldMap
  ) {
    List<Ventas_Informadas__c> paraProducto = new List<Ventas_Informadas__c>();

    for (Ventas_Informadas__c venta : ventas) {
      Ventas_Informadas__c oldV = oldMap != null &&
        venta.Id != null
        ? oldMap.get(venta.Id)
        : null;
      if (!debeRecalcularProducto(venta, oldV)) {
        continue;
      }
      paraProducto.add(venta);
    }

    if (paraProducto.isEmpty()) {
      return;
    }

    Set<String> cultivaresFaltantes = new Set<String>();
    Set<String> categoriasFaltantes = new Set<String>();
    Set<String> clavesPendientes = new Set<String>();
    for (Ventas_Informadas__c venta : paraProducto) {
      if (
        String.isBlank(venta.Variedad__c) || String.isBlank(venta.Categoria__c)
      ) {
        continue;
      }
      String clave = claveProducto(venta.Variedad__c, venta.Categoria__c);
      if (!clavesProductoSfConsultadas.contains(clave)) {
        clavesPendientes.add(clave);
        cultivaresFaltantes.add(venta.Variedad__c);
        categoriasFaltantes.add(venta.Categoria__c);
      }
    }

    if (!cultivaresFaltantes.isEmpty() && !categoriasFaltantes.isEmpty()) {
      for (Product2 producto : [
        SELECT
          Id,
          Cultivar_Inase__c,
          Categoria__c,
          Unidad_de_Medida__c,
          Cultivo__r.Unidad_de_Medida_Por_Defecto__c
        FROM Product2
        WHERE
          Cultivar_Inase__c IN :cultivaresFaltantes
          AND Categoria__c IN :categoriasFaltantes
          AND Family = 'Semilla Fiscalizada'
          AND IsActive = TRUE
      ]) {
        if (
          producto.Cultivo__r != null &&
          producto.Cultivo__r.Unidad_de_Medida_Por_Defecto__c ==
          producto.Unidad_de_Medida__c
        ) {
          productoSfByClaveCache.put(
            claveProducto(producto.Cultivar_Inase__c, producto.Categoria__c),
            producto.Id
          );
        }
      }
      clavesProductoSfConsultadas.addAll(clavesPendientes);
    }

    for (Ventas_Informadas__c venta : paraProducto) {
      if (
        String.isBlank(venta.Variedad__c) || String.isBlank(venta.Categoria__c)
      ) {
        venta.Producto__c = null;
        continue;
      }
      venta.Producto__c = productoSfByClaveCache.get(
        claveProducto(venta.Variedad__c, venta.Categoria__c)
      );
    }
  }

  @TestVisible
  private static Id variedadLookupId(Ventas_Informadas__c venta) {
    if (venta == null) {
      return null;
    }
    return venta.Variedad_INASE__c;
  }

  @TestVisible
  private static Boolean debeValidarCultivo(
    Ventas_Informadas__c venta,
    Map<Id, Ventas_Informadas__c> oldMap
  ) {
    if (venta.Campana_Agricola__c == null) {
      return false;
    }
    if (
      variedadLookupId(venta) != null || String.isNotBlank(venta.Variedad__c)
    ) {
      Ventas_Informadas__c oldV = oldMap != null &&
        venta.Id != null
        ? oldMap.get(venta.Id)
        : null;
      if (oldV == null) {
        return true;
      }
      return venta.Campana_Agricola__c != oldV.Campana_Agricola__c ||
        venta.Variedad_INASE__c != oldV.Variedad_INASE__c ||
        venta.Variedad__c != oldV.Variedad__c;
    }
    return false;
  }

  @TestVisible
  private static Boolean debeRecalcularProducto(
    Ventas_Informadas__c venta,
    Ventas_Informadas__c oldV
  ) {
    if (oldV == null) {
      return true;
    }
    return venta.Campana_Agricola__c != oldV.Campana_Agricola__c ||
      venta.Variedad_INASE__c != oldV.Variedad_INASE__c ||
      venta.Variedad__c != oldV.Variedad__c ||
      venta.Categoria__c != oldV.Categoria__c ||
      venta.Categoria_Portal__c != oldV.Categoria_Portal__c;
  }

  @TestVisible
  private static String claveProducto(String cultivarInase, String categoria) {
    return (cultivarInase == null ? '' : cultivarInase) +
      '|' +
      (categoria == null ? '' : categoria);
  }

  /**
   * Mantiene alineados Tipo_Comprobante_Externo__c (FC/NC/Remito/Remito de Devolución)
   * y Tipo_de_Comprobante__c (FC/NC interno). Se ejecuta antes del normalizador API.
   */
  @TestVisible
  private static void sincronizarTipoComprobante(
    List<Ventas_Informadas__c> ventas,
    Map<Id, Ventas_Informadas__c> oldMap
  ) {
    for (Ventas_Informadas__c venta : ventas) {
      Ventas_Informadas__c oldV = oldMap != null &&
        venta.Id != null
        ? oldMap.get(venta.Id)
        : null;

      if (oldV == null) {
        aplicarTipoComprobanteInicial(venta);
        continue;
      }

      Boolean internoCambio =
        venta.Tipo_de_Comprobante__c != oldV.Tipo_de_Comprobante__c;
      Boolean externoCambio =
        venta.Tipo_Comprobante_Externo__c != oldV.Tipo_Comprobante_Externo__c;

      if (internoCambio && !externoCambio) {
        venta.Tipo_Comprobante_Externo__c = resolverExternoPorCambioInterno(
          oldV.Tipo_Comprobante_Externo__c,
          venta.Tipo_de_Comprobante__c
        );
      } else if (externoCambio && !internoCambio) {
        aplicarInternoDesdeExterno(venta);
      }
    }
  }

  @TestVisible
  private static void aplicarTipoComprobanteInicial(
    Ventas_Informadas__c venta
  ) {
    if (String.isNotBlank(venta.Tipo_Comprobante_Externo__c)) {
      aplicarInternoDesdeExterno(venta);
    } else if (venta.Tipo_de_Comprobante__c == 'NC') {
      venta.Tipo_Comprobante_Externo__c = 'NC';
    } else if (venta.Tipo_de_Comprobante__c == 'FC') {
      venta.Tipo_Comprobante_Externo__c = 'FC';
    }
  }

  @TestVisible
  private static void aplicarInternoDesdeExterno(Ventas_Informadas__c venta) {
    String ext = venta.Tipo_Comprobante_Externo__c;
    if (EXTERNO_A_INTERNO.containsKey(ext)) {
      venta.Tipo_de_Comprobante__c = EXTERNO_A_INTERNO.get(ext);
    }
  }

  @TestVisible
  private static String resolverExternoPorCambioInterno(
    String oldExterno,
    String newInterno
  ) {
    String extNorm = normalizarExterno(oldExterno);

    if (newInterno == 'NC') {
      if (extNorm == 'Remito') {
        return 'Remito de Devolución';
      }
      if (extNorm == 'Remito de Devolución') {
        return 'Remito de Devolución';
      }
      return 'NC';
    }
    if (newInterno == 'FC') {
      if (extNorm == 'Remito de Devolución') {
        return 'Remito';
      }
      if (extNorm == 'Remito') {
        return 'Remito';
      }
      return 'FC';
    }
    return oldExterno;
  }

  @TestVisible
  private static String normalizarExterno(String externo) {
    if (externo == 'REMITO') {
      return 'Remito';
    }
    return externo;
  }
}