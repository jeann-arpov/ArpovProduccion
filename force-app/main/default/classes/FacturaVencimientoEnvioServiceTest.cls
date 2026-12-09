@isTest
private class FacturaVencimientoEnvioServiceTest {
    @isTest
    static void unAvisoConUnDestinatarioPorPersona() {
        Account productor = Test_TestUtils.crearProductor();
        productor = [SELECT N_CUIT__c FROM Account WHERE Id = :productor.Id];

        FacturaVencimientoEnvioService.Aviso aviso = aviso(productor, 20);
        aviso.destinos.add(destino('uno@productor.test', true, null));
        aviso.destinos.add(destino('dos@productor.test', false, 'casilla rechazada'));

        Test.startTest();
        FacturaVencimientoEnvioService.registrar(new List<FacturaVencimientoEnvioService.Aviso>{ aviso });
        Test.stopTest();

        Envio_Correo__c envio = [
            SELECT Proceso__c, Objeto__c, Id_Registro__c, Nombre_Registro__c, Evento__c,
                Productor__c, CUIT__c, Para__c, De__c, Asunto__c, Plantilla__c, Id_Plantilla__c,
                Cuerpo_HTML__c, Estado__c, Mensaje_Error__c, Cultivo__c, Campania__c
            FROM Envio_Correo__c
            WHERE Productor__c = :productor.Id
        ];
        System.assertEquals(FacturaVencimientoEnvioService.PROCESO, envio.Proceso__c);
        System.assertEquals(FacturaVencimientoEnvioService.OBJETO, envio.Objeto__c);
        System.assertEquals(String.valueOf(productor.Id), envio.Id_Registro__c);
        System.assertEquals('FC A-0001', envio.Nombre_Registro__c);
        System.assertEquals('Recordatorio 20 días', envio.Evento__c);
        System.assertEquals(productor.Id, envio.Productor__c);
        System.assertEquals(soloDigitos(productor.N_CUIT__c), envio.CUIT__c);
        System.assert(envio.Para__c.contains('uno@productor.test'));
        System.assert(envio.Para__c.contains('dos@productor.test'));
        System.assertEquals(FacturaVencimientoEnvioService.REMITENTE, envio.De__c);
        System.assertEquals('Asunto renderizado', envio.Asunto__c);
        System.assertEquals(FacturaVencimientoEnvioService.PLANTILLA, envio.Plantilla__c);
        System.assertEquals('<p>cuerpo</p>', envio.Cuerpo_HTML__c);
        System.assertEquals('Enviado', envio.Estado__c);
        System.assert(envio.Mensaje_Error__c.contains('dos@productor.test: casilla rechazada'));
        System.assertEquals(null, envio.Cultivo__c);
        System.assertEquals(null, envio.Campania__c);

        Map<String, Destinatario_Envio_Correo__c> destinatarioPorCorreo = new Map<String, Destinatario_Envio_Correo__c>();
        for (Destinatario_Envio_Correo__c destinatario : [
            SELECT Correo__c, Resultado__c, Mensaje_Error__c, Token_Apertura__c
            FROM Destinatario_Envio_Correo__c
            WHERE Envio_Correo__c = :envio.Id
        ]) {
            destinatarioPorCorreo.put(destinatario.Correo__c, destinatario);
        }
        System.assertEquals(2, destinatarioPorCorreo.size());
        System.assertEquals('Enviado', destinatarioPorCorreo.get('uno@productor.test').Resultado__c);
        System.assertEquals(null, destinatarioPorCorreo.get('uno@productor.test').Mensaje_Error__c);
        System.assertEquals(null, destinatarioPorCorreo.get('uno@productor.test').Token_Apertura__c);
        System.assertEquals('Error', destinatarioPorCorreo.get('dos@productor.test').Resultado__c);
        System.assertEquals('casilla rechazada', destinatarioPorCorreo.get('dos@productor.test').Mensaje_Error__c);
    }

    @isTest
    static void cadaAvisoGeneraSuEnvio() {
        Account productor = Test_TestUtils.crearProductor();
        FacturaVencimientoEnvioService.Aviso veinte = aviso(productor, 20);
        veinte.destinos.add(destino('veinte@productor.test', true, null));
        FacturaVencimientoEnvioService.Aviso diez = aviso(productor, 10);
        diez.comprobanteNombre = 'FC A-0002';
        diez.destinos.add(destino('diez@productor.test', true, null));

        FacturaVencimientoEnvioService.registrar(new List<FacturaVencimientoEnvioService.Aviso>{ veinte, diez });

        List<Envio_Correo__c> envios = [
            SELECT Evento__c, Nombre_Registro__c
            FROM Envio_Correo__c
            WHERE Productor__c = :productor.Id
            ORDER BY Evento__c
        ];
        System.assertEquals(2, envios.size());
        System.assertEquals(2, [SELECT COUNT() FROM Destinatario_Envio_Correo__c WHERE Envio_Correo__r.Productor__c = :productor.Id]);
    }

    @isTest
    static void siTodosFallanElEnvioQuedaEnError() {
        Account productor = Test_TestUtils.crearProductor();
        FacturaVencimientoEnvioService.Aviso aviso = aviso(productor, 5);
        aviso.destinos.add(destino('falla@productor.test', false, 'bounce'));

        FacturaVencimientoEnvioService.registrar(new List<FacturaVencimientoEnvioService.Aviso>{ aviso });

        Envio_Correo__c envio = [
            SELECT Estado__c, Mensaje_Error__c, Evento__c
            FROM Envio_Correo__c
            WHERE Productor__c = :productor.Id
        ];
        System.assertEquals('Error', envio.Estado__c);
        System.assertEquals('Recordatorio 5 días', envio.Evento__c);
        System.assert(envio.Mensaje_Error__c.contains('bounce'));
        Destinatario_Envio_Correo__c destinatario = [
            SELECT Resultado__c FROM Destinatario_Envio_Correo__c WHERE Envio_Correo__c = :envio.Id
        ];
        System.assertEquals('Error', destinatario.Resultado__c);
    }

    @isTest
    static void quitaLasMarcasDeLaPlantilla() {
        System.assertEquals(null, FacturaVencimientoEnvioService.cuerpoSinMarcas(null));
        System.assertEquals('<p>Hola</p>', FacturaVencimientoEnvioService.cuerpoSinMarcas('<![CDATA[<p>Hola</p>]]>'));
        System.assertEquals('Hola\nFactura', FacturaVencimientoEnvioService.textoDelCuerpo('<head><style>p{}</style></head><p>Hola</p><div>Factura</div>'));
    }

    @isTest
    static void sinDestinatarioNoCreaEnvio() {
        Account productor = Test_TestUtils.crearProductor();
        FacturaVencimientoEnvioService.Aviso aviso = aviso(productor, 20);
        aviso.destinos.add(destino('   ', true, null));

        FacturaVencimientoEnvioService.registrar(new List<FacturaVencimientoEnvioService.Aviso>{ aviso, null });
        FacturaVencimientoEnvioService.registrar(null);

        System.assertEquals(0, [SELECT COUNT() FROM Envio_Correo__c WHERE Productor__c = :productor.Id]);
    }

    private static FacturaVencimientoEnvioService.Aviso aviso(Account productor, Integer dias) {
        FacturaVencimientoEnvioService.Aviso aviso = new FacturaVencimientoEnvioService.Aviso();
        aviso.comprobanteId = productor.Id;
        aviso.comprobanteNombre = 'FC A-0001';
        aviso.productorId = productor.Id;
        aviso.dias = dias;
        aviso.asunto = 'Asunto renderizado';
        aviso.cuerpoHtml = '<p>cuerpo</p>';
        aviso.plantilla = FacturaVencimientoEnvioService.PLANTILLA;
        aviso.remitente = FacturaVencimientoEnvioService.REMITENTE;
        aviso.destinos = new List<FacturaVencimientoEnvioService.Destino>();
        return aviso;
    }

    private static FacturaVencimientoEnvioService.Destino destino(String correo, Boolean enviado, String error) {
        FacturaVencimientoEnvioService.Destino destino = new FacturaVencimientoEnvioService.Destino();
        destino.correo = correo;
        destino.enviado = enviado;
        destino.mensajeError = error;
        return destino;
    }

    private static String soloDigitos(String valor) {
        if (String.isBlank(valor)) {
            return null;
        }
        String digitos = valor.replaceAll('[^0-9]', '');
        return digitos.length() <= 11 ? digitos : digitos.left(11);
    }
}
