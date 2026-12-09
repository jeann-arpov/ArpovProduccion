public class EnviarEmailVencimiento {
    public class Solicitud {
        @InvocableVariable(label='Vencimiento' description='Id del vencimiento que dispara el aviso' required=true)
        public Id vencimientoId;

        @InvocableVariable(label='Dias de anticipacion' description='20, 10 o 5, segun la ruta del flow' required=true)
        public Integer dias;
    }

    @InvocableMethod(label='Envio de Emails por Vencimientos' description='Envia emails con la plantilla y attachment de la factura a los vencimientos correspondientes' category='ERPvs__Vencimientos__c')
    public static void envioMails(List<Solicitud> solicitudes) {
        Map<Id, Integer> diasPorVencimiento = new Map<Id, Integer>();
        if (solicitudes != null) {
            for (Solicitud solicitud : solicitudes) {
                if (solicitud == null || solicitud.vencimientoId == null) {
                    continue;
                }
                diasPorVencimiento.put(solicitud.vencimientoId, solicitud.dias);
            }
        }
        if (diasPorVencimiento.isEmpty()) {
            return;
        }

        Map<Id, Integer> diasPorComprobante = new Map<Id, Integer>();
        for (ERPvs__Vencimientos__c vencimiento : [
            SELECT ERPvs__Comprobante_Venta__c
            FROM ERPvs__Vencimientos__c
            WHERE Id IN :diasPorVencimiento.keySet()
            AND ERPvs__Importe_MO_x_Signo__c > 0
            AND ERPvs__Comprobante_Venta__r.ERPvs__Empresa_Sucursal__c = :UtilsMovimientoFondo.parametro.Punto_de_Venta_cyo_SE__c
        ]) {
            if (vencimiento.ERPvs__Comprobante_Venta__c == null || diasPorComprobante.containsKey(vencimiento.ERPvs__Comprobante_Venta__c)) {
                continue;
            }
            diasPorComprobante.put(vencimiento.ERPvs__Comprobante_Venta__c, diasPorVencimiento.get(vencimiento.Id));
        }
        if (diasPorComprobante.isEmpty()) {
            return;
        }
        enviar(diasPorComprobante);
    }

    @TestVisible
    static void enviar(Map<Id, Integer> diasPorComprobante) {
        if (diasPorComprobante == null || diasPorComprobante.isEmpty()) {
            return;
        }
        BatchApexCVsEnviarEmails.envioMails([
            SELECT Name, ERPvs__Cliente__c, ERPvs__Empresa_Sucursal__c
            FROM ERPvs__Comprobante_Venta__c
            WHERE Id IN :diasPorComprobante.keySet()
        ], false, FacturaVencimientoEnvioService.PLANTILLA, diasPorComprobante);
    }
}
