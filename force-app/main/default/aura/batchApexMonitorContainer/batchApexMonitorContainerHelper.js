({
    loadResumenAndShow : function(component, loteId, attempt) {
        var helper = this;
        var action = component.get("c.getResumenConversionVentas");
        action.setParams({
            loteId: loteId,
            recordIdsCsv: component.get('v.recordIds')
        });
        action.setCallback(this, function(response) {
            if (response.getState() === "SUCCESS") {
                var message = response.getReturnValue();
                if (message) {
                    message = message.split(' || ').join('\n');
                }

                if ($A.util.isEmpty(message) && attempt < 5) {
                    window.setTimeout($A.getCallback(function() {
                        helper.loadResumenAndShow(component, loteId, attempt + 1);
                    }), 2000);
                    return;
                }

                component.set('v.processCompleted', true);

                if ($A.util.isEmpty(message)) {
                    message = 'Proceso finalizado.';
                }

                component.set('v.resumenMessage', message);
                component.set('v.showResumen', true);
                helper.showToast(
                    component,
                    component.get('v.title') || 'Proceso finalizado',
                    message,
                    message.indexOf('no se convirtieron') >= 0 ? 'warning' : 'success'
                );
                return;
            }

            component.set('v.processCompleted', true);
            helper.showToast(
                component,
                'Error al obtener resumen',
                response.getError() && response.getError()[0] ? response.getError()[0].message : 'Error desconocido',
                'error'
            );
        });
        $A.enqueueAction(action);
    },

    navigate : function(component) {
        var navigateToSobject = component.get('v.navigateToSobject');
        var navigateToList = component.get('v.navigateToList');

        if (!$A.util.isEmpty(navigateToSobject)) {
            var navEvt = $A.get("e.force:navigateToSObject");
            navEvt.setParams({
                recordId: navigateToSobject,
                slideDevName: "related"
            });
            navEvt.fire();
            return;
        }

        if (!$A.util.isEmpty(navigateToList)) {
            var urlEvent = $A.get("e.force:navigateToURL");
            if (urlEvent) {
                urlEvent.setParams({ url: '/lightning/o/' + navigateToList + '/list' });
                urlEvent.fire();
                return;
            }

            window.parent.location.href = '/lightning/o/' + navigateToList + '/list';
        }
    },

    showToast : function(component, title, message, variant) {
        var notifLib = component.find("notifLib");
        if (notifLib) {
            notifLib.showToast({
                title: title,
                message: message,
                variant: variant || 'info',
                mode: 'sticky'
            });
            return;
        }

        var toastEvent = $A.get("e.force:showToast");
        if (toastEvent) {
            toastEvent.setParams({
                title: title,
                message: message,
                type: variant || 'info',
                mode: 'sticky'
            });
            toastEvent.fire();
        }
    }
})