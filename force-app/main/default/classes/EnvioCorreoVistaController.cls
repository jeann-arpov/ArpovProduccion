public with sharing class EnvioCorreoVistaController {
    @AuraEnabled(cacheable=true)
    public static String cuerpo(Id envioId) {
        if (envioId == null) {
            return null;
        }
        List<Envio_Correo__c> envios = [
            SELECT Cuerpo_HTML__c
            FROM Envio_Correo__c
            WHERE Id = :envioId
            LIMIT 1
        ];
        return envios.isEmpty() ? null : envios[0].Cuerpo_HTML__c;
    }
}
