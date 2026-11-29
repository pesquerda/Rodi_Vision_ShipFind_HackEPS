import io
import json
import os
import re
import sys
import time
from pathlib import Path

import cv2
from dotenv import load_dotenv
from PIL import Image, ImageDraw, ImageEnhance, ImageFont, ImageStat

load_dotenv()

ZONAS_NOMBRES = {
    "paragolpes_del_izq": "Paragolpes delantero izquierdo",
    "paragolpes_del_cen": "Paragolpes delantero central",
    "paragolpes_del_der": "Paragolpes delantero derecho",
    "capo": "Capó",
    "faros_delanteros": "Faros delanteros",
    "techo": "Techo",
    "aleta_del_izq": "Aleta delantera izquierda",
    "puerta_del_izq": "Puerta delantera izquierda",
    "puerta_tras_izq": "Puerta trasera izquierda",
    "aleta_tras_izq": "Aleta trasera izquierda",
    "aleta_del_der": "Aleta delantera derecha",
    "puerta_del_der": "Puerta delantera derecha",
    "puerta_tras_der": "Puerta trasera derecha",
    "aleta_tras_der": "Aleta trasera derecha",
    "retrovisores": "Retrovisores",
    "paragolpes_tras_izq": "Paragolpes trasero izquierdo",
    "paragolpes_tras_cen": "Paragolpes trasero central",
    "paragolpes_tras_der": "Paragolpes trasero derecho",
    "porton_trasero": "Portón trasero",
    "rueda_del_izq": "Rueda delantera izquierda",
    "rueda_del_der": "Rueda delantera derecha",
    "rueda_tras_izq": "Rueda trasera izquierda",
    "rueda_tras_der": "Rueda trasera derecha",
}
ZONAS_VALIDAS = list(ZONAS_NOMBRES.keys())

FALLBACK_ZONA = {
    "techo": (50.0, 32.0),
    "capo": (50.0, 56.0),
    "faros_delanteros": (50.0, 62.0),
    "paragolpes_del_cen": (50.0, 72.0),
    "paragolpes_del_izq": (32.0, 68.0),
    "paragolpes_del_der": (68.0, 68.0),
    "porton_trasero": (50.0, 48.0),
    "paragolpes_tras_cen": (50.0, 64.0),
    "paragolpes_tras_izq": (32.0, 60.0),
    "paragolpes_tras_der": (68.0, 60.0),
    "puerta_del_izq": (40.0, 52.0),
    "puerta_tras_izq": (26.0, 50.0),
    "aleta_del_izq": (55.0, 54.0),
    "aleta_tras_izq": (16.0, 50.0),
    "puerta_del_der": (60.0, 52.0),
    "puerta_tras_der": (74.0, 50.0),
    "aleta_del_der": (45.0, 54.0),
    "aleta_tras_der": (84.0, 50.0),
    "retrovisores": (50.0, 44.0),
    "rueda_del_izq": (58.0, 66.0),
    "rueda_tras_izq": (20.0, 64.0),
    "rueda_del_der": (42.0, 66.0),
    "rueda_tras_der": (80.0, 64.0),
}

GEMINI_MODELOS_RESERVA = [
    "gemini-3.6-flash",
    "gemini-3.7-flash",
    "gemini-3.5-flash-lite",
    "gemini-3.1-flash-lite",
    "gemini-3.5-flash",
    "gemma-4-31b-it",
]

REGLA_LATERALIDAD = """REGLA GEOMÉTRICA DE LATERALIDAD (OBLIGATORIA):
- IZQUIERDA es siempre el lado del CONDUCTOR (volante) y DERECHA el lado del COPILOTO.
- Si ves un LATERAL y el MORRO apunta hacia la DERECHA de la foto -> estás viendo el LATERAL DERECHO (puerta_del_der, puerta_tras_der, aleta_del_der, aleta_tras_der, rueda_del_der, rueda_tras_der).
- Si ves un LATERAL y el MORRO apunta hacia la IZQUIERDA de la foto -> estás viendo el LATERAL IZQUIERDO (puerta_del_izq, puerta_tras_izq, aleta_del_izq, aleta_tras_izq, rueda_del_izq, rueda_tras_izq).
- Si ves el FRONTAL de frente -> el lado izquierdo del coche (conductor) queda a la DERECHA de la foto, y el derecho (copiloto) queda a la IZQUIERDA de la foto.
- Si ves la TRASERA de frente -> el lado izquierdo del coche queda a la IZQUIERDA de la foto, y el derecho queda a la DERECHA de la foto."""


def _normalizar_estado(estado: str | None) -> str:
    texto = (estado or "").strip().lower()
    if "confirmado" in texto and "pendiente" not in texto:
        return "Confirmado"
    return "Pendiente de verificar"


def _img_a_jpeg_bytes(img: Image.Image, quality: int = 90) -> bytes:
    buf = io.BytesIO()
    img.convert("RGB").save(buf, format="JPEG", quality=quality)
    return buf.getvalue()


def _extraer_json(texto: str) -> dict:
    limpio = re.sub(r"<think>.*?</think>", "", texto or "", flags=re.DOTALL).strip()
    limpio = re.sub(r"^```(?:json)?\s*", "", limpio)
    limpio = re.sub(r"\s*```$", "", limpio)
    inicio = limpio.find("{")
    fin = limpio.rfind("}")
    if inicio != -1 and fin != -1:
        limpio = limpio[inicio:fin + 1]
    data = json.loads(limpio)
    if isinstance(data, list):
        return data[0] if data and isinstance(data[0], dict) else {}
    return data if isinstance(data, dict) else {}


def _normalizar_box_2d(box) -> list[float] | None:
    """Valida [ymin, xmin, ymax, xmax] en escala 0..1000."""
    if not isinstance(box, (list, tuple)) or len(box) != 4:
        return None
    try:
        vals = [float(v) for v in box]
    except (TypeError, ValueError):
        return None
    if any(v != v for v in vals):  # NaN
        return None
    # Si el modelo devolvió fracciones 0..1, escalamos a 0..1000
    if max(vals) <= 1.0 and min(vals) >= 0.0:
        vals = [v * 1000.0 for v in vals]

    ymin, xmin, ymax, xmax = [max(0.0, min(1000.0, v)) for v in vals]
    if ymin > ymax:
        ymin, ymax = ymax, ymin
    if xmin > xmax:
        xmin, xmax = xmax, xmin

    # Evita cajas degeneradas o que cubren casi toda la foto por error
    if (ymax - ymin) < 2.0 and (xmax - xmin) < 2.0:
        ymin = max(0.0, ymin - 15.0)
        ymax = min(1000.0, ymax + 15.0)
        xmin = max(0.0, xmin - 15.0)
        xmax = min(1000.0, xmax + 15.0)
    if (ymax - ymin) > 850.0 and (xmax - xmin) > 850.0:
        return None
    return [ymin, xmin, ymax, xmax]


def _box_a_centro_pct(box: list[float] | None, zona_id: str | None = None) -> tuple[float, float]:
    if box is not None:
        ymin, xmin, ymax, xmax = box
        x_pct = max(4.0, min(96.0, ((xmin + xmax) / 2.0) / 10.0))
        y_pct = max(4.0, min(96.0, ((ymin + ymax) / 2.0) / 10.0))
        return x_pct, y_pct
    if zona_id in FALLBACK_ZONA:
        return FALLBACK_ZONA[zona_id]
    return (50.0, 50.0)


class _ClienteGemini:
    """Gestiona llamadas únicamente con Gemini (timeout corto y rotación rápida)."""

    def __init__(self):
        self.gemini_key = os.getenv("GEMINI_API_KEY", "").strip()
        if not self.gemini_key:
            raise ValueError("Falta GEMINI_API_KEY en .env")

        self.gemini_model = (
            os.getenv("GEMINI_VIDEO_MODEL")
            or os.getenv("GEMINI_MODEL")
            or "gemini-3.6-flash"
        ).strip()
        self.gemini_timeout = float(os.getenv("GEMINI_VIDEO_TIMEOUT_SEG", "22"))

        self._gemini_client = None
        self._orden_modelos = list(dict.fromkeys(
            [self.gemini_model] + GEMINI_MODELOS_RESERVA
        ))

    @property
    def descripcion(self) -> str:
        return f"Gemini ({self.gemini_model}, timeout={int(self.gemini_timeout)}s)"

    def _get_gemini(self):
        if self._gemini_client is None:
            from google import genai
            from google.genai import types

            self._gemini_client = genai.Client(
                api_key=self.gemini_key,
                http_options=types.HttpOptions(
                    timeout=int(self.gemini_timeout * 1000),
                    retry_options=types.HttpRetryOptions(attempts=1),
                ),
            )
        return self._gemini_client

    def llamar(
        self,
        prompt: str,
        imagenes: list[Image.Image | tuple[str, Image.Image]] | None = None,
        max_tokens: int = 2048,
        temperature: float = 0.15,
    ) -> dict:
        from google.genai import errors, types

        contenido: list = []
        if imagenes:
            for item in imagenes:
                if isinstance(item, tuple):
                    etiqueta, img = item
                    contenido.append(etiqueta)
                else:
                    img = item
                contenido.append(
                    types.Part.from_bytes(
                        data=_img_a_jpeg_bytes(img),
                        mime_type="image/jpeg",
                    )
                )
        contenido.append(prompt)

        ultimo_error = None
        for nombre_modelo in list(self._orden_modelos):
            inicio = time.monotonic()
            es_gemma = "gemma" in nombre_modelo.lower()
            cfg_kwargs = {
                "temperature": temperature,
                "max_output_tokens": max(max_tokens, 2048),
            }
            if not es_gemma:
                cfg_kwargs["response_mime_type"] = "application/json"
            config = types.GenerateContentConfig(**cfg_kwargs)

            try:
                resp = self._get_gemini().models.generate_content(
                    model=nombre_modelo,
                    contents=contenido,
                    config=config,
                )
                texto = (resp.text or "").strip()
                if not texto:
                    raise RuntimeError("Respuesta vacía de Gemini")
                if nombre_modelo in self._orden_modelos:
                    self._orden_modelos.remove(nombre_modelo)
                    self._orden_modelos.insert(0, nombre_modelo)
                return _extraer_json(texto)
            except errors.ClientError as e:
                ultimo_error = e
                codigo = getattr(e, "code", None)
                if codigo in (401, 403):
                    raise
                if codigo == 404:
                    print(f"   [Gemini] {nombre_modelo} no disponible (404), descartado.", flush=True)
                    if nombre_modelo in self._orden_modelos:
                        self._orden_modelos.remove(nombre_modelo)
                    continue
                print(
                    f"   [Gemini] {nombre_modelo} falló ({codigo}) en {time.monotonic() - inicio:.1f}s, cambio...",
                    flush=True,
                )
                if nombre_modelo in self._orden_modelos:
                    self._orden_modelos.remove(nombre_modelo)
                    self._orden_modelos.append(nombre_modelo)
            except Exception as e:
                ultimo_error = e
                print(
                    f"   [Gemini] {nombre_modelo} lento/saturado ({time.monotonic() - inicio:.1f}s), cambio...",
                    flush=True,
                )
                if nombre_modelo in self._orden_modelos:
                    self._orden_modelos.remove(nombre_modelo)
                    self._orden_modelos.append(nombre_modelo)

        raise ultimo_error or RuntimeError("Fallaron todos los modelos de Gemini")


def extraer_keyframes_nitidos(video_path: str, max_frames: int = 10) -> list[tuple[float, Image.Image]]:
    cap = cv2.VideoCapture(video_path)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    total_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    if total_frames <= 0:
        cap.release()
        raise RuntimeError(f"No se pudo abrir o leer el vídeo: {video_path}")

    duracion = total_frames / fps
    num_bloques = min(max_frames, max(8, round(duracion / 1.8)))
    frames_por_bloque = max(1, total_frames // num_bloques)
    step_eval = max(1, frames_por_bloque // 8)

    keyframes = []
    for b in range(num_bloques):
        start_f = b * frames_por_bloque
        end_f = min(total_frames - 1, (b + 1) * frames_por_bloque - 1)
        mejor_frame, mejor_score, mejor_sec = None, -1.0, start_f / fps

        for f_idx in range(start_f, end_f + 1, step_eval):
            cap.set(cv2.CAP_PROP_POS_FRAMES, f_idx)
            ok, frame = cap.read()
            if not ok or frame is None:
                continue
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            score = cv2.Laplacian(gray, cv2.CV_64F).var()
            if score > mejor_score:
                mejor_score = score
                mejor_frame = frame
                mejor_sec = f_idx / fps

        if mejor_frame is not None:
            rgb = cv2.cvtColor(mejor_frame, cv2.COLOR_BGR2RGB)
            keyframes.append((round(mejor_sec, 1), Image.fromarray(rgb)))

    cap.release()
    return keyframes


def _cargar_fuente(size: int):
    try:
        return ImageFont.load_default(size=max(12, int(size)))
    except TypeError:
        return ImageFont.load_default()


def _mejorar_iluminacion(img: Image.Image) -> Image.Image:
    brillo_medio = ImageStat.Stat(img.convert("L")).mean[0]
    if brillo_medio >= 95:
        return img
    factor_brillo = min(1.75, max(1.15, 110.0 / max(brillo_medio, 25.0)))
    out = ImageEnhance.Brightness(img).enhance(factor_brillo)
    out = ImageEnhance.Contrast(out).enhance(1.12)
    return out


def _preparar_frame_limpio(img: Image.Image, max_lado: int = 1280) -> Image.Image:
    """Foto limpia y realzada (sin rejillas ni letras tapando la pintura)."""
    out = _mejorar_iluminacion(img).convert("RGB")
    out.thumbnail((max_lado, max_lado), Image.Resampling.LANCZOS)
    out = ImageEnhance.Contrast(out).enhance(1.08)
    out = ImageEnhance.Sharpness(out).enhance(1.25)
    return out


def _preparar_zoom_limpio(
    frame: Image.Image,
    box_init: list[float] | None,
    zona_id: str | None = None,
) -> tuple[Image.Image, tuple[int, int, int, int]]:
    """Recorta alrededor del daño inicial a resolución original (sin rejilla) para afinar box_2d."""
    w, h = frame.size
    cx_pct, cy_pct = _box_a_centro_pct(box_init, zona_id=zona_id)

    if box_init is not None:
        ymin, xmin, ymax, xmax = box_init
        bw_px = ((xmax - xmin) / 1000.0) * w
        bh_px = ((ymax - ymin) / 1000.0) * h
        crop_w = int(max(w * 0.48, bw_px * 2.4, 340))
        crop_h = int(max(h * 0.48, bh_px * 2.4, 340))
    else:
        crop_w = int(max(w * 0.55, 360))
        crop_h = int(max(h * 0.55, 360))

    crop_w = min(w, crop_w)
    crop_h = min(h, crop_h)

    cx = int((cx_pct / 100.0) * w)
    cy = int((cy_pct / 100.0) * h)

    left = max(0, min(w - crop_w, cx - crop_w // 2))
    top = max(0, min(h - crop_h, cy - crop_h // 2))

    recorte = frame.crop((left, top, left + crop_w, top + crop_h))
    recorte_ia = _preparar_frame_limpio(recorte, max_lado=1024)
    return recorte_ia, (left, top, crop_w, crop_h)


def extraer_frame_alta_res(video_path: str, target_sec: float, ventana_seg: float = 0.25) -> Image.Image:
    cap = cv2.VideoCapture(video_path)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    total_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    duracion = total_frames / fps if total_frames > 0 else 1.0

    sec_seguro = min(max(0.0, float(target_sec)), max(0.0, duracion - 0.1))
    start_f = max(0, int((sec_seguro - ventana_seg) * fps))
    end_f = min(max(0, total_frames - 1), int((sec_seguro + ventana_seg) * fps))
    step = max(1, (end_f - start_f) // 6)

    best_frame, best_score = None, -1.0
    for f_idx in range(start_f, end_f + 1, step):
        cap.set(cv2.CAP_PROP_POS_FRAMES, f_idx)
        ok, frame = cap.read()
        if not ok or frame is None:
            continue
        gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        score = cv2.Laplacian(gray, cv2.CV_64F).var()
        if score > best_score:
            best_score = score
            best_frame = frame

    if best_frame is None:
        cap.set(cv2.CAP_PROP_POS_FRAMES, 0)
        _, best_frame = cap.read()
    cap.release()
    return Image.fromarray(cv2.cvtColor(best_frame, cv2.COLOR_BGR2RGB))


def _obtener_frame_exacto(
    keyframes: list[tuple[float, Image.Image]],
    video_path: str,
    target_sec: float,
) -> Image.Image:
    if keyframes:
        sec_cercano, img_cercana = min(keyframes, key=lambda item: abs(item[0] - target_sec))
        if abs(sec_cercano - target_sec) <= 0.25:
            return img_cercana.copy()
    return extraer_frame_alta_res(video_path, target_sec)


def _poner_insignia(
    img: Image.Image,
    numero: int,
    x_pct: float = 50.0,
    y_pct: float = 50.0,
    box_full: list[float] | None = None,
) -> Image.Image:
    base = img.convert("RGBA")
    w, h = base.size
    lado_menor = min(w, h)

    s = 2  # Supersampling 2x para bordes suaves
    capa = Image.new("RGBA", (w * s, h * s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(capa)

    cx = int((x_pct / 100.0) * w * s)
    cy = int((y_pct / 100.0) * h * s)

    r_base = max(24, lado_menor // 16)
    if box_full is not None:
        ymin, xmin, ymax, xmax = box_full
        bw = ((xmax - xmin) / 1000.0) * w
        bh = ((ymax - ymin) / 1000.0) * h
        r_box = int(max(bw, bh) * 0.62)
        r_base = max(max(22, lado_menor // 18), min(lado_menor // 9, r_box))

    r = r_base * s
    grosor = max(4, r_base // 8) * s

    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(225, 30, 30, 26))
    draw.ellipse(
        [cx - r - 2, cy - r - 2, cx + r + 2, cy + r + 2],
        outline=(15, 15, 15, 160),
        width=grosor + 4,
    )
    draw.ellipse(
        [cx - r, cy - r, cx + r, cy + r],
        outline=(230, 35, 35, 245),
        width=grosor,
    )

    r_num = max(13, min(26, r_base // 2)) * s
    offset = int(r * 0.92)
    nx = max(r_num + 8 * s, min(w * s - r_num - 8 * s, cx + offset))
    ny = max(r_num + 8 * s, min(h * s - r_num - 8 * s, cy - offset))

    draw.ellipse(
        [nx - r_num, ny - r_num, nx + r_num, ny + r_num],
        fill=(220, 30, 30, 255),
        outline=(255, 255, 255, 255),
        width=max(2, (r_num // s) // 6) * s,
    )

    font = _cargar_fuente(int((r_num // s) * 1.15) * s)
    draw.text((nx, ny), str(numero), fill=(255, 255, 255, 255), anchor="mm", font=font)

    capa_suave = capa.resize((w, h), Image.Resampling.LANCZOS)
    return Image.alpha_composite(base, capa_suave).convert("RGB")


def generar_evidencia(
    frame: Image.Image,
    numero: int,
    out_dir: Path,
    x_pct: float = 50.0,
    y_pct: float = 50.0,
    box_full: list[float] | None = None,
) -> Path:
    img_limpia = _mejorar_iluminacion(frame)
    img_final = _poner_insignia(
        img_limpia,
        numero,
        x_pct=x_pct,
        y_pct=y_pct,
        box_full=box_full,
    )
    path_evidencia = out_dir / f"dano_{numero}.jpg"
    img_final.save(path_evidencia, quality=92)
    return path_evidencia


def _verificar_y_afinar_dano(
    ia: _ClienteGemini,
    frame: Image.Image,
    sec: float,
    dano: dict,
) -> dict | None:
    zona_id_ini = dano.get("zona_id", "capo")
    box_init = _normalizar_box_2d(dano.get("box_2d"))

    img_zoom, (left, top, crop_w, crop_h) = _preparar_zoom_limpio(
        frame, box_init, zona_id=zona_id_ini
    )

    prompt_verif = f"""Eres el jefe de peritos de recepción de un taller verificando con ZOOM un posible desperfecto detectado en t={sec}s.
Esta imagen es un recorte ampliado centrado alrededor de la marca detectada.

{REGLA_LATERALIDAD}

DESPERFECTO PROPUESTO:
- zona_id: {zona_id_ini}
- zona_texto: {dano.get("zona_texto", "")}
- descripcion: {dano.get("descripcion", "")}
- estado inicial: {dano.get("estado", "Pendiente de verificar")}

CRITERIO DE VERIFICACIÓN EQUILIBRADO:
1. Pon "mantener": false ÚNICAMENTE si en este recorte ampliado ves con claridad que NO hay daño real porque es un falso positivo evidente: reflejo de una luz/columna/techo, faro LED sano, logotipo, maneta, sensor de aparcamiento redondo de fábrica, junta normal entre paneles, sombra o algo en el suelo/hueco de rueda.
2. Pon "mantener": true si aprecias un desperfecto o una marca real localizada en la chapa/pieza (NO lo descartes solo por ser pequeño):
   - Usa "Confirmado" si el daño (raya, rozadura, desconchón, abolladura o rotura) se ve claramente.
   - Usa "Pendiente de verificar" si se aprecia una pequeña marca, picotazo o roce sutil en la pintura que conviene que el operario revise en persona.
3. LOCALIZACIÓN PRECISA (box_2d): devuelve [ymin, xmin, ymax, xmax] normalizado de 0 a 1000 en ESTE recorte, ajustado directamente sobre la marca en la carrocería (nunca sobre el neumático negro ni el hueco de la rueda, salvo que el daño sea explícitamente en una llanta o faro).

Devuelve ÚNICAMENTE un JSON válido:
{{
  "mantener": true,
  "motivo": "breve razón de por qué se mantiene o descarta",
  "zona_id": "una de: {', '.join(ZONAS_VALIDAS)}",
  "zona_texto": "Nombre claro de la zona",
  "descripcion": "Forma, tamaño aproximado y posición exacta en la pieza",
  "estado": "Confirmado o Pendiente de verificar",
  "box_2d": [ymin, xmin, ymax, xmax]
}}"""

    res = ia.llamar(prompt_verif, [img_zoom], max_tokens=800, temperature=0.1)
    if not res.get("mantener", True):
        return {"_descartado": True, "motivo": res.get("motivo", "falso positivo")}

    box_zoom = _normalizar_box_2d(res.get("box_2d"))
    w, h = frame.size

    if box_zoom is not None:
        zymin, zxmin, zymax, zxmax = box_zoom
        f_ymin = ((top + (zymin / 1000.0) * crop_h) / float(h)) * 1000.0
        f_xmin = ((left + (zxmin / 1000.0) * crop_w) / float(w)) * 1000.0
        f_ymax = ((top + (zymax / 1000.0) * crop_h) / float(h)) * 1000.0
        f_xmax = ((left + (zxmax / 1000.0) * crop_w) / float(w)) * 1000.0
        box_full = _normalizar_box_2d([f_ymin, f_xmin, f_ymax, f_xmax])
    else:
        box_full = box_init

    x_pct, y_pct = _box_a_centro_pct(box_full, zona_id=res.get("zona_id", zona_id_ini))
    res["box_full"] = box_full
    res["x_pct"] = x_pct
    res["y_pct"] = y_pct
    res["estado"] = _normalizar_estado(res.get("estado", dano.get("estado")))
    return res


def _redactar_resumen_final(
    ia: _ClienteGemini,
    vehiculo: dict,
    desperfectos: list[dict],
) -> str:
    if not desperfectos:
        return (
            f"Inspección del {vehiculo.get('marca_modelo', 'vehículo')} "
            f"({vehiculo.get('matricula', 'matrícula no legible')}) completada. "
            "No se han detectado desperfectos relevantes en las zonas visibles de la carrocería."
        )

    resumen_danos = [
        {"zona": d["zona_texto"], "estado": d["estado"], "descripcion": d["descripcion"]}
        for d in desperfectos
    ]
    prompt = f"""Redacta un resumen profesional de peritación de 2-3 frases en español para este vehículo, diferenciando con exactitud qué daños están confirmados y cuáles quedan pendientes de verificar según la lista.

Vehículo: {json.dumps(vehiculo, ensure_ascii=False)}
Desperfectos finales: {json.dumps(resumen_danos, ensure_ascii=False)}

Devuelve ÚNICAMENTE un JSON válido:
{{"resumen": "texto"}}"""
    res = ia.llamar(prompt, imagenes=None, max_tokens=400, temperature=0.1)
    return res.get("resumen", "")


def analizar_video_360(video_path: str, out_dir: str) -> dict:
    ia = _ClienteGemini()
    out_path = Path(out_dir)
    out_path.mkdir(parents=True, exist_ok=True)

    for viejo in out_path.glob("dano_*.jpg"):
        viejo.unlink(missing_ok=True)

    print(f"[1/5] Extrayendo fotogramas nítidos de {video_path}...", flush=True)
    keyframes = extraer_keyframes_nitidos(video_path, max_frames=10)
    print(f"   -> {len(keyframes)} fotogramas listos (lotes de 2).", flush=True)

    path_portada = out_path / "portada.jpg"
    _mejorar_iluminacion(keyframes[0][1]).save(path_portada, quality=88)

    print(f"[2/5] Inspeccionando fotogramas limpios en lotes de 2 con {ia.descripcion}...", flush=True)
    lotes = [keyframes[i:i + 2] for i in range(0, len(keyframes), 2)]
    detecciones_parciales = []
    metadatos_parciales = []
    vistas_limpias_global = set()

    for idx_lote, lote in enumerate(lotes, start=1):
        tiempos_lote = [sec for sec, _ in lote]
        tiempos_txt = ", ".join(f"t={sec}s" for sec in tiempos_lote)
        print(f"   -> Lote {idx_lote}/{len(lotes)} ({tiempos_txt})...", flush=True)

        imgs_lote = [
            (f"FOTOGRAMA t={sec}s:", _preparar_frame_limpio(img, max_lado=1280))
            for sec, img in lote
        ]

        prompt_lote = f"""Eres un perito de recepción de un taller revisando {len(lote)} fotogramas de un vídeo 360° ({tiempos_txt}).
Tu trabajo es inspeccionar con atención cada pieza visible (paragolpes, aletas, puertas, estribos, capó, portón, retrovisores, llantas y faros) para que el mecánico no pase por alto daños reales.

{REGLA_LATERALIDAD}

QUÉ DEBES REPORTAR:
- "Confirmado": daños claramente visibles en la pintura o estructura (rayas, rozaduras, desconchones, picotazos evidentes, abolladuras, piezas rotas/agrietadas o llantas rascadas).
- "Pendiente de verificar": marcas pequeñas o localizadas en la chapa que merecen revisión del operario (pequeños picotazos en paragolpes/capó, rayas finas en puertas/aletas/manetas, roces leves en bajos o pasos de rueda). Luego pasaremos un zoom automático sobre cada una, así que NO omitas marcas reales pequeñas.

QUÉ NO ES UN DAÑO (ignóralo):
- Reflejos de luces del techo, columnas u otros coches sobre la chapa brillante.
- Juntas entre paneles, manetas, sensores de aparcamiento redondos, logotipos y molduras de serie.
- Faros LED encendidos y sanos, sombras suaves o cualquier cosa en el suelo.

LOCALIZACIÓN:
- Para cada desperfecto indica "timestamp_seg" (exactamente uno de: {tiempos_lote}) y su caja "box_2d": [ymin, xmin, ymax, xmax] normalizada de 0 a 1000 sobre ese fotograma, rodeando el daño en la carrocería.

Devuelve ÚNICAMENTE un JSON válido:
{{
  "vista": "ej: frontal, lateral_derecho, lateral_izquierdo, trasera",
  "matricula": "texto legible o '' si no se ve",
  "marca_modelo": "marca, modelo y acabado si se ve (ej: BMW X1 M Sport) o ''",
  "color": "color o ''",
  "condiciones": "iluminación / estado",
  "zonas_vistas_limpias": ["zona_id visibles claramente en estas fotos sin daños"],
  "desperfectos": [
    {{
      "zona_id": "una de: {', '.join(ZONAS_VALIDAS)}",
      "zona_texto": "Nombre claro de la zona",
      "descripcion": "Forma, tamaño aproximado y posición en la pieza",
      "estado": "Confirmado o Pendiente de verificar",
      "timestamp_seg": {tiempos_lote[0]},
      "box_2d": [ymin, xmin, ymax, xmax]
    }}
  ]
}}"""

        parcial = ia.llamar(prompt_lote, imgs_lote, max_tokens=1600, temperature=0.15)
        metadatos_parciales.append({
            "lote": idx_lote,
            "tiempos": tiempos_lote,
            "vista": parcial.get("vista", ""),
            "matricula": parcial.get("matricula", ""),
            "marca_modelo": parcial.get("marca_modelo", ""),
            "color": parcial.get("color", ""),
            "condiciones": parcial.get("condiciones", ""),
        })

        for z in parcial.get("zonas_vistas_limpias", []):
            if z in ZONAS_VALIDAS:
                vistas_limpias_global.add(z)

        hallazgos = parcial.get("desperfectos", [])
        if hallazgos:
            print(f"      + {len(hallazgos)} candidato(s) en lote {idx_lote}", flush=True)
        for d in hallazgos:
            d["estado"] = _normalizar_estado(d.get("estado"))
            try:
                ts_raw = float(str(d.get("timestamp_seg", tiempos_lote[0])).replace("s", "").strip())
            except (TypeError, ValueError):
                ts_raw = tiempos_lote[0]
            d["timestamp_seg"] = min(tiempos_lote, key=lambda t: abs(t - ts_raw))
            d["box_2d"] = _normalizar_box_2d(d.get("box_2d"))
            d["vista_frame"] = parcial.get("vista", "")
            detecciones_parciales.append(d)

        time.sleep(0.8)

    print(f"[3/5] Consolidando {len(detecciones_parciales)} detecciones brutas...", flush=True)
    prompt_merge = f"""Eres el coordinador de peritación de un taller. Unifica los metadatos y elimina ÚNICAMENTE duplicados de las detecciones recogidas en los {len(keyframes)} fotogramas.

DATOS PARCIALES RECOGIDOS:
{json.dumps({"metadatos": metadatos_parciales, "desperfectos_brutos": detecciones_parciales}, ensure_ascii=False)}

INSTRUCCIONES:
1. Unifica matrícula, marca/modelo (CONSERVA acabados como M Sport, AMG, GT, S-Line si aparecen), color y condiciones.
2. Fusiona en una sola entrada las detecciones que correspondan al MISMO daño visto en fotogramas cercanos, conservando el mejor timestamp_seg y su "box_2d" exacto sin modificarlo.
3. NO descartes daños por parecer pequeños: todos pasarán ahora por verificación visual con zoom. Conserva los daños distintos (tanto "Confirmado" como "Pendiente de verificar").
4. Revisa la coherencia de la lateralidad usando "vista_frame" y el recorrido 360°.
5. Asegúrate de que cada zona_id pertenece exactamente a: {', '.join(ZONAS_VALIDAS)}.
6. Redacta un "resumen" profesional de 2-3 frases en español.

Devuelve ÚNICAMENTE un JSON válido:
{{
  "matricula": "texto o 'No legible'",
  "marca_modelo": "texto",
  "color": "texto",
  "condiciones": "texto",
  "resumen": "texto",
  "desperfectos": [
    {{
      "zona_id": "...",
      "zona_texto": "...",
      "descripcion": "...",
      "estado": "Confirmado o Pendiente de verificar",
      "timestamp_seg": 12.5,
      "box_2d": [ymin, xmin, ymax, xmax]
    }}
  ]
}}"""

    informe = ia.llamar(prompt_merge, imagenes=None, max_tokens=2048, temperature=0.1)
    candidatos = informe.get("desperfectos", [])

    print(f"[4/5] Verificando con ZOOM limpio {len(candidatos)} candidato(s)...", flush=True)
    desperfectos_finales = []
    zonas_con_dano = set()
    hubo_cambios_estado = False

    for idx_c, dano in enumerate(candidatos, start=1):
        try:
            ts = float(str(dano.get("timestamp_seg", keyframes[0][0])).replace("s", "").strip())
        except (TypeError, ValueError):
            ts = keyframes[0][0]

        frame = _obtener_frame_exacto(keyframes, video_path, ts)
        try:
            verificado = _verificar_y_afinar_dano(ia, frame, ts, dano)
        except Exception as err:
            print(
                f"   [Aviso] Sin verificación zoom en candidato {idx_c} ({str(err)[:60]}), uso datos iniciales.",
                flush=True,
            )
            verificado = dano
        time.sleep(0.7)

        if verificado is None or verificado.get("_descartado"):
            motivo = (verificado or {}).get("motivo", "falso positivo")
            print(
                f"   -> Candidato {idx_c} descartado ({dano.get('zona_texto', '')} en t={ts}s): {motivo}",
                flush=True,
            )
            hubo_cambios_estado = True
            continue

        num_final = len(desperfectos_finales) + 1
        zona_id = verificado.get("zona_id", dano.get("zona_id", "capo"))
        if zona_id not in ZONAS_VALIDAS:
            zona_id = "capo"
        zona_texto = verificado.get("zona_texto") or ZONAS_NOMBRES[zona_id]
        desc = verificado.get("descripcion") or dano.get("descripcion", "")
        estado = _normalizar_estado(verificado.get("estado", dano.get("estado")))
        if estado != _normalizar_estado(dano.get("estado")):
            hubo_cambios_estado = True

        box_full = verificado.get("box_full") or _normalizar_box_2d(dano.get("box_2d"))
        x_pct = verificado.get("x_pct")
        y_pct = verificado.get("y_pct")
        if x_pct is None or y_pct is None:
            x_pct, y_pct = _box_a_centro_pct(box_full, zona_id=zona_id)

        print(
            f"   -> Daño #{num_final}: {zona_texto} [{estado}] "
            f"(t={ts}s, pos={x_pct:.1f}%,{y_pct:.1f}%)",
            flush=True,
        )

        p_evidencia = generar_evidencia(
            frame,
            num_final,
            out_path,
            x_pct=x_pct,
            y_pct=y_pct,
            box_full=box_full,
        )

        zonas_con_dano.add(zona_id)
        desperfectos_finales.append({
            "id": num_final,
            "zona_id": zona_id,
            "zona_texto": zona_texto,
            "descripcion": desc,
            "estado": estado,
            "timestamp_seg": ts,
            "img_general_path": str(p_evidencia),
            "img_ampliacion_path": str(p_evidencia),
        })

    vehiculo_info = {
        "matricula": informe.get("matricula", "No legible"),
        "marca_modelo": informe.get("marca_modelo", "Desconocido"),
        "color": informe.get("color", "Desconocido"),
        "condiciones": informe.get("condiciones", "Inspección estándar"),
        "portada_path": str(path_portada),
    }

    resumen_final = informe.get("resumen", "")
    if hubo_cambios_estado or len(desperfectos_finales) != len(candidatos) or not resumen_final:
        try:
            resumen_final = _redactar_resumen_final(ia, vehiculo_info, desperfectos_finales)
        except Exception:
            resumen_final = informe.get("resumen", "")

    zonas_limpias = [
        ZONAS_NOMBRES[z]
        for z in ZONAS_VALIDAS
        if z in vistas_limpias_global and z not in zonas_con_dano
    ]

    print(f"[5/5] Análisis completado: {len(desperfectos_finales)} desperfecto(s) detectado(s).", flush=True)
    return {
        "vehiculo": vehiculo_info,
        "resumen": resumen_final,
        "zonas_sin_danos": zonas_limpias,
        "desperfectos": desperfectos_finales,
    }


if __name__ == "__main__":
    video = sys.argv[1] if len(sys.argv) > 1 else "videos/sergi.mp4"
    nombre = Path(video).stem
    carpeta_salida = f"output/test_{nombre}"

    resultado = analizar_video_360(video, carpeta_salida)
    out_json = Path(carpeta_salida) / "resultado.json"
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(resultado, f, indent=2, ensure_ascii=False)
    print(f"Guardado en {out_json}")
    print(json.dumps(resultado, indent=2, ensure_ascii=False))