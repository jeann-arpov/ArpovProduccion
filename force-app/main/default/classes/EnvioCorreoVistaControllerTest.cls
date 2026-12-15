@isTest
private class EnvioCorreoVistaControllerTest {
    @isTest
    static void devuelveElHtmlDelEnvio() {
        Envio_Correo__c envio = new Envio_Correo__c(
            Proceso__c = 'Factura próxima a vencer',
            Objeto__c = 'ERPvs__Comprobante_Venta__c',
            Asunto__c = 'Tus Facturas próximas a vencer',
            Estado__c = 'Enviado',
            Fecha_Envio__c = System.now(),
            Cuerpo_HTML__c = '<p>Hola</p><style>p{color:red}</style>'
        );
        insert envio;

        System.assertEquals(null, EnvioCorreoVistaController.cuerpo(null));
        System.assertEquals(envio.Cuerpo_HTML__c, EnvioCorreoVistaController.cuerpo(envio.Id));
    }
}
