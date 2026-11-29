# Rodi 360 — Backend API

Backend unificado en **Python + FastAPI** para la inspección asistida de vehículos (carrocería 360° y neumáticos) conectado a la aplicación móvil en Flutter.

---

## 1. APIs externas y tecnologías utilizadas

* **Google Gemini API** (SDK oficial `google-genai`): motor multimodal único para visión y generación estructurada en JSON.
  * **Lectura de flanco y profundidad (Niveles 2 y 3):** rotación automática ante saturación, límite de cuota (`429`) o timeout (`15 s` por defecto) entre `gemini-3.5-flash-lite`, `gemini-3.1-flash-lite`, `gemini-3.6-flash`, `gemini-3.7-flash`, `gemini-3.5-flash` y `gemma-4-31b-it`.
  * **Peritación de vídeo 360° (Nivel 5):** análisis en lotes de 2 fotogramas limpios (`1280 px`) + verificación con zoom mediante cajas `box_2d`, con rotación automática (`22 s` por defecto) priorizando `gemini-3.6-flash` y `gemini-3.7-flash`.
* **FastAPI + Uvicorn:** servidor REST, validación con Pydantic, CORS habilitado y servido estático de imágenes de evidencia en `/output`.
* **OpenCV (`cv2`) + Pillow (`PIL`):** extracción de fotogramas nítidos por varianza de Laplaciano, mejora de iluminación, recortes de zoom y dibujo de marcadores visuales sobre los desperfectos.

---

## 2. Configuración rápida

### Variables de entorno (`.env`)
Crea un archivo `.env` en `backend/` (no se sube a GitHub):

```env
GEMINI_API_KEY=tu_api_key_de_gemini
GEMINI_MODEL=gemini-3.5-flash-lite
GEMINI_MODEL_REINTENTO=gemini-3.6-flash
GEMINI_VIDEO_MODEL=gemini-3.6-flash
GEMINI_TIMEOUT_SEG=15
GEMINI_VIDEO_TIMEOUT_SEG=22
```

### Instalación y arranque

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000
```

Documentación interactiva automática (Swagger): `http://localhost:8000/docs`

---

## 3. Endpoints de la API interna (`main.py`)

| Método | Ruta | Formato | Descripción |
| :--- | :--- | :--- | :--- |
| `GET` | `/health` | — | Estado del servidor, niveles activos y monedas soportadas. |
| `GET` | `/mock/{nombre}` | — | Devuelve un informe guardado (`output/test_{nombre}/resultado.json`) con URLs sin consumir cuota de IA. |
| `POST` | `/nivel1/decodificar` | `application/json` | Decodifica y valida datos de un neumático a partir de texto. |
| `POST` | `/nivel2/neumatico` | `multipart/form-data` | Lee los datos de un neumático a partir de una o varias fotos del flanco. |
| `POST` | `/nivel3/profundidad` | `multipart/form-data` | Mide la profundidad central del dibujo mediante una moneda (IA o modo manual). |
| `POST` | `/nivel3/puntos` | `application/json` | Calcula la profundidad central al instante con 3 puntos `(x, y)` sin usar IA. |
| `POST` | `/analizar` | `multipart/form-data` | Analiza un vídeo 360° de carrocería y genera evidencias marcadas. |
| `POST` | `/inspeccion-completa` | `multipart/form-data` | Ejecuta Nivel 5 + Nivel 2 + Nivel 3 + Nivel 1 en una sola petición. |
| `GET` | `/output/{ruta}` | — | Sirve las imágenes estáticas generadas (`portada.jpg`, `dano_N.jpg`). |

---

## 4. Detalle de cada endpoint

### `GET /health`
```json
{
  "status": "ok",
  "niveles_activos": ["nivel1", "nivel2", "nivel3", "nivel5"],
  "lectores_nivel2": ["gemini", "gemini-reintento"],
  "monedas_nivel3": ["2", "1", "0.5", "0.2", "0.1", "0.05", "0.02", "0.01"]
}
```

### `POST /nivel1/decodificar`
**Request (`application/json`):**
```json
{
  "texto": "MICHELIN 205/55 R16 91V DOT HB8F 012X 2324 XL"
}
```

**Response:**
```json
{
  "texto_entrada": "MICHELIN 205/55 R16 91V DOT HB8F 012X 2324 XL",
  "texto_corregido": "MICHELIN 205/55 R16 91V DOT HB8F 012X 2324 XL",
  "marca": "MICHELIN",
  "medida": "205/55 R16 91V",
  "ancho_mm": 205,
  "perfil": 55,
  "llanta_pulgadas": 16,
  "indice_carga": 91,
  "carga_kg": 615,
  "codigo_velocidad": "V",
  "velocidad_max_kmh": 240,
  "fabricacion": { "semana": 23, "anio": 2024 },
  "reforzado": true,
  "runflat": null,
  "invierno": null,
  "avisos": []
}
```

### `POST /nivel2/neumatico`
**Parámetros (`multipart/form-data`):**
* `fotos` *(requerido)*: una o varias imágenes del flanco del neumático.
* `juntar_fotos` *(opcional, bool, defecto `true`)*: `true` si son del mismo neumático; `false` para analizar cada foto por separado.

**Response:**
```json
{
  "neumaticos": [
    {
      "archivos": ["foto_1.jpg"],
      "leido_con": "gemini",
      "texto_leido": "MICHELIN | 205/55 R16 91V | DOT HB8F 012X 2324 | XL",
      "marca": "MICHELIN",
      "medida": "205/55 R16 91V",
      "ancho_mm": 205,
      "perfil": 55,
      "llanta_pulgadas": 16,
      "indice_carga": 91,
      "carga_kg": 615,
      "codigo_velocidad": "V",
      "velocidad_max_kmh": 240,
      "fabricacion": { "semana": 23, "anio": 2024 },
      "reforzado": true,
      "runflat": null,
      "invierno": null,
      "avisos": []
    }
  ]
}
```

### `POST /nivel3/profundidad`
**Parámetros (`multipart/form-data`):**
* `fotos` *(requerido)*: una o varias fotos de la ranura central con moneda.
* `moneda` *(opcional, defecto `"1"`)*: `"2"`, `"1"`, `"0.5"`, `"0.2"`, `"0.1"`, `"0.05"`, `"0.02"` o `"0.01"`.
* `puntos` *(opcional, solo con 1 foto)*: 3 puntos manuales (`"x1,y1 x2,y2 x3,y3"` o JSON).

**Response:**
```json
{
  "profundidad_mm": 4.8,
  "estado": "correcto",
  "moneda_diametro_mm": 23.25,
  "fotos": [
    {
      "archivo": "central_1.jpg",
      "profundidad_mm": 4.8,
      "metodo": "gemini",
      "avisos": [],
      "comentario_ia": "Moneda visible insertada en la ranura",
      "caja_px": [412, 285, 690, 513]
    }
  ]
}
```
Estados posibles: `"correcto"` (>= 3.0 mm), `"cambiar pronto"` (1.6 a 2.9 mm), `"ilegal: cambiar ya"` (< 1.6 mm) y `"sin medir"` (`null`).

### `POST /nivel3/puntos`
**Request (`application/json`):**
```json
{
  "arriba": [512, 300],
  "izquierda": [430, 420],
  "derecha": [600, 418],
  "moneda": "1"
}
```

**Response:**
```json
{
  "profundidad_mm": 6.4,
  "estado": "correcto",
  "metodo": "manual",
  "moneda_diametro_mm": 23.25,
  "puntos_px": {
    "arriba": [512, 300],
    "izquierda": [430, 420],
    "derecha": [600, 418]
  },
  "avisos": []
}
```

### `POST /analizar`
**Parámetros (`multipart/form-data`):**
* `video` *(requerido)*: vídeo 360° del vehículo.

**Response:**
```json
{
  "vehiculo": {
    "matricula": "8958 NBR",
    "marca_modelo": "BMW X1 M Sport",
    "color": "Blanco",
    "condiciones": "Iluminación interior correcta",
    "portada_path": "output/inspeccion_a1b2c3d4/portada.jpg",
    "portada_url": "http://<host>:8000/output/inspeccion_a1b2c3d4/portada.jpg"
  },
  "resumen": "Resumen profesional de peritación en 2-3 frases.",
  "zonas_sin_danos": ["Capó", "Faros delanteros", "Portón trasero"],
  "desperfectos": [
    {
      "id": 1,
      "zona_id": "puerta_del_der",
      "zona_texto": "Puerta delantera derecha",
      "descripcion": "Pequeña raya vertical en la zona media inferior",
      "estado": "Confirmado",
      "timestamp_seg": 9.6,
      "img_general_path": "output/inspeccion_a1b2c3d4/dano_1.jpg",
      "img_ampliacion_path": "output/inspeccion_a1b2c3d4/dano_1.jpg",
      "img_general_url": "http://<host>:8000/output/inspeccion_a1b2c3d4/dano_1.jpg",
      "img_ampliacion_url": "http://<host>:8000/output/inspeccion_a1b2c3d4/dano_1.jpg"
    }
  ]
}
```

### `POST /inspeccion-completa`
Ejecuta el vídeo 360° (`video`) junto con los campos opcionales `fotos_neumaticos`, `juntar_fotos`, `fotos_profundidad`, `moneda` y `texto_neumatico`. Devuelve el mismo objeto raíz que `/analizar` añadiendo `"neumaticos"`, `"profundidad_neumatico"` y `"neumatico_texto"`.
