@isTest
public class EnviarEmailVencimientoTest {
    @isTest
    static void sinSolicitudesNoRegistraEnvio() {
        EnviarEmailVencimiento.envioMails(new List<EnviarEmailVencimiento.Solicitud>());
        EnviarEmailVencimiento.Solicitud vacia = new EnviarEmailVencimiento.Solicitud();
        EnviarEmailVencimiento.envioMails(new List<EnviarEmailVencimiento.Solicitud>{ null, vacia });

        System.assertEquals(0, [SELECT COUNT() FROM Envio_Correo__c]);
    }

    @isTest
    static void registraElAvisoConElResultadoDeCadaPersona() {
        Test_TestUtils.disableFlows();
        Account productor = Test_TestUtils.crearProductor();
        insert new List<Contact>{
            new Contact(LastName = 'Uno', Email = 'uno@productor.test', AccountId = productor.Id, Activo__c = true),
            new Contact(LastName = 'Dos', Email = 'dos@productor.test', AccountId = productor.Id, Activo__c = true)
        };
        String prefijo = ERPvs__Comprobante_Venta__c.SObjectType.getDescribe().getKeyPrefix();
        Id comprobanteId = (Id)(prefijo + '000000000001');
        ERPvs__Comprobante_Venta__c comprobante = new ERPvs__Comprobante_Venta__c(
            Id = comprobanteId,
            ERPvs__Cliente__c = productor.Id
        );

        BatchApexCVsEnviarEmails.resultadosDePrueba = new List<Boolean>{ true, false };
        BatchApexCVsEnviarEmails.envioMails(
            new List<ERPvs__Comprobante_Venta__c>{ comprobante },
            false,
            FacturaVencimientoEnvioService.PLANTILLA,
            new Map<Id, Integer>{ comprobanteId => 10 }
        );

        List<Envio_Correo__c> envios = [
            SELECT Evento__c, Estado__c, Id_Registro__c,
                (SELECT Correo__c, Resultado__c FROM Destinatarios__r)
            FROM Envio_Correo__c
            WHERE Productor__c = :productor.Id
        ];
        System.assertEquals(1, envios.size());
        System.assertEquals('Recordatorio 10 días', envios[0].Evento__c);
        System.assertEquals('Enviado', envios[0].Estado__c);
        System.assertEquals(String.valueOf(comprobanteId), envios[0].Id_Registro__c);
        System.assertEquals(2, envios[0].Destinatarios__r.size());
        Set<String> resultados = new Set<String>();
        for (Destinatario_Envio_Correo__c destinatario : envios[0].Destinatarios__r) {
            resultados.add(destinatario.Resultado__c);
        }
        System.assert(resultados.contains('Enviado'));
        System.assert(resultados.contains('Error'));
    }

    @isTest
    static void elCuerpoSaleSinMarcasDeLaPlantilla() {
        Test_TestUtils.disableFlows();
        Account productor = Test_TestUtils.crearProductor();
        insert new Contact(LastName = 'Uno', Email = 'uno@productor.test', AccountId = productor.Id, Activo__c = true);
        String prefijo = ERPvs__Comprobante_Venta__c.SObjectType.getDescribe().getKeyPrefix();
        Id comprobanteId = (Id)(prefijo + '000000000009');
        ERPvs__Comprobante_Venta__c comprobante = new ERPvs__Comprobante_Venta__c(
            Id = comprobanteId,
            ERPvs__Cliente__c = productor.Id
        );

        BatchApexCVsEnviarEmails.limpiarCuerpoEnPrueba = true;
        BatchApexCVsEnviarEmails.htmlDePrueba = new Map<Id, List<String>>{
            comprobanteId => new List<String>{ 'Asunto limpio', '<![CDATA[<p>Hola</p>]]>' }
        };
        BatchApexCVsEnviarEmails.resultadosDePrueba = new List<Boolean>{ true };
        BatchApexCVsEnviarEmails.envioMails(
            new List<ERPvs__Comprobante_Venta__c>{ comprobante },
            false,
            FacturaVencimientoEnvioService.PLANTILLA,
            new Map<Id, Integer>{ comprobanteId => 20 }
        );

        Envio_Correo__c envio = [
            SELECT Cuerpo_HTML__c, (SELECT Token_Apertura__c FROM Destinatarios__r)
            FROM Envio_Correo__c
            WHERE Productor__c = :productor.Id
        ];
        System.assertEquals('<p>Hola</p>', envio.Cuerpo_HTML__c);
        System.assertEquals(64, envio.Destinatarios__r[0].Token_Apertura__c.length());
    }

    @isTest
    static void unVencimientoViejoCalculaLosDias() {
        String prefijo = ERPvs__Vencimientos__c.SObjectType.getDescribe().getKeyPrefix();
        EnviarEmailVencimiento.Solicitud solicitud = new EnviarEmailVencimiento.Solicitud();
        solicitud.scope = (Id)(prefijo + '000000000003');
        EnviarEmailVencimiento.envioMails(new List<EnviarEmailVencimiento.Solicitud>{ solicitud });
        System.assertEquals(5, EnviarEmailVencimiento.diasSegunFecha(null));
        System.assertEquals(5, EnviarEmailVencimiento.diasSegunFecha(Date.today().addDays(3)));
        System.assertEquals(10, EnviarEmailVencimiento.diasSegunFecha(Date.today().addDays(10)));
        System.assertEquals(20, EnviarEmailVencimiento.diasSegunFecha(Date.today().addDays(20)));
        System.assertEquals(0, [SELECT COUNT() FROM Envio_Correo__c]);
    }

    @isTest
    static void unVencimientoInexistenteNoRegistraEnvio() {
        String prefijo = ERPvs__Vencimientos__c.SObjectType.getDescribe().getKeyPrefix();
        EnviarEmailVencimiento.Solicitud solicitud = new EnviarEmailVencimiento.Solicitud();
        solicitud.vencimientoId = (Id)(prefijo + '000000000001');
        solicitud.dias = 5;
        EnviarEmailVencimiento.envioMails(new List<EnviarEmailVencimiento.Solicitud>{ solicitud });
        System.assertEquals(0, [SELECT COUNT() FROM Envio_Correo__c]);
    }

    @isTest
    static void unComprobanteInexistenteNoRegistraEnvio() {
        String prefijo = ERPvs__Comprobante_Venta__c.SObjectType.getDescribe().getKeyPrefix();
        Id comprobanteId = (Id)(prefijo + '000000000002');
        EnviarEmailVencimiento.enviar(new Map<Id, Integer>{ comprobanteId => 20 });
        System.assertEquals(0, [SELECT COUNT() FROM Envio_Correo__c]);
    }

    @isTest
    static void otraPlantillaNoRegistraEnvio() {
        BatchApexCVsEnviarEmails.envioMails(
            new List<ERPvs__Comprobante_Venta__c>(),
            true,
            'FE Productores SE'
        );

        System.assertEquals(0, [SELECT COUNT() FROM Envio_Correo__c]);
    }
}
