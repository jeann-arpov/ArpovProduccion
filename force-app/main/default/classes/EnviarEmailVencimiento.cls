public class EnviarEmailVencimiento {
    public class Solicitud {
        @InvocableVariable(label='Vencimiento' description='Id del vencimiento que dispara el aviso')
        public Id vencimientoId;

        @InvocableVariable(label='Dias de anticipacion' description='20, 10 o 5, segun la ruta del flow')
        public Integer dias;

        @InvocableVariable(label='Vencimiento programado' description='Id que mandaba el flow anterior')
        public Id scope;
    }

    @InvocableMethod(label='Envio de Emails por Vencimientos' description='Envia emails con la plantilla y attachment de la factura a los vencimientos correspondientes' category='ERPvs__Vencimientos__c')
    public static void envioMails(List<Solicitud> solicitudes) {
        Map<Id, Integer> diasPorVencimiento = new Map<Id, Integer>();
        if (solicitudes != null) {
            for (Solicitud solicitud : solicitudes) {
                if (solicitud == null) {
                    continue;
                }
                Id vencimientoId = solicitud.vencimientoId != null ? solicitud.vencimientoId : solicitud.scope;
                if (vencimientoId == null) {
                    continue;
                }
                diasPorVencimiento.put(vencimientoId, solicitud.dias);
            }
        }
        if (diasPorVencimiento.isEmpty()) {
            return;
        }

        Map<Id, Integer> diasPorComprobante = new Map<Id, Integer>();
        for (ERPvs__Vencimientos__c vencimiento : [
            SELECT ERPvs__Comprobante_Venta__c, ERPvs__Fecha_Vencimiento__c
            FROM ERPvs__Vencimientos__c
            WHERE Id IN :diasPorVencimiento.keySet()
            AND ERPvs__Importe_MO_x_Signo__c > 0
            AND ERPvs__Comprobante_Venta__r.ERPvs__Empresa_Sucursal__c = :UtilsMovimientoFondo.parametro.Punto_de_Venta_cyo_SE__c
        ]) {
            if (vencimiento.ERPvs__Comprobante_Venta__c == null || diasPorComprobante.containsKey(vencimiento.ERPvs__Comprobante_Venta__c)) {
                continue;
            }
            Integer dias = diasPorVencimiento.get(vencimiento.Id);
            diasPorComprobante.put(
                vencimiento.ERPvs__Comprobante_Venta__c,
                dias == null ? diasSegunFecha(vencimiento.ERPvs__Fecha_Vencimiento__c) : dias
            );
        }
        if (diasPorComprobante.isEmpty()) {
            return;
        }
        enviar(diasPorComprobante);
    }

    @TestVisible
    static Integer diasSegunFecha(Date vencimiento) {
        Integer falta = vencimiento == null ? 5 : Date.today().daysBetween(vencimiento);
        if (falta >= 15) {
            return 20;
        }
        if (falta >= 8) {
            return 10;
        }
        return 5;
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
