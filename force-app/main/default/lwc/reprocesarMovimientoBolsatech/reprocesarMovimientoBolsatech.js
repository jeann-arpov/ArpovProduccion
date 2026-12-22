import { LightningElement, api } from "lwc";
import reprocesar from "@salesforce/apex/CuentaGranariaVarietalValidator.reprocesar";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { notifyRecordUpdateAvailable } from "lightning/uiRecordApi";
import { errorEvent } from "c/utils";

export default class ReprocesarMovimientoBolsatech extends LightningElement {
  @api recordId;
  isExecuting = false;

  @api async invoke() {
    if (this.isExecuting) {
      return;
    }

    this.isExecuting = true;

    try {
      await reprocesar({ recordId: this.recordId });

      this.dispatchEvent(
        new ShowToastEvent({
          message: "Camión reprocesado",
          variant: "success"
        })
      );

      notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
    } catch (e) {
      this.dispatchEvent(errorEvent(e));
    }

    this.isExecuting = false;
  }
}
