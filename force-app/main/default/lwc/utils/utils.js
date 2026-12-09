const getFieldErrors = (fieldErrors, supressField) =>
  fieldErrors
    ? Object.entries(fieldErrors).map(
        (a) => (supressField ? "" : a[0] + " ") + a[1].map((err) => err.message)
      )
    : [];
const getPageErrors = (pageErrors) =>
  pageErrors ? pageErrors.map((e) => e.message) : [];

const reduceErrors = (errors, supressField = false) => {
  console.log(errors);

  if (!Array.isArray(errors)) {
    errors = [errors];
  }

  return (
    errors
      // Remove null/undefined items
      .filter((error) => !!error)
      // Extract an error message
      .map((error) => {
        // UI API read errors
        if (Array.isArray(error.body)) {
          return error.body.map((e) => e.message);
        }
        // UI API DML, Apex and network errors
        else if (error.body && typeof error.body.message === "string") {
          return error.body.message;
        }

        // DML results
        else if (error.body && Array.isArray(error.body.message)) {
          let idx = 1;
          let err = [];
          for (let record of response.body.message) {
            let error =
              getFieldErrors(record.fieldErrors).join("\n") +
              getPageErrors(record.pageErrors).join("\n");
            if (error) err.push("Error en el registro " + idx + ": " + error);
            idx++;
          }
          return err.join("\n");
        }

        //Page errors
        else if (
          error.body &&
          (error.body.fieldErrors || error.body.pageErrors)
        ) {
          return (
            getFieldErrors(error.body.fieldErrors, supressField).join("\n") +
            getPageErrors(error.body.pageErrors).join("\n")
          );
        }
        // JS errors
        else if (typeof error.message === "string") {
          return error.message;
        }
        // Unknown error shape
        return error;
      })
      // Flatten
      .reduce((prev, curr) => prev.concat(curr), [])
      // Remove empty strings
      .filter((message) => !!message)
  );
};

const validateInputs = (form) => {
  const elems = Array.from(
    form.querySelectorAll(
      "lightning-input,lightning-combobox,lightning-base-combobox,lightning-input-field,lightning-radio-group,c-lookup,lightning-textarea"
    )
  );
  console.log(form, elems.length);
  return elems.reduce((validSoFar, inputCmp) => {
    return validSoFar && inputCmp.reportValidity();
  }, true);
};

const getRecordFromInputs = (form) => {
  const record = {};

  for (let input of form.querySelectorAll(
    "lightning-input-field,lightning-input,lightning-combobox"
  )) {
    record[input.fieldName || input.name] = input.dataset.value || input.value;
  }

  if (record["Id"] != null && record["Id"].trim() == "") record["Id"] = null;
  return record;
};

const getRecordsFromForms = (elem) => {
  return Array.from(elem.querySelectorAll("lightning-record-edit-form")).map(
    (form) => getRecordFromInputs(form)
  );
};

import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { trackErrorFuncional } from "c/portalGa4Events";

const CORTE_DE_RED =
  /disconnected or canceled|request aborted|the request was canceled|failed to fetch|networkerror|error fetching|net::err/i;

function mensajeToastError(err) {
  const texto = reduceErrors(err).join("\n");
  if (!texto || CORTE_DE_RED.test(texto)) {
    return "Se cortó la conexión. Probá de nuevo.";
  }
  return texto;
}

const errorEvent = (err, extras = {}) => {
  try {
    const messages = reduceErrors(err);
    trackErrorFuncional(err, { messages, ...extras });
  } catch (e) {
    // no bloquear UX por analytics
  }
  return new ShowToastEvent({
    title: "Error",
    message: extras.mensaje || mensajeToastError(err),
    variant: "error",
    mode: "sticky"
  });
};

const warningEvent = (war) => {
  return new ShowToastEvent({
    title: "Atención",
    message: reduceErrors(war).join("\n"),
    variant: "warning",
    mode: "sticky"
  });
};

function getPageParameter(name) {
  return new URLSearchParams(window.location.search).get(name);
}

async function doRequest(callback) {
  this.loading = true;

  try {
    await callback();
  } catch (e) {
    this.onError(e);
  }

  this.loading = false;
}

const normalizeCuit = (value) => {
  if (!value) return "";
  return value.replace(/[^0-9]/g, "");
};

const formatCuit = (value) => {
  const digits = normalizeCuit(value);
  if (digits.length !== 11) return digits;
  return digits.replace(/^(\d{2})(\d{8})(\d{1})$/, "$1-$2-$3");
};

function isSecuenciaConsecutiva(digits, step) {
  for (let i = 1; i < digits.length; i++) {
    if ((Number(digits[i - 1]) + step + 10) % 10 !== Number(digits[i]))
      return false;
  }
  return true;
}

/**
 * Valida un celular argentino: +549 seguido de 10 dígitos, sin todos los dígitos iguales
 * ni consecutivos (1234567890, 9876543210). Devuelve el mensaje de error o '' si es válido.
 * Mantener alineado con editProfileController.getMobilePhoneError.
 */
function getMobilePhoneError(value) {
  const phone = (value || "").trim();
  if (!phone) return "Ingresá tu número de celular.";
  if (!/^\+549\d{10}$/.test(phone)) {
    return "El celular debe tener el formato +549 seguido de 10 dígitos, sin espacios ni guiones (ej. +5491123456789).";
  }
  const digits = phone.slice(4);
  if (/^(\d)\1+$/.test(digits))
    return "El número no puede tener todos los dígitos iguales.";
  if (isSecuenciaConsecutiva(digits, 1) || isSecuenciaConsecutiva(digits, -1)) {
    return "El número no puede ser una secuencia de dígitos consecutivos.";
  }
  return "";
}

function isModifiedClick(event) {
  if (!event) return false;
  return Boolean(
    event.metaKey ||
    event.ctrlKey ||
    event.shiftKey ||
    event.altKey ||
    (typeof event.button === "number" && event.button !== 0)
  );
}

/**
 * Vínculo real a la licencia. La página Visualforce arma el token con la sesión
 * y redirige a SGL, así el navegador puede abrirla en otra pestaña.
 */
function buildSglLicenseHref(licenseId, returnUrl) {
  if (!licenseId) return "";
  const path = window.location.pathname || "";
  const nested = path.indexOf("/s/");
  let prefix = "";
  if (nested >= 0) {
    prefix = path.substring(0, nested);
  } else if (path.endsWith("/s")) {
    prefix = path.slice(0, -2);
  }
  const params = new URLSearchParams({
    licenseId: String(licenseId),
    returnUrl: returnUrl || window.location.href
  });
  return `${prefix}/apex/SGL_Redirectpage?${params.toString()}`;
}

/**
 * Redirige a SGL por GET con el token cifrado.
 * Misma pestaña: standard__webPage abre URLs externas en ventana nueva.
 */
function redirectToSglWithToken(
  navContext,
  actionUrl,
  token,
  returnUrl,
  licenseCode
) {
  if (!actionUrl || !token) {
    throw new Error(
      "actionUrl y token son requeridos para redirectToSglWithToken"
    );
  }
  const base = String(actionUrl).replace(/\/+$/, "");
  const path = licenseCode ? "/License/" + encodeURIComponent(licenseCode) : "";
  const url =
    base +
    path +
    "?token=" +
    encodeURIComponent(token) +
    "&url=" +
    encodeURIComponent(returnUrl || window.location.href);
  window.open(url, "_self");
}

/**
 * Redimensionado de columnas (tablas con table-layout: fixed) mediante arrastre
 * del borde derecho del encabezado. El delta se compensa en la columna vecina
 * para que el ancho total (100%) se conserve y no aparezca scroll horizontal.
 */
const MIN_COLUMN_WIDTH = 48;

function initColumnResize(component, event, storageKey, minWidth) {
  const handle = event.currentTarget;
  const index = parseInt(handle.dataset.index, 10);
  const table = component.template.querySelector("table");
  if (!table) return;
  const cols = table.querySelectorAll("colgroup col");
  const ths = table.querySelectorAll("thead th");
  if (!cols.length || !ths.length || index < 0 || index + 1 >= cols.length) {
    return;
  }
  const widths = [];
  ths.forEach((th) => {
    widths.push(th.offsetWidth || th.getBoundingClientRect().width || 0);
  });
  const total = widths.reduce((a, b) => a + b, 0);
  if (!total) return;

  const min = minWidth || MIN_COLUMN_WIDTH;
  const startX = event.clientX;
  let pcts = null;

  const onMove = (ev) => {
    const delta = ev.clientX - startX;
    const a = index;
    const b = index + 1;
    const maxDelta = Math.max(0, widths[b] - min);
    const minDelta = -Math.max(0, widths[a] - min);
    const clamped = Math.max(minDelta, Math.min(delta, maxDelta));
    const newWidths = widths.slice();
    newWidths[a] = widths[a] + clamped;
    newWidths[b] = widths[b] - clamped;
    pcts = [];
    newWidths.forEach((w, i) => {
      const p = (w / total) * 100;
      pcts.push(p);
      if (cols[i]) cols[i].style.width = p + "%";
    });
  };

  const onUp = () => {
    window.removeEventListener("pointermove", onMove);
    window.removeEventListener("pointerup", onUp);
    if (pcts) {
      saveColumnWidths(storageKey, pcts);
    }
  };

  window.addEventListener("pointermove", onMove);
  window.addEventListener("pointerup", onUp);
}

function saveColumnWidths(storageKey, pcts) {
  if (!storageKey || !Array.isArray(pcts)) return;
  try {
    localStorage.setItem(storageKey, JSON.stringify(pcts));
  } catch {
    // noop
  }
}

function applySavedColumnWidths(component, storageKey) {
  if (!storageKey) return;
  let pcts = null;
  try {
    pcts = JSON.parse(localStorage.getItem(storageKey));
  } catch {
    // noop
  }
  if (!Array.isArray(pcts) || !pcts.length) return;
  const table = component.template.querySelector("table");
  if (!table) return;
  const cols = table.querySelectorAll("colgroup col");
  if (!cols.length) return;
  pcts.forEach((p, i) => {
    if (cols[i] && typeof p === "number" && isFinite(p)) {
      cols[i].style.width = p + "%";
    }
  });
}

export {
  reduceErrors,
  validateInputs,
  getRecordFromInputs,
  getRecordsFromForms,
  errorEvent,
  warningEvent,
  getPageParameter,
  doRequest,
  normalizeCuit,
  formatCuit,
  redirectToSglWithToken,
  getMobilePhoneError,
  isModifiedClick,
  buildSglLicenseHref,
  initColumnResize,
  saveColumnWidths,
  applySavedColumnWidths
};
