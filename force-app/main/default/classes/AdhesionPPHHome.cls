public without sharing class AdhesionPPHHome {
    
    @AuraEnabled
    public static List<CultivoParametro> getLoadData(){
        
        Map<Id, Cultivo__c> cultivosSE = new Map<Id, Cultivo__c>([SELECT Id, Name FROM Cultivo__c WHERE Sembra_Evolucion__c = true]);

        Map<Id, List<Parametro_PPH__c>> mapCultivoParametros = new Map<Id, List<Parametro_PPH__c>>();
        Set<Id> parametrosIds = new Set<Id>();
        for(Parametro_PPH__c parametro : [
                SELECT Id,
                    Name,
                    Cultivo__c,
                    Fecha_Inicio_Adhesion_PPH__c, 
                    Fecha_Fin_Adhesion_PPH__c,
                    Fecha_Inicio_Rectificacion_1__c, 
                    Fecha_Inicio_Rectificacion_2__c, 
                    Fecha_Fin_Rectificacion_1__c,
                    Fecha_Fin_Rectificacion_2__c
                FROM Parametro_PPH__c
                WHERE Cultivo__c IN :cultivosSE.keySet()
                ORDER BY CreatedDate desc]){

            if(!mapCultivoParametros.containsKey(parametro.Cultivo__c)){
                mapCultivoParametros.put(parametro.Cultivo__c, new List<Parametro_PPH__c>());
            }
            if(mapCultivoParametros.get(parametro.Cultivo__c).size() < 2){
                mapCultivoParametros.get(parametro.Cultivo__c).add(parametro);
                parametrosIds.add(parametro.Id);
            }
        }

        Map<Id, Plan_de_Siembra__c> mapParamPlanSiembra = new Map<Id, Plan_de_Siembra__c>();
        for(Plan_de_Siembra__c plan : [
            SELECT Id, Name, Parametro_PPH__c, Estado__c, Version__c, Terminos_y_Condiciones__c
            FROM Plan_de_Siembra__c
            WHERE Parametro_PPH__c IN :parametrosIds
            AND Estado__c NOT IN ('Cancelado')
            AND Productor__c = :CrearCompraController.getAccount().Id
            ORDER BY CreatedDate DESC, Id DESC
        ]){
            Plan_de_Siembra__c actual = mapParamPlanSiembra.get(plan.Parametro_PPH__c);
            if (actual == null || (actual.Estado__c == 'En Preparación' && plan.Estado__c != 'En Preparación')) {
                mapParamPlanSiembra.put(plan.Parametro_PPH__c, plan);
            }
        }

        Map<Id, List<String>> planEstablecimientoNames = new Map<Id, List<String>>();
        Set<Id> planIds = new Set<Id>();
        for (Plan_de_Siembra__c plan : mapParamPlanSiembra.values()) {
            planIds.add(plan.Id);
        }
        for (Establecimiento_PPH__c estPph : [
            SELECT Plan_de_Siembra__c, Establecimiento__r.Name
            FROM Establecimiento_PPH__c
            WHERE Plan_de_Siembra__c IN :planIds
            ORDER BY CreatedDate ASC
        ]) {
            if (!planEstablecimientoNames.containsKey(estPph.Plan_de_Siembra__c)) {
                planEstablecimientoNames.put(estPph.Plan_de_Siembra__c, new List<String>());
            }
            if (estPph.Establecimiento__r?.Name != null) {
                planEstablecimientoNames.get(estPph.Plan_de_Siembra__c).add(estPph.Establecimiento__r.Name);
            }
        }

        Map<Id, Id> tycPorParametro = getTycPorParametro(parametrosIds, isGrandesCuentas());

        List<CultivoParametro> cultivosParams = new List<CultivoParametro>();

        for(Id cultivoId : cultivosSE.keySet()){
            if(mapCultivoParametros.containsKey(cultivoId)) {
                List<Parametro_PPH__c> parametrosSf = mapCultivoParametros.get(cultivoId);  
                List<Parametro> parametros = new List<Parametro>();
                for(Parametro_PPH__c param : parametrosSf){
                    parametros.add(new Parametro(
                        param,
                        mapParamPlanSiembra.get(param.Id),
                        tycPorParametro.get(param.Id),
                        planEstablecimientoNames
                    ));
                }

                cultivosParams.add(new CultivoParametro(cultivosSE.get(cultivoId), parametros));
            }
        }

        return cultivosParams;
    }

    private static Boolean isGrandesCuentas() {
        return !Test.isRunningTest() && CrearCompraController.getAccount().Grandes_Cuentas__c == true;
    }

    // Prioridad por parametro: T&C de Grandes Cuentas (solo GC) > T&C general > cualquier otro adjunto.
    @TestVisible
    private static Map<Id, Id> getTycPorParametro(Set<Id> parametrosIds, Boolean grandesCuentas) {
        Map<Id, Id> documentoPorParametro = new Map<Id, Id>();
        Map<Id, Integer> prioridadPorParametro = new Map<Id, Integer>();
        if (parametrosIds.isEmpty()) return documentoPorParametro;

        for (ContentDocumentLink link : [
            SELECT LinkedEntityId, ContentDocumentId, ContentDocument.Title
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :parametrosIds
            ORDER BY ContentDocument.CreatedDate DESC
        ]) {
            String titulo = link.ContentDocument.Title == null ? '' : link.ContentDocument.Title;
            Boolean esTyc = titulo.startsWithIgnoreCase('TyC');
            Boolean esGC = titulo.containsIgnoreCase('- GC');

            Integer prioridad = 1;
            if (esTyc && esGC) prioridad = grandesCuentas ? 3 : 0;
            else if (esTyc) prioridad = 2;

            Integer actual = prioridadPorParametro.containsKey(link.LinkedEntityId)
                ? prioridadPorParametro.get(link.LinkedEntityId)
                : 0;
            if (prioridad > actual) {
                prioridadPorParametro.put(link.LinkedEntityId, prioridad);
                documentoPorParametro.put(link.LinkedEntityId, link.ContentDocumentId);
            }
        }
        return documentoPorParametro;
    }

    @AuraEnabled
    public static List<TycDocumento> getTycDocumentos() {
        List<Parametro_PPH__c> parametros = [
            SELECT Id, Name, Cultivo__c, Cultivo__r.Name
            FROM Parametro_PPH__c
            WHERE Cultivo__r.Sembra_Evolucion__c = true
            ORDER BY Fecha_Inicio_Adhesion_PPH__c DESC NULLS LAST, CreatedDate DESC
        ];

        Map<Id, Id> tycPorParametro = getTycPorParametro(new Map<Id, Parametro_PPH__c>(parametros).keySet(), isGrandesCuentas());

        Map<Id, TycDocumento> tycByCultivo = new Map<Id, TycDocumento>();
        for (Parametro_PPH__c param : parametros) {
            if (tycByCultivo.containsKey(param.Cultivo__c)) continue;
            Id documentId = tycPorParametro.get(param.Id);
            if (documentId != null) {
                tycByCultivo.put(param.Cultivo__c, new TycDocumento(param.Cultivo__r.Name, param.Name, documentId));
            }
        }
        return tycByCultivo.values();
    }

    public class TycDocumento {
        @AuraEnabled public String cultivo;
        @AuraEnabled public String parametro;
        @AuraEnabled public Id contentDocumentId;

        public TycDocumento(String cultivo, String parametro, Id contentDocumentId) {
            this.cultivo = cultivo;
            this.parametro = parametro;
            this.contentDocumentId = contentDocumentId;
        }
    }

    @AuraEnabled(cacheable=true)
    public static AccountContext getContext() {
        Account acc = CrearCompraController.getAccount();
        return new AccountContext(acc.Id, acc.N_CUIT__c, acc.Name);
    }

    public class AccountContext {
        @AuraEnabled public Id accountId;
        @AuraEnabled public String cuit;
        @AuraEnabled public String name;

        public AccountContext(Id accountId, String cuit, String name) {
            this.accountId = accountId;
            this.cuit = cuit;
            this.name = name;
        }
    }

    public class CultivoParametro {
        @AuraEnabled public Cultivo__c cultivo;
        @AuraEnabled public List<Parametro> parametros;

        public CultivoParametro(Cultivo__c cultivo, List<Parametro> params){
            this.cultivo = cultivo;
            parametros = params;
        }
    }

    public class Parametro {
        @AuraEnabled public Parametro_PPH__c parametro;
        @AuraEnabled public Plan_de_Siembra__c planSiembra;
        @AuraEnabled public String contentDocumentId;
        @AuraEnabled public String establecimientoLabel;
        @AuraEnabled public String mobileExtraLabel;
        @AuraEnabled public String mobileExtraValue;

        public Parametro(
            Parametro_PPH__c param,
            Plan_de_Siembra__c plan,
            String contentDocumentId,
            Map<Id, List<String>> planEstablecimientoNames
        ){
            parametro = param;
            planSiembra = plan;
            this.contentDocumentId = contentDocumentId;
            establecimientoLabel = '—';
            mobileExtraLabel = '';
            mobileExtraValue = '';

            if (plan == null) {
                return;
            }

            List<String> names = planEstablecimientoNames.get(plan.Id);
            if (names != null && !names.isEmpty()) {
                establecimientoLabel = names.size() == 1
                    ? names[0]
                    : names[0] + ' +' + String.valueOf(names.size() - 1);
            }

            if (plan.Estado__c == 'En Preparación' || plan.Estado__c == 'Rectificado') {
                mobileExtraLabel = 'Paso';
                if (plan.Estado__c == 'Rectificado') {
                    mobileExtraValue = 'En rectificación';
                } else if (plan.Terminos_y_Condiciones__c == true) {
                    mobileExtraValue = '3 de 3';
                } else {
                    mobileExtraValue = '1 de 3';
                }
            } else if (plan.Estado__c == 'Adherido' || plan.Estado__c == 'Vencido') {
                mobileExtraLabel = 'Certificado';
                mobileExtraValue = plan.Name;
            }
        }
    }
}