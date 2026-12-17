public with sharing class BatchApexMonitorAuraService {
    
    @AuraEnabled
    public static List<BatchJob> getBatchJobs(Id batchId){

        List<BatchJob> batchJobs = new List<BatchJob>();

        Set<Id> batchIds = new Set<Id>{batchId};
        
        //Query the Batch apex jobs
        for(AggregateResult a : [SELECT SUM(TotalJobItems) TotalJobItems, SUM(JobItemsProcessed) JobItemsProcessed, Status, MIN(CreatedDate) CreatedDate, MAX(CompletedDate) CompletedDate, ApexClass.Name Name, MAX(ExtendedStatus) ExtendedStatus FROM AsyncApexJob WHERE ID IN :batchIds GROUP BY ApexClass.Name, Status, ID ORDER BY Status, ID DESC]){
            
            Double itemsProcessed = (Double)a.get('JobItemsProcessed');
            Double totalItems = (Double)a.get('TotalJobItems');
            String status = (String)a.get('Status');
 
            BatchJob j = new BatchJob();
            j.name = (String)a.get('Name');
            j.createdDate = a.get('CreatedDate')!=null?((Datetime)a.get('CreatedDate')).format():'';
            j.completedDate = a.get('CompletedDate')!=null?((Datetime)a.get('CompletedDate')).format():'';
            j.status = status;
            j.extendedStatus = (String)a.get('ExtendedStatus');

            if (status == 'Completed') {
                j.percentComplete = 100;
            } else if (totalItems == null || totalItems == 0) {
                j.percentComplete = 0;
            } else {
                j.percentComplete = ((itemsProcessed / totalItems) * 100.0).intValue();
            }
 
            batchJobs.add(j);
            
        }

        return batchJobs;
    
    }

    @AuraEnabled
    public static String getResumenConversionVentas(Id loteId, String recordIdsCsv) {
        if (loteId == null) {
            return null;
        }

        if (loteId.getSObjectType() == Lote__c.SObjectType) {
            List<Lote__c> lotes = [
                SELECT Descripcion__c
                FROM Lote__c
                WHERE Id = :loteId
            ];
            if (
                !lotes.isEmpty() &&
                lotes[0].Descripcion__c != null &&
                lotes[0].Descripcion__c.startsWith('Proceso finalizado')
            ) {
                return lotes[0].Descripcion__c;
            }
        }

        Set<Id> recordIds = ConvertirVentasInformadasResumenUtil.parseRecordIds(recordIdsCsv);
        if (!recordIds.isEmpty()) {
            return ConvertirVentasInformadasResumenUtil.formatearResultadoDesdeRegistros(
                loteId,
                recordIds
            );
        }

        Integer convertidas = [
            SELECT COUNT()
            FROM Venta__c
            WHERE Lote__c = :loteId
        ];

        return ConvertirVentasInformadasResumenUtil.formatearMensajeResultado(convertidas, 0, 0);
    }
 
    //This is the wrapper class the includes the job itself and a value for the percent complete
    public class BatchJob{
        @AuraEnabled
        public String name {get; set;}
        @AuraEnabled
        public String createdDate {get; set;}
        @AuraEnabled
        public String completedDate {get; set;}
        @AuraEnabled
        public String status {get; set;}
        @AuraEnabled
        public String extendedStatus {get; set;}
        @AuraEnabled
        public Integer percentComplete {get; set;}
    }

}