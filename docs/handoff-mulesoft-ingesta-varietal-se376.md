# Handoff MuleSoft — Ingesta Varietal de Trigo (SE-376)

**Destinatario:** Epidata / MuleSoft
**Autor:** Jean (Salesforce)
**Fecha:** Diciembre 2026
**API Version:** v68.0
**Org destino:** ArpovTest (sandbox)

---

## 1. Objetivo

Que MuleSoft, al procesar el archivo varietal de Bolsatech (`BT_TRIGO_*.xlsx`), deje en Salesforce:

1. Un registro de **ingesta** (uno por archivo) con su hash y conteos.
2. Los **camiones** (`Movimiento_BolsaTech__c`) enlazados a esa ingesta.
3. El **archivo original** guardado como Salesforce File, ligado a la ingesta.

> Todo lo que sigue ya está configurado del lado Salesforce. MuleSoft solo ejecuta las llamadas REST.

---

## 2. Requisitos previos (ya cumplidos en Salesforce)

| Requisito                                                                                               | Estado |
| ------------------------------------------------------------------------------------------------------- | ------ |
| Usuario de integración `service-mulesoft@sembraevolucion.com.ar.test` con **API Enabled**               | ✅     |
| Perm set `MuleSoft_Ingesta_MBT_Varietal` asignado                                                       | ✅     |
| Acceso a `ContentVersion` (create/read)                                                                 | ✅     |
| Acceso a `ContentDocumentLink` (create)                                                                 | ✅     |
| FLS a `ContentVersion.FirstPublishLocationId`, `Ingesta_MBT__c.*`, `Movimiento_BolsaTech__c.Ingesta__c` | ✅     |

No hace falta pedir ningún permiso adicional.

---

## 3. Objetos y campos destino

### 3.1 `Ingesta_MBT__c` (uno por archivo)

| Campo                          | Tipo                     | Obligatorio | Nota                                                   |
| ------------------------------ | ------------------------ | ----------- | ------------------------------------------------------ |
| `Nombre_Archivo__c`            | Text(255)                | Sí          | Nombre del archivo                                     |
| `Hash__c`                      | Text(64) **External ID** | Sí          | SHA-256 del contenido del archivo (hex, 64 caracteres) |
| `Fecha_Ingesta__c`             | DateTime                 | Sí          | Fecha/hora de la ingesta                               |
| `Estado__c`                    | Picklist                 | Sí          | `OK` / `Parcial` / `Rechazado`                         |
| `Filas_Leidas__c`              | Number                   | No          | Total de filas del archivo                             |
| `MBT_Creados__c`               | Number                   | No          | Camiones creados                                       |
| `Duplicados__c`                | Number                   | No          | Camiones duplicados (por hash)                         |
| `Con_Error__c`                 | Number                   | No          | Camiones con error                                     |
| `Resultado__c`                 | Text(255)                | No          | Resumen/observaciones                                  |
| `Archivo_ContentDocumentId__c` | Text(18)                 | No          | Id del archivo subido (ver §5)                         |

### 3.2 `Movimiento_BolsaTech__c` (uno por camión)

| Campo        | Nota                          |
| ------------ | ----------------------------- |
| `Ingesta__c` | Lookup al registro de ingesta |
| `Hash__c`    | Mismo SHA-256 del archivo     |

---

## 4. Flujo completo (orden obligatorio)

```
1) upsert Ingesta_MBT__c por Hash__c
2) insert Movimiento_BolsaTech__c (con Ingesta__c + Hash__c)
3) upload del archivo (ContentVersion) ligado a la ingesta
4) guardar el ContentDocumentId en la ingesta
5) cerrar la ingesta (Estado__c final + Resultado__c)
```

---

## 5. Subida del archivo (detalle)

### 5.1 Request

```
POST /services/data/v68.0/sobjects/ContentVersion
Content-Type: application/json
Authorization: Bearer <token>

{
  "Title": "BT_TRIGO_20261109_01.xlsx",
  "PathOnClient": "BT_TRIGO_20261109_01.xlsx",
  "VersionData": "<archivo completo en base64>",
  "FirstPublishLocationId": "<Id del registro Ingesta_MBT__c>"
}
```

### 5.2 Explicación campo por campo

| Campo                    | Obligatorio           | Qué poner                                                                                                                                                             |
| ------------------------ | --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Title`                  | Sí                    | Nombre del archivo (se muestra como título)                                                                                                                           |
| `PathOnClient`           | Sí                    | Nombre del archivo con extensión (es el "nombre de archivo" que verá el usuario al descargar)                                                                         |
| `VersionData`            | Sí                    | **Contenido completo del archivo codificado en base64** (no el hash, no el nombre: los bytes del `.xlsx`)                                                             |
| `FirstPublishLocationId` | No (pero recomendado) | El `Id` del registro `Ingesta_MBT__c`. Salesforce **crea automáticamente** el `ContentDocumentLink` para que el archivo aparezca en la sección "Files" de esa ingesta |

### 5.3 Tamaño y base64

- El `VersionData` acepta archivos **hasta 50 MB** (tamaño del archivo original, no del base64).
- La codificación base64 "infla" el payload ~33%: un archivo de 50 MB genera una cadena base64 de ~67 MB.
- Un `.xlsx` de camiones suele pesar pocos KB/MB, así que **50 MB es más que suficiente**.
- Si el archivo superara 50 MB, hay que usar carga **multipart** (no el base64 simple). Avisar a Salesforce en ese caso.

### 5.4 Response

La llamada devuelve el registro creado. Lo importante es el **`id` del ContentVersion**:

```json
{ "id": "068Ec000000XXXXXX", "success": true, "errors": [] }
```

### 5.5 Recuperar el ContentDocumentId

El `id` devuelto es el del **ContentVersion**, pero la ingesta necesita el **ContentDocumentId** (el "documento" que agrupa versiones y que se linkea al registro).

```
GET /services/data/v68.0/query/?q=SELECT+ContentDocumentId+FROM+ContentVersion+WHERE+Id='068Ec000000XXXXXX'
```

Response:

```json
{
  "records": [{ "ContentDocumentId": "069Ec000000YYYYYY" }]
}
```

### 5.6 Guardar el id en la ingesta

```
PATCH /services/data/v68.0/sobjects/Ingesta_MBT__c/<Id ingesta>
Content-Type: application/json

{ "Archivo_ContentDocumentId__c": "069Ec000000YYYYYY" }
```

> Con esto, el campo fórmula `Ver_Archivo__c` del camión puede linkear directo al archivo.

---

## 6. Hash y deduplicación

- Calcular **SHA-256** del contenido del archivo (bytes) y convertir a **hexadecimal** (64 caracteres, minúsculas).
- Se usa en `Ingesta_MBT__c.Hash__c` (External ID) para hacer **upsert** y evitar ingestas duplicadas del mismo archivo.
- Ejemplo de hash: `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`.

Upsert por External ID:

```
PATCH /services/data/v68.0/sobjects/Ingesta_MBT__c/Hash__c/<hash>
{ ... campos ... }
```

---

## 7. Errores comunes

| Error                                                            | Causa                                             | Solución                                                               |
| ---------------------------------------------------------------- | ------------------------------------------------- | ---------------------------------------------------------------------- |
| `INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY`                  | Falta acceso a ContentVersion/ContentDocumentLink | Ya está otorgado vía perm set                                          |
| `REQUIRED_FIELD_MISSING` en `VersionData`/`Title`/`PathOnClient` | No se mandó base64 o nombre                       | Completar los 3 campos obligatorios                                    |
| `File size exceeds maximum`                                      | Archivo > 50 MB                                   | Usar multipart o pedir soporte                                         |
| `DUPLICATE_VALUE`                                                | Hash repetido con unique                          | No aplica: `Hash__c` es External ID **sin** unique, permite duplicados |

---

## 8. Ejemplo completo

```bash
# 1) Ingesta (upsert por hash)
POST /services/data/v68.0/sobjects/Ingesta_MBT__c/Hash__c/e3b0c442...b855
{
  "Nombre_Archivo__c": "BT_TRIGO_20261109_01.xlsx",
  "Fecha_Ingesta__c": "2026-12-20T14:00:00Z",
  "Estado__c": "OK",
  "Filas_Leidas__c": 30,
  "MBT_Creados__c": 30
}
# -> { "id": "a7hEc000000XXXXXX" }

# 2) Camión
POST /services/data/v68.0/sobjects/Movimiento_BolsaTech__c
{ "Estado__c": "Creado", "Cultivo__c": "TRIGO", "CTG__c": "10100000000001",
  "Ingesta__c": "a7hEc000000XXXXXX",
  "Hash__c": "e3b0c442...b855" }

# 3) Archivo
POST /services/data/v68.0/sobjects/ContentVersion
{ "Title": "BT_TRIGO_20261109_01.xlsx", "PathOnClient": "BT_TRIGO_20261109_01.xlsx",
  "VersionData": "<base64>", "FirstPublishLocationId": "a7hEc000000XXXXXX" }
# -> { "id": "068Ec000000ZZZZZZ" }

# 4) Recuperar ContentDocumentId
GET /services/data/v68.0/query/?q=SELECT+ContentDocumentId+FROM+ContentVersion+WHERE+Id='068Ec000000ZZZZZZ'

# 5) Linkar a la ingesta
PATCH /services/data/v68.0/sobjects/Ingesta_MBT__c/a7hEc000000XXXXXX
{ "Archivo_ContentDocumentId__c": "069Ec000000WWWWWW" }
```
