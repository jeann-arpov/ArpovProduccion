import { LightningElement, api, wire } from 'lwc';
import cuerpo from '@salesforce/apex/EnvioCorreoVistaController.cuerpo';

export default class EnvioCorreoVista extends LightningElement {
    @api recordId;
    html = '';
    cargado = false;

    @wire(cuerpo, { envioId: '$recordId' })
    wired(resultado) {
        this.cargado = true;
        this.html = resultado && resultado.data ? resultado.data : '';
        this.pintar();
    }

    get mostrar() {
        return this.cargado && !!this.html;
    }

    get vacio() {
        return this.cargado && !this.html;
    }

    renderedCallback() {
        this.pintar();
    }

    pintar() {
        const hoja = this.template.querySelector('.hoja');
        if (!hoja || !this.html || hoja.dataset.listo === 'si') {
            return;
        }
        const estilos = Array.from(this.html.matchAll(/<style[^>]*>([\s\S]*?)<\/style>/gi))
            .map((coincidencia) => coincidencia[1])
            .join('\n');
        const cuerpo = this.html.match(/<body[^>]*>([\s\S]*?)<\/body>/i);
        const contenido = cuerpo ? cuerpo[1] : this.html;
        hoja.innerHTML = `<style>${estilos}</style>${contenido}`;
        hoja.dataset.listo = 'si';
    }
}
