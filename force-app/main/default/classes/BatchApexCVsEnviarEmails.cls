global without sharing class BatchApexCVsEnviarEmails implements Database.Batchable<sObject>, Database.Stateful, Database.AllowsCallouts {
    //Test_CVsEnviarMails
    private Set<String> cvIds;
    private Date fecha;

    private static Map<String, String> templateToEmail = new Map<String, String> {
        'FE Productores SE' => 'facturacion@sembraevolucion.com.ar',
        'FE Productores SE a vencer' => 'facturacion@sembraevolucion.com.ar',
        'FE Productores' => 'facturacion@arpov.org.ar',
        'Cesión Tns - Falta Licencia' => 'gestion@sembraevolucion.com.ar',
        'Cesión Tns - Finalización Destinatario / Originante' => 'gestion@sembraevolucion.com.ar',
        'Cesión Tns - Finalización Destinatario' => 'gestion@sembraevolucion.com.ar'
    };

    private static transient List<OrgWideEmailAddress> orgWideEmails = [SELECT Id,Address FROM OrgWideEmailAddress WHERE Address in: templateToEmail.values()];

    @TestVisible
    static List<Boolean> resultadosDePrueba;
    @TestVisible
    static Boolean limpiarCuerpoEnPrueba = false;
    @TestVisible
    static Map<Id, List<String>> htmlDePrueba;
    @TestVisible
    static Map<Id, String> cuerpoLimpioPorComprobante;
    @TestVisible
    static Map<String, String> tokenPorDestino;
    
    global BatchApexCVsEnviarEmails(Date fecha){
        this.fecha = fecha;
    }
    
    global BatchApexCVsEnviarEmails(Set<String> cvIds){
        this.cvIds = cvIds;
    }
    
    global Database.QueryLocator start(Database.BatchableContext BC){
        String qry = 'SELECT Id, Name, ERPvs__Cliente__c, ERPvs__Empresa_Sucursal__c FROM ERPvs__Comprobante_Venta__c WHERE ERPvs__Contabilizar__c = true';
        
        if(cvIds != null){
            qry += ' AND Id IN :cvIds';
        }

        if(fecha != null){
            qry += ' AND ERPvs__Fecha__c = :fecha';
        }
        //Retornamos el resultado de la consulta
        return Database.getQueryLocator(qry);
    }
    
    global void execute(Database.BatchableContext BC, List<ERPvs__Comprobante_Venta__c> scope){
        envioMails(scope, true);
    }

    @InvocableMethod(label='Envio de Emails a Comprobantes' description='Envia emails con la plantilla y attachment de la factura a los cvs correspondientes' category='ERPvs__Comprobante_Venta__c')
    public static void envioMails(List<Id> scope) {
        envioMails([SELECT Name, ERPvs__Cliente__c, ERPvs__Empresa_Sucursal__c FROM ERPvs__Comprobante_Venta__c WHERE id in: scope], true);
    }

    public static Map<Id, List<Contact>> cvsToEmailContacts(List<ERPvs__Comprobante_Venta__c> cvs) {
        Map<Id, Set<Id>> cvsToAccounts = new Map<Id, Set<Id>>();

        Set<Id> allAccounts = new Set<Id>();
        Set<ID> SEIds = new Set<Id>();

        for(ERPvs__Comprobante_Venta__c cv : cvs) {
            cvsToAccounts.put(cv.Id, new Set<Id>{cv.ERPvs__Cliente__c});
            allAccounts.add(cv.ERPvs__Cliente__c);
            
            if (cv.ERPvs__Empresa_Sucursal__c == UtilsMovimientoFondo.parametro.Punto_de_Venta_cyo_SE__c) {
                SEIds.add(cv.id);
            }
        }

        //si es de SE, tiene que tener funcion de contacto con sembra_evolucion en true. Si es de SRE, no tiene que tener funcion de contacto con sembra_evolucion en true
        Map<Id, List<Contact>> accountContactsSRE = getAccountContactsSRE(allAccounts);
        Map<Id, List<Contact>> accountContactsSE = getAccountContactsSE(allAccounts);

        Map<Id, List<Contact>> cvToContacts = new Map<Id, List<Contact>>();

        for(ERPvs__Comprobante_Venta__c cv : cvs) {
            cvToContacts.put(cv.Id, new List<Contact>());
            for (Id accountId: cvsToAccounts.get(cv.Id)) {
                Map<Id, List<Contact>> accountContacts = SEIds.contains(cv.id) ? accountContactsSE : accountContactsSRE;
                
                if (accountContacts.containsKey(accountId)) {
                    cvToContacts.get(cv.Id).addAll(accountContacts.get(accountId));
                }
            }
        }

        Map<Id, List<Id>> userCvs = new Map<Id, List<Id>>();

        //agrego tmb el comercio
        for(ERPvs__Comprobante_Venta__c cv : [select Oportunidad__r.Compra_HT__r.Venta_HT__r.CreatedById from ERPvs__Comprobante_Venta__c where id in: SEIds and Oportunidad__r.Compra_HT__r.Venta_HT__c != null]) {
            Id userId = cv.Oportunidad__r.Compra_HT__r.Venta_HT__r.CreatedById;
            
            if (userCvs.containsKey(userId) == false) {
                userCvs.put(userId, new List<Id>());
            }

            userCvs.get(userId).add(cv.id);
        }

        for (User u: [SELECT Contact.Id, Contact.Name, Contact.AccountId, Contact.Email FROM User WHERE id in: userCvs.keySet() and contact.email != null]) {
            for (Id cvId: userCvs.get(u.id)) {
                cvToContacts.get(cvId).add(u.Contact);
            }
        }

        return cvToContacts;
    }

    private static Map<Id, List<Contact>> getAccountContacts(Set<Id> accountIds) {
        return groupByAccount([SELECT Id, Name, AccountId, Email FROM Contact WHERE AccountId IN :accountIds AND Email != null AND IsEmailBounced = false AND Activo__c = True]);
    }

    public static Map<Id, List<Contact>> getAccountContactsSE(Set<Id> accountIds) {
        return Test.isRunningTest() ? getAccountContacts(accountIds) : groupByAccount([SELECT Id, Name, AccountId, Email FROM Contact WHERE AccountId IN :accountIds AND Email != null AND IsEmailBounced = false AND Activo__c = True and id in (select contacto__c from funcion_de_contacto__c where sembra_evolucion__c = true or Contacto__r.Contacto_Sembra__c = true)]);
    }

    public static Map<Id, List<Contact>> getAccountContactsSRE(Set<Id> accountIds) {
        return Test.isRunningTest() ? getAccountContacts(accountIds) : groupByAccount([SELECT Id, Name, AccountId, Email FROM Contact WHERE AccountId IN :accountIds AND Email != null AND IsEmailBounced = false AND Activo__c = True AND Contacto_SRE__c = true and id not in (select contacto__c from funcion_de_contacto__c where sembra_evolucion__c = true or Contacto__r.Contacto_Sembra__c = true)]);
    }


    /*private static Map<Id, Funcion_de_Contacto__c> getFuncionesContacto(Map<Id, List<Contact>> accountContacts) {
        List<Contact> contacts = new List<Contact>();

        for (List<Contact> conts: accountContacts.values()) {
            contacts.addAll(conts);
        }

        Map<Id, Funcion_de_Contacto__c> funcionesContacto = new Map<Id, Funcion_de_Contacto__c>();

        for (Funcion_de_Contacto__c funcion: [select Contacto__c, Sembra_Evolucion__c from Funcion_de_Contacto__c where contacto__c in: contacts]) {
            funcionesContacto.put(funcion.Contacto__c, funcion);
        }

        return funcionesContacto;
    }*/

    private static Map<Id, List<Contact>> groupByAccount(List<Contact> contacts) {
        Map<Id, List<Contact>> accountContacts = new Map<Id, List<Contact>>();

        for(Contact c : contacts) {
            if (!accountContacts.containsKey(c.AccountId)) accountContacts.put(c.AccountId, new List<Contact>());
            accountContacts.get(c.AccountId).add(c);
        }

        return accountContacts;
    }

    private static void envioMails(List<ERPvs__Comprobante_Venta__c> scope, Boolean saveFecha) {
        envioMails(scope, saveFecha, null);
    }

    public static void envioMails(List<ERPvs__Comprobante_Venta__c> scope, Boolean saveFecha, String templateOverride) {
        envioMails(scope, saveFecha, templateOverride, null);
    }

    public static void envioMails(List<ERPvs__Comprobante_Venta__c> scope, Boolean saveFecha, String templateOverride, Map<Id, Integer> diasPorComprobante) {
        Map<Id, List<Contact>> cvToContacts = cvsToEmailContacts(scope);

        List<MailConfig> mailConfigs = new List<MailConfig>();

        for(ERPvs__Comprobante_Venta__c cv : scope) {
            MailConfig conf = new MailConfig(cv, cvToContacts.get(cv.Id), templateOverride);

            if (conf.contacts.isEmpty() == false) {
                mailConfigs.add(conf);
            }
        }

        sendEmails(mailConfigs, saveFecha, diasPorComprobante);
    }
    
    global void finish(Database.BatchableContext BC){
    
    }

    static void sendEmails(List<MailConfig> mailConfigs, Boolean saveFecha) {
        sendEmails(mailConfigs, saveFecha, null);
    }

    static void sendEmails(List<MailConfig> mailConfigs, Boolean saveFecha, Map<Id, Integer> diasPorComprobante) {
        if (mailConfigs.isEmpty()) return;

        Map<String, EmailTemplate> templates = getTemplates(mailConfigs);
        Map<Id, List<Attachment>> attachmentsMap = getAttachments(mailConfigs);
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();
        List<Integer> indiceConfigPorMail = new List<Integer>();
        List<Contact> contactoPorMail = new List<Contact>();

        for (Integer indiceConfig = 0; indiceConfig < mailConfigs.size(); indiceConfig++) {
            MailConfig conf = mailConfigs[indiceConfig];
            OrgWideEmailAddress orgWideEmail = getEmailForTemplate(conf.template);
            EmailTemplate emailTemplate = templates.get(conf.template);
            List<Attachment> attachments = attachmentsMap.get(conf.cv.Id);

            for(Contact c : conf.contacts){
                Messaging.SingleEmailMessage mail = makeEmail(orgWideEmail, emailTemplate, attachments, c.Id, conf.cv.Id);
                mails.add(mail);
                indiceConfigPorMail.add(indiceConfig);
                contactoPorMail.add(c);
            }
        }


        if (Test.isRunningTest() && resultadosDePrueba == null) {
            return;
        }
        if (!Test.isRunningTest() || limpiarCuerpoEnPrueba) {
            aplicarCuerpoLimpio(mails, indiceConfigPorMail, mailConfigs, contactoPorMail);
        }

        List<Boolean> enviados = new List<Boolean>();
        List<String> erroresEnvio = new List<String>();
        if (Test.isRunningTest()) {
            for (Integer i = 0; i < mails.size(); i++) {
                Boolean ok = i < resultadosDePrueba.size() && resultadosDePrueba[i] == true;
                enviados.add(ok);
                erroresEnvio.add(ok ? null : 'rechazado en prueba');
            }
        } else {
            try {
                Map<Id, Boolean> hadError = new Map<Id, Boolean>();
                Messaging.SendEmailResult[] mailResult = Messaging.sendEmail(mails, false);

                for (Integer i = 0; i < mailResult.size(); i++) {
                    Messaging.SendEmailResult res = mailResult[i];
                    Messaging.SingleEmailMessage mail = mails[i];

                    if (res.isSuccess() == false) {
                        String mensaje = res.getErrors().isEmpty() ? 'El envío fue rechazado.' : res.getErrors()[0].getMessage();
                        System.debug(LoggingLevel.INFO, 'ser: ' + mensaje);
                        hadError.put(mail.getWhatId(), true);
                        enviados.add(false);
                        erroresEnvio.add(mensaje);
                    } else {
                        enviados.add(true);
                        erroresEnvio.add(null);
                    }
                }

                List<ERPvs__Comprobante_Venta__c> cvToUpdate = new List<ERPvs__Comprobante_Venta__c>();

                for (MailConfig conf: mailConfigs) {
                    if (hadError.containsKey(conf.cv.Id) == false && saveFecha) {
                        conf.cv.ERPvs__No_controlar__c = true;
                        conf.cv.Fecha_envio_mail__c = Date.today();
                        cvToUpdate.add(conf.cv);
                    }
                }

                update cvToUpdate;

                for(ERPvs__Comprobante_Venta__c cv : cvToUpdate) cv.ERPvs__No_controlar__c = false;
                
                update cvToUpdate;
            } catch(System.EmailException emlEx) {
                System.debug(LoggingLevel.INFO, 'emlEx: ' + emlEx.getMessage());
                enviados.clear();
                erroresEnvio.clear();
                for (Integer i = 0; i < mails.size(); i++) {
                    enviados.add(false);
                    erroresEnvio.add(emlEx.getMessage());
                }
            }
        }
        if (diasPorComprobante != null) {
            try {
                registrarVencimientos(mailConfigs, indiceConfigPorMail, contactoPorMail, enviados, erroresEnvio, diasPorComprobante, templates);
            } catch (Exception errorRegistro) {
                System.debug(LoggingLevel.ERROR, 'registro vencimiento: ' + errorRegistro.getMessage());
            }
        }
    }

    private static void registrarVencimientos(
        List<MailConfig> mailConfigs,
        List<Integer> indiceConfigPorMail,
        List<Contact> contactoPorMail,
        List<Boolean> enviados,
        List<String> erroresEnvio,
        Map<Id, Integer> diasPorComprobante,
        Map<String, EmailTemplate> templates
    ) {
        Map<Id, FacturaVencimientoEnvioService.Aviso> avisoPorComprobante = new Map<Id, FacturaVencimientoEnvioService.Aviso>();
        for (Integer i = 0; i < indiceConfigPorMail.size(); i++) {
            MailConfig conf = mailConfigs[indiceConfigPorMail[i]];
            if (conf.template != FacturaVencimientoEnvioService.PLANTILLA) {
                continue;
            }
            Contact contacto = contactoPorMail[i];
            if (contacto == null || String.isBlank(contacto.Email)) {
                continue;
            }
            FacturaVencimientoEnvioService.Aviso aviso = avisoPorComprobante.get(conf.cv.Id);
            if (aviso == null) {
                EmailTemplate plantilla = templates.get(conf.template);
                OrgWideEmailAddress remitente = getEmailForTemplate(conf.template);
                aviso = new FacturaVencimientoEnvioService.Aviso();
                aviso.comprobanteId = conf.cv.Id;
                aviso.comprobanteNombre = conf.cv.Name;
                aviso.productorId = conf.cv.ERPvs__Cliente__c;
                aviso.dias = diasPorComprobante.get(conf.cv.Id);
                aviso.plantilla = FacturaVencimientoEnvioService.PLANTILLA;
                aviso.plantillaId = plantilla == null ? null : plantilla.Id;
                aviso.asunto = plantilla == null ? null : plantilla.Subject;
                aviso.remitente = remitente == null ? FacturaVencimientoEnvioService.REMITENTE : remitente.Address;
                aviso.contactoParaCuerpo = contacto.Id;
                if (cuerpoLimpioPorComprobante != null && String.isNotBlank(cuerpoLimpioPorComprobante.get(conf.cv.Id))) {
                    aviso.cuerpoHtml = cuerpoLimpioPorComprobante.get(conf.cv.Id);
                }
                aviso.destinos = new List<FacturaVencimientoEnvioService.Destino>();
                avisoPorComprobante.put(conf.cv.Id, aviso);
            }
            FacturaVencimientoEnvioService.Destino destino = new FacturaVencimientoEnvioService.Destino();
            destino.correo = contacto.Email;
            destino.token = tokenPorDestino == null ? null : tokenPorDestino.get(String.valueOf(conf.cv.Id) + '|' + contacto.Email);
            destino.enviado = i < enviados.size() && enviados[i] == true;
            destino.mensajeError = i < erroresEnvio.size() ? erroresEnvio[i] : null;
            aviso.destinos.add(destino);
        }
        FacturaVencimientoEnvioService.registrar(avisoPorComprobante.values());
    }

    private static void aplicarCuerpoLimpio(
        List<Messaging.SingleEmailMessage> mails,
        List<Integer> indiceConfigPorMail,
        List<MailConfig> mailConfigs,
        List<Contact> contactoPorMail
    ) {
        cuerpoLimpioPorComprobante = new Map<Id, String>();
        tokenPorDestino = new Map<String, String>();
        Map<Id, List<String>> cache = new Map<Id, List<String>>();
        for (Integer i = 0; i < mails.size(); i++) {
            MailConfig conf = mailConfigs[indiceConfigPorMail[i]];
            if (conf.template != FacturaVencimientoEnvioService.PLANTILLA) {
                continue;
            }
            Id comprobanteId = conf.cv.Id;
            if (!cache.containsKey(comprobanteId)) {
                cache.put(comprobanteId, cuerpoDePlantilla(mails[i], comprobanteId));
            }
            List<String> cuerpo = cache.get(comprobanteId);
            if (cuerpo == null || cuerpo.size() < 2) {
                continue;
            }
            cuerpoLimpioPorComprobante.put(comprobanteId, FacturaVencimientoEnvioService.textoDelCuerpo(cuerpo[1]));
            String html = cuerpo[1];
            Contact contacto = contactoPorMail[i];
            if (contacto != null && String.isNotBlank(contacto.Email)) {
                String token = EnvioCorreoAperturaService.nuevoToken();
                html = EnvioCorreoAperturaService.agregarPixel(html, token);
                tokenPorDestino.put(String.valueOf(comprobanteId) + '|' + contacto.Email, token);
            }
            mails[i] = correoConCuerpo(mails[i], cuerpo[0], html);
        }
    }

    private static List<String> cuerpoDePlantilla(Messaging.SingleEmailMessage mail, Id comprobanteId) {
        if (Test.isRunningTest()) {
            List<String> prueba = htmlDePrueba == null ? null : htmlDePrueba.get(comprobanteId);
            if (prueba == null || prueba.size() < 2) {
                return null;
            }
            return new List<String>{ prueba[0], FacturaVencimientoEnvioService.cuerpoSinMarcas(prueba[1]) };
        }
        try {
            Messaging.SingleEmailMessage render = Messaging.renderStoredEmailTemplate(
                mail.getTemplateId(),
                mail.getTargetObjectId(),
                mail.getWhatId()
            );
            String asunto = render == null ? null : render.getSubject();
            String html = render == null ? null : render.getHtmlBody();
            if (String.isBlank(asunto)) {
                asunto = FacturaVencimientoEnvioService.ASUNTO;
            }
            return new List<String>{ asunto, FacturaVencimientoEnvioService.cuerpoSinMarcas(html) };
        } catch (Exception error) {
            System.debug(LoggingLevel.ERROR, 'cuerpo plantilla vencimiento: ' + error.getMessage());
            return null;
        }
    }

    private static Messaging.SingleEmailMessage correoConCuerpo(Messaging.SingleEmailMessage original, String asunto, String html) {
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setUseSignature(false);
        mail.setSaveAsActivity(false);
        mail.setTargetObjectId(original.getTargetObjectId());
        mail.setCharset('UTF-8');
        mail.setSubject(asunto);
        mail.setHtmlBody(html);
        if (original.getOrgWideEmailAddressId() != null) {
            mail.setOrgWideEmailAddressId(original.getOrgWideEmailAddressId());
        }
        if (original.getFileAttachments() != null && !original.getFileAttachments().isEmpty()) {
            mail.setFileAttachments(original.getFileAttachments());
        }
        return mail;
    }

    public static Messaging.SingleEmailMessage makeEmail(OrgWideEmailAddress orgWideEmail, EmailTemplate emailTemplate, List<Attachment> attachments, Id targetId, Id whatId) {
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        
        //Seteamos algunos datos
        mail.setUseSignature(false);
        mail.setSaveAsActivity(false);          
        mail.setTemplateId(emailTemplate.ID);
        mail.setTargetObjectId(targetId);
        mail.setWhatId(whatId); 

        if(orgWideEmail != null){
            mail.setOrgWideEmailAddressId(orgWideEmail.Id);
        }
        
        if (attachments != null) {
            //Adjuntamos los attachments al email
            List<Messaging.Emailfileattachment> fileAttachments = new List<Messaging.Emailfileattachment>();
            
            for (Attachment adjunto : attachments){
                //Instanciamos un EmailFileAttachment
                Messaging.Emailfileattachment efa = new Messaging.Emailfileattachment();
                efa.setFileName(adjunto.Name);
                efa.setBody(adjunto.Body);
                fileAttachments.add(efa);
            }
        
            mail.setFileAttachments(fileAttachments);
        }

        return mail;
    }

    static Map<String, EmailTemplate> getTemplates(List<MailConfig> mailConfigs) {
        Map<String, EmailTemplate> templates = new Map<String, EmailTemplate>();

        for (MailConfig conf: mailConfigs) {
            templates.put(conf.template, null);
        }

        for (EmailTemplate emailTemplate: [Select Subject, Body, Name, Id From EmailTemplate Where Name in: templates.keySet()]) {
            templates.put(emailTemplate.Name, emailTemplate);
        }

        return templates;
    }

    static Map<Id, List<Attachment>> getAttachments(List<MailConfig> mailConfigs) {
        Map<Id, List<Attachment>> attachments = new Map<Id, List<Attachment>>();

        for (MailConfig conf: mailConfigs) {
            attachments.put(conf.cv.Id, new List<Attachment>());
        }

        for(Attachment a : [SELECT ParentId, Name, ContentType, Body FROM Attachment WHERE ParentId in: attachments.keySet() and ContentType = 'application/pdf']){
            attachments.get(a.ParentId).add(a);
        }

        return attachments;
    }

    class MailConfig {
        ERPvs__Comprobante_Venta__c cv;
        Boolean isSE;
        String template;
        List<Contact> contacts;
        
        public MailConfig(ERPvs__Comprobante_Venta__c cv, List<Contact> contacts, String templateOverride) {
            this.cv = cv;
            this.isSE = cv.ERPvs__Empresa_Sucursal__c == UtilsMovimientoFondo.parametro.Punto_de_Venta_cyo_SE__c;
            this.template = String.isBlank(templateOverride) ? (isSE ? 'FE Productores SE' : 'FE Productores') : templateOverride;
            this.contacts = contacts;
        }
    }


    public static OrgWideEmailAddress getEmailForTemplate(String template) {
        for (OrgWideEmailAddress email: orgWideEmails) {
            if (templateToEmail.get(template) == email.Address) return email;
        }

        return null;
    }
}