public without sharing class FacturaVencimientoEnvioService {
    public static final String PROCESO = 'Factura próxima a vencer';
    public static final String PLANTILLA = 'FE Productores SE a vencer';
    public static final String OBJETO = 'ERPvs__Comprobante_Venta__c';
    public static final String REMITENTE = 'facturacion@sembraevolucion.com.ar';
    public static final String ASUNTO = 'Tus Facturas próximas a vencer';

    public class Aviso {
        public Id comprobanteId;
        public String comprobanteNombre;
        public Id productorId;
        public Integer dias;
        public String asunto;
        public String cuerpoHtml;
        public String plantilla;
        public Id plantillaId;
        public String remitente;
        public Id contactoParaCuerpo;
        public List<Destino> destinos;
    }

    public class Destino {
        public String correo;
        public Boolean enviado;
        public String mensajeError;
        public String token;
    }

    public static void registrar(List<Aviso> avisos) {
        if (avisos == null || avisos.isEmpty()) {
            return;
        }

        Set<Id> productorIds = new Set<Id>();
        for (Aviso aviso : avisos) {
            if (aviso != null && aviso.productorId != null) {
                productorIds.add(aviso.productorId);
            }
        }
        Map<Id, Account> productorPorId = productorIds.isEmpty()
            ? new Map<Id, Account>()
            : new Map<Id, Account>([SELECT N_CUIT__c FROM Account WHERE Id IN :productorIds]);

        List<Envio_Correo__c> envios = new List<Envio_Correo__c>();
        List<List<Destinatario_Envio_Correo__c>> destinatariosPorEnvio = new List<List<Destinatario_Envio_Correo__c>>();

        for (Aviso aviso : avisos) {
            if (aviso == null || aviso.destinos == null || aviso.destinos.isEmpty()) {
                continue;
            }
            completarMensaje(aviso);
            Account productor = productorPorId.get(aviso.productorId);
            Envio_Correo__c envio = armarEnvio(aviso, productor);
            List<Destinatario_Envio_Correo__c> destinatarios = armarDestinatarios(aviso, envio);
            if (destinatarios.isEmpty()) {
                continue;
            }
            envios.add(envio);
            destinatariosPorEnvio.add(destinatarios);
        }

        if (envios.isEmpty()) {
            return;
        }

        Database.SaveResult[] resultados = Database.insert(envios, false);
        List<Destinatario_Envio_Correo__c> destinatarios = new List<Destinatario_Envio_Correo__c>();
        for (Integer i = 0; i < resultados.size(); i++) {
            if (!resultados[i].isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Envio_Correo vencimiento: ' + resultados[i].getErrors()[0].getMessage());
                continue;
            }
            for (Destinatario_Envio_Correo__c destinatario : destinatariosPorEnvio[i]) {
                destinatario.Envio_Correo__c = envios[i].Id;
                destinatarios.add(destinatario);
            }
        }
        if (destinatarios.isEmpty()) {
            return;
        }
        Database.SaveResult[] resultadosDestinatarios = Database.insert(destinatarios, false);
        for (Database.SaveResult resultado : resultadosDestinatarios) {
            if (!resultado.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Destinatario vencimiento: ' + resultado.getErrors()[0].getMessage());
            }
        }
    }

    public static String cuerpoSinMarcas(String html) {
        if (String.isBlank(html)) {
            return html;
        }
        return html.replace('<![CDATA[', '').replace(']]>', '');
    }

    public static String textoDelCuerpo(String html) {
        if (String.isBlank(html)) {
            return html;
        }
        String texto = html.replaceAll('(?i)<!--[\\s\\S]*?-->', ' ');
        texto = texto.replaceAll('(?i)<head[\\s\\S]*?</head>', ' ');
        texto = texto.replaceAll('(?i)<style[\\s\\S]*?</style>', ' ');
        texto = texto.replaceAll('(?i)<script[\\s\\S]*?</script>', ' ');
        texto = texto.replaceAll('(?i)<br\\s*/?>', '\n');
        texto = texto.replaceAll('(?i)</(p|div|tr|h[1-6]|li|table)>', '\n');
        texto = texto.replaceAll('<[^>]+>', ' ');
        texto = texto.replace('&nbsp;', ' ').replace('&amp;', '&').replace('&quot;', '"').replace('&#39;', '\'');
        texto = texto.replaceAll('[ \\t\\u00A0]+', ' ');
        texto = texto.replaceAll(' *\\n *', '\n');
        texto = texto.replaceAll('\\n{3,}', '\n\n');
        return acotar(texto.trim(), 32000);
    }

    public static String evento(Integer dias) {
        if (dias == null) {
            return null;
        }
        return 'Recordatorio ' + String.valueOf(dias) + ' días';
    }

    private static void completarMensaje(Aviso aviso) {
        if (aviso.cuerpoHtml != null || aviso.plantillaId == null || aviso.contactoParaCuerpo == null || aviso.comprobanteId == null) {
            return;
        }
        try {
            Messaging.SingleEmailMessage mensaje = Messaging.renderStoredEmailTemplate(
                aviso.plantillaId,
                aviso.contactoParaCuerpo,
                aviso.comprobanteId
            );
            if (mensaje == null) {
                return;
            }
            if (String.isNotBlank(mensaje.getSubject())) {
                aviso.asunto = mensaje.getSubject();
            }
            String cuerpo = String.isNotBlank(mensaje.getHtmlBody())
                ? mensaje.getHtmlBody()
                : mensaje.getPlainTextBody();
            aviso.cuerpoHtml = acotar(cuerpoSinMarcas(cuerpo), 131072);
        } catch (Exception error) {
            System.debug(LoggingLevel.INFO, 'render plantilla vencimiento: ' + error.getMessage());
        }
    }

    private static Envio_Correo__c armarEnvio(Aviso aviso, Account productor) {
        Boolean algunoEnviado = false;
        List<String> correos = new List<String>();
        List<String> errores = new List<String>();
        for (Destino destino : aviso.destinos) {
            if (destino == null || String.isBlank(destino.correo)) {
                continue;
            }
            correos.add(destino.correo);
            if (destino.enviado == true) {
                algunoEnviado = true;
            } else {
                String detalle = String.isBlank(destino.mensajeError) ? 'El envío fue rechazado.' : destino.mensajeError;
                errores.add(destino.correo + ': ' + detalle);
            }
        }
        return new Envio_Correo__c(
            Proceso__c = PROCESO,
            Objeto__c = OBJETO,
            Id_Registro__c = aviso.comprobanteId == null ? null : String.valueOf(aviso.comprobanteId),
            Nombre_Registro__c = acotar(aviso.comprobanteNombre, 255),
            Evento__c = acotar(evento(aviso.dias), 80),
            Productor__c = aviso.productorId,
            CUIT__c = cuit(productor == null ? null : productor.N_CUIT__c),
            Para__c = String.join(correos, ', '),
            De__c = String.isBlank(aviso.remitente) ? REMITENTE : aviso.remitente,
            Asunto__c = acotar(String.isBlank(aviso.asunto) ? ASUNTO : aviso.asunto, 255),
            Plantilla__c = acotar(String.isBlank(aviso.plantilla) ? PLANTILLA : aviso.plantilla, 80),
            Id_Plantilla__c = aviso.plantillaId == null ? null : String.valueOf(aviso.plantillaId),
            Cuerpo_HTML__c = acotar(aviso.cuerpoHtml, 131072),
            Estado__c = algunoEnviado ? 'Enviado' : 'Error',
            Mensaje_Error__c = errores.isEmpty() ? null : String.join(errores, '\n'),
            Fecha_Envio__c = System.now()
        );
    }

    private static List<Destinatario_Envio_Correo__c> armarDestinatarios(Aviso aviso, Envio_Correo__c envio) {
        List<Destinatario_Envio_Correo__c> destinatarios = new List<Destinatario_Envio_Correo__c>();
        for (Destino destino : aviso.destinos) {
            if (destino == null || String.isBlank(destino.correo)) {
                continue;
            }
            Boolean enviado = destino.enviado == true;
            destinatarios.add(new Destinatario_Envio_Correo__c(
                Correo__c = acotar(destino.correo, 255),
                Resultado__c = enviado ? 'Enviado' : 'Error',
                Mensaje_Error__c = enviado ? null : destino.mensajeError,
                Token_Apertura__c = destino.token
            ));
        }
        if (!destinatarios.isEmpty() && String.isBlank(envio.Para__c)) {
            List<String> correos = new List<String>();
            for (Destinatario_Envio_Correo__c destinatario : destinatarios) {
                correos.add(destinatario.Correo__c);
            }
            envio.Para__c = String.join(correos, ', ');
        }
        return destinatarios;
    }

    private static String cuit(String valor) {
        if (String.isBlank(valor)) {
            return null;
        }
        String digitos = valor.replaceAll('[^0-9]', '');
        return acotar(digitos, 11);
    }

    private static String acotar(String valor, Integer largo) {
        if (String.isBlank(valor) || valor.length() <= largo) {
            return valor;
        }
        return valor.left(largo);
    }
}
