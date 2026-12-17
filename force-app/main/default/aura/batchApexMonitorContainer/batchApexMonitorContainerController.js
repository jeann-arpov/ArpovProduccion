({
    handleOnInitComponent : function(component, event, helper) {
        var pageReference = component.get("v.pageReference");
        if (!pageReference || !pageReference.state) {
            return;
        }

        component.set('v.batchId', pageReference.state.c__batchId);
        component.set('v.title', pageReference.state.c__title);
        component.set('v.navigateToList', pageReference.state.c__navigateToList);
        component.set('v.navigateToSobject', pageReference.state.c__navigateToSobject);
        component.set('v.recordIds', pageReference.state.c__recordIds);
    },

    handleOnCompleted : function(component, event, helper) {
        var navigateToSobject = component.get('v.navigateToSobject');

        if (!$A.util.isEmpty(navigateToSobject)) {
            helper.loadResumenAndShow(component, navigateToSobject, 0);
            return;
        }

        component.set('v.processCompleted', true);
        helper.navigate(component);
    },

    handleNavigate : function(component, event, helper) {
        helper.navigate(component);
    }
})