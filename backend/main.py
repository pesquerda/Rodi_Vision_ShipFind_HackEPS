import json
import os
import shutil
import time
import uuid
from pathlib import Path

from dotenv import load_dotenv
from fastapi import FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

import nivel1
import nivel2
import nivel3
from pipeline import analizar_video_360

# Cargar variables de entorno para pipeline.py, nivel2.py y nivel3.py
load_dotenv()
nivel2.cargar_env()

Path("output").mkdir(exist_ok=True)
Path("tmp").mkdir(exist_ok=True)

app = FastAPI(title="Rodi 360 - API Unificada (Niveles 1, 2, 3 y 5)")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.mount("/output", StaticFiles(directory="output"), name="output")


class TextoNeumaticoIn(BaseModel):
    texto: str


class PuntosProfundidadIn(BaseModel):
    arriba: list[float] = Field(..., min_length=2, max_length=2)
    izquierda: list[float] = Field(..., min_length=2, max_length=2)
    derecha: list[float] = Field(..., min_length=2, max_length=2)
    moneda: str = "1"


def _anadir_urls(resultado: dict, request: Request) -> dict:
    base = str(request.base_url).rstrip("/")

    portada = resultado.get("vehiculo", {}).get("portada_path", "")
    if portada:
        ruta_portada = portada.replace("\\", "/").lstrip("/")
        resultado["vehiculo"]["portada_url"] = f"{base}/{ruta_portada}"

    for d in resultado.get("desperfectos", []):
        gen = d.get("img_general_path", "")
        zoom = d.get("img_ampliacion_path", "")
        if gen:
            ruta_gen = gen.replace("\\", "/").lstrip("/")
            d["img_general_url"] = f"{base}/{ruta_gen}"
        if zoom:
            ruta_zoom = zoom.replace("\\", "/").lstrip("/")
            d["img_ampliacion_url"] = f"{base}/{ruta_zoom}"

    return resultado


def _procesar_texto_neumatico(texto: str) -> dict:
    texto_corregido = nivel2.corregir_confusiones(texto)
    datos = nivel1.decodificar(texto_corregido)
    avisos = nivel2.validar(datos)
    return {
        "texto_entrada": texto,
        "texto_corregido": texto_corregido,
        **datos,
        "avisos": avisos,
    }


def _procesar_fotos_neumaticos(
    fotos: list[UploadFile],
    juntar_fotos: bool = True,
) -> list[dict]:
    fotos_validas = [f for f in fotos if f and f.filename]
    if not fotos_validas:
        return []

    lectores = nivel2.lectores_disponibles()
    if not lectores:
        raise RuntimeError("Falta GEMINI_API_KEY en el archivo .env")

    carpeta_tmp = Path("tmp") / f"neumaticos_{uuid.uuid4().hex[:8]}"
    carpeta_tmp.mkdir(parents=True, exist_ok=True)
    rutas_guardadas: list[Path] = []

    try:
        for idx, foto in enumerate(fotos_validas, start=1):
            ext = Path(foto.filename).suffix.lower() or ".jpg"
            destino = carpeta_tmp / f"foto_{idx}{ext}"
            with open(destino, "wb") as buffer:
                shutil.copyfileobj(foto.file, buffer)
            rutas_guardadas.append(destino)

        print(
            f"[Nivel 2] Analizando {len(rutas_guardadas)} foto(s) "
            f"(juntar_fotos={juntar_fotos}): {[r.name for r in rutas_guardadas]}",
            flush=True,
        )

        grupos = [rutas_guardadas] if juntar_fotos else [[r] for r in rutas_guardadas]
        resultados = []
        for idx_g, grupo in enumerate(grupos):
            if idx_g > 0:
                time.sleep(1.5)
            try:
                resultados.append(nivel2.analizar(grupo, lectores))
            except Exception as err:
                print(f"[ERROR Nivel 2] {err}", flush=True)
                resultados.append({
                    "archivos": [r.name for r in grupo],
                    "error": str(err),
                })
        return resultados
    finally:
        shutil.rmtree(carpeta_tmp, ignore_errors=True)


def _parsear_puntos_form(puntos_str: str | None) -> dict[str, tuple[float, float]] | None:
    """Acepta JSON '{"arriba":[x,y],"izquierda":[x,y],"derecha":[x,y]}' o 'x,y x,y x,y'."""
    if not puntos_str or not puntos_str.strip():
        return None

    texto = puntos_str.strip()
    if texto.startswith("{"):
        try:
            data = json.loads(texto)
            return {
                k: (float(data[k][0]), float(data[k][1]))
                for k in ("arriba", "izquierda", "derecha")
            }
        except Exception as exc:
            raise ValueError(
                'JSON de puntos inválido. Esperado: {"arriba":[x,y],"izquierda":[x,y],"derecha":[x,y]}'
            ) from exc

    partes = texto.split()
    if len(partes) != 3:
        raise ValueError("Formato de puntos inválido. Usa: 'x1,y1 x2,y2 x3,y3' (arriba, izquierda, derecha)")
    try:
        pares = [tuple(map(float, p.split(","))) for p in partes]
        if any(len(p) != 2 for p in pares):
            raise ValueError()
        return dict(zip(("arriba", "izquierda", "derecha"), pares))
    except Exception as exc:
        raise ValueError("Formato de puntos inválido. Usa: 'x1,y1 x2,y2 x3,y3'") from exc


def _procesar_profundidad_neumatico(
    fotos: list[UploadFile],
    moneda: str = "1",
    puntos_str: str | None = None,
) -> dict:
    moneda_limpia = (moneda or "1").strip()
    if moneda_limpia not in nivel3.MONEDAS_MM:
        validas = ", ".join(nivel3.MONEDAS_MM.keys())
        raise ValueError(f"Moneda no válida '{moneda_limpia}'. Usa una de: {validas}")

    puntos = _parsear_puntos_form(puntos_str)
    fotos_validas = [f for f in fotos if f and f.filename]
    if not fotos_validas:
        raise ValueError("No se ha enviado ninguna foto válida para medir la profundidad.")
    if puntos and len(fotos_validas) > 1:
        raise ValueError("El modo manual con 'puntos' solo admite una única foto.")
    if not puntos and not os.environ.get("GEMINI_API_KEY"):
        raise RuntimeError("Falta GEMINI_API_KEY en el archivo .env")

    carpeta_tmp = Path("tmp") / f"profundidad_{uuid.uuid4().hex[:8]}"
    carpeta_tmp.mkdir(parents=True, exist_ok=True)
    rutas_guardadas: list[str] = []

    try:
        for idx, foto in enumerate(fotos_validas, start=1):
            ext = Path(foto.filename).suffix.lower() or ".jpg"
            destino = carpeta_tmp / f"central_{idx}{ext}"
            with open(destino, "wb") as buffer:
                shutil.copyfileobj(foto.file, buffer)
            rutas_guardadas.append(str(destino))

        print(
            f"[Nivel 3] Midiendo profundidad central ({len(rutas_guardadas)} foto(s), "
            f"moneda={moneda_limpia}€, manual={bool(puntos)})",
            flush=True,
        )

        return nivel3.medir_neumatico(
            rutas_guardadas,
            nivel3.MONEDAS_MM[moneda_limpia],
            puntos=puntos,
        )
    finally:
        shutil.rmtree(carpeta_tmp, ignore_errors=True)


@app.get("/health")
def health():
    lectores = [nombre for nombre, _ in nivel2.lectores_disponibles()]
    return {
        "status": "ok",
        "niveles_activos": ["nivel1", "nivel2", "nivel3", "nivel5"],
        "lectores_nivel2": lectores,
        "monedas_nivel3": list(nivel3.MONEDAS_MM.keys()),
    }


@app.get("/mock/{nombre}")
def obtener_mock(nombre: str, request: Request):
    """Devuelve un análisis ya guardado (ej: /mock/jordi o /mock/sergi) sin gastar cuota."""
    json_path = Path(f"output/test_{nombre}/resultado.json")
    if not json_path.exists():
        raise HTTPException(status_code=404, detail=f"No existe {json_path}")
    with open(json_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    return _anadir_urls(data, request)


@app.post("/nivel1/decodificar")
def decodificar_neumatico(body: TextoNeumaticoIn):
    """Nivel 1: decodifica y valida los datos de un neumático a partir de texto."""
    return _procesar_texto_neumatico(body.texto)


@app.post("/nivel2/neumatico")
def analizar_neumatico(
    fotos: list[UploadFile] = File(...),
    juntar_fotos: bool = Form(default=True),
):
    """Nivel 2: devuelve siempre {"neumaticos": [...]} para el cliente Flutter."""
    try:
        resultados = _procesar_fotos_neumaticos(fotos, juntar_fotos=juntar_fotos)
        if not resultados:
            raise HTTPException(status_code=400, detail="No se ha enviado ninguna foto válida.")

        if all("error" in r for r in resultados):
            detalle = "; ".join(r["error"] for r in resultados)
            raise HTTPException(status_code=502, detail=f"Error en análisis de neumáticos: {detalle}")

        return {"neumaticos": resultados}
    except HTTPException:
        raise
    except Exception as e:
        print(f"[ERROR Nivel 2] {e}", flush=True)
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/nivel3/profundidad")
def medir_profundidad(
    fotos: list[UploadFile] = File(...),
    moneda: str = Form(default="1"),
    puntos: str | None = Form(default=None),
):
    """Nivel 3: mide la profundidad central del dibujo con moneda (automático o manual con 3 puntos)."""
    try:
        return _procesar_profundidad_neumatico(
            fotos=fotos,
            moneda=moneda,
            puntos_str=puntos,
        )
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:
        print(f"[ERROR Nivel 3] {e}", flush=True)
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/nivel3/puntos")
def medir_profundidad_por_puntos(body: PuntosProfundidadIn):
    """Nivel 3 (modo manual rápido): calcula profundidad central desde 3 puntos (x,y) sin subir foto."""
    moneda_limpia = (body.moneda or "1").strip()
    if moneda_limpia not in nivel3.MONEDAS_MM:
        validas = ", ".join(nivel3.MONEDAS_MM.keys())
        raise HTTPException(status_code=400, detail=f"Moneda no válida '{moneda_limpia}'. Usa una de: {validas}")

    diametro_mm = nivel3.MONEDAS_MM[moneda_limpia]
    try:
        bruta = nivel3.profundidad_desde_puntos(
            tuple(body.arriba),
            tuple(body.izquierda),
            tuple(body.derecha),
            diametro_mm,
        )
        profundidad_mm, avisos = nivel3.comprobar(bruta, diametro_mm)
        return {
            "profundidad_mm": profundidad_mm,
            "estado": nivel3.estado(profundidad_mm),
            "metodo": "manual",
            "moneda_diametro_mm": diametro_mm,
            "puntos_px": {
                "arriba": [round(body.arriba[0]), round(body.arriba[1])],
                "izquierda": [round(body.izquierda[0]), round(body.izquierda[1])],
                "derecha": [round(body.derecha[0]), round(body.derecha[1])],
            },
            "avisos": avisos,
        }
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


@app.post("/analizar")
def analizar_video(request: Request, video: UploadFile = File(...)):
    """Nivel 5: recibe un vídeo 360° desde Flutter, ejecuta pipeline.py y devuelve el JSON con URLs."""
    job_id = uuid.uuid4().hex[:8]
    ext = Path(video.filename or "video.mp4").suffix or ".mp4"
    tmp_video = Path("tmp") / f"{job_id}{ext}"
    out_dir = Path("output") / f"inspeccion_{job_id}"

    try:
        with open(tmp_video, "wb") as buffer:
            shutil.copyfileobj(video.file, buffer)

        resultado = analizar_video_360(str(tmp_video), str(out_dir))
        resultado = _anadir_urls(resultado, request)

        with open(out_dir / "resultado.json", "w", encoding="utf-8") as f:
            json.dump(resultado, f, indent=2, ensure_ascii=False)

        return resultado
    except Exception as e:
        print(f"[ERROR Nivel 5] {e}", flush=True)
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        if tmp_video.exists():
            tmp_video.unlink()


@app.post("/inspeccion-completa")
def inspeccion_completa(
    request: Request,
    video: UploadFile = File(...),
    fotos_neumaticos: list[UploadFile] | None = File(default=None),
    juntar_fotos: bool = Form(default=True),
    texto_neumatico: str | None = Form(default=None),
    fotos_profundidad: list[UploadFile] | None = File(default=None),
    moneda: str = Form(default="1"),
):
    """Ejecuta todo a la vez: Nivel 5 (vídeo 360°) + Nivel 2 (flanco) + Nivel 3 (profundidad central) + Nivel 1 (texto)."""
    job_id = uuid.uuid4().hex[:8]
    ext = Path(video.filename or "video.mp4").suffix or ".mp4"
    tmp_video = Path("tmp") / f"{job_id}{ext}"
    out_dir = Path("output") / f"inspeccion_{job_id}"

    try:
        with open(tmp_video, "wb") as buffer:
            shutil.copyfileobj(video.file, buffer)

        # 1. Nivel 5: vídeo 360°
        resultado_carroceria = analizar_video_360(str(tmp_video), str(out_dir))
        resultado_carroceria = _anadir_urls(resultado_carroceria, request)

        # 2. Nivel 2: fotos de flanco de neumáticos (si se han enviado)
        resultados_neumaticos = []
        if fotos_neumaticos:
            time.sleep(1.5)
            try:
                resultados_neumaticos = _procesar_fotos_neumaticos(
                    fotos_neumaticos,
                    juntar_fotos=juntar_fotos,
                )
            except Exception as err:
                print(f"[ERROR Nivel 2] {err}", flush=True)
                resultados_neumaticos = [{"error": str(err)}]

        # 3. Nivel 3: foto(s) de profundidad central con moneda (si se han enviado)
        resultado_profundidad = None
        if fotos_profundidad:
            time.sleep(1.5)
            try:
                resultado_profundidad = _procesar_profundidad_neumatico(
                    fotos=fotos_profundidad,
                    moneda=moneda,
                )
            except Exception as err:
                print(f"[ERROR Nivel 3] {err}", flush=True)
                resultado_profundidad = {"error": str(err)}

        # 4. Nivel 1: texto manual de neumático (si se ha enviado)
        resultado_texto_neumatico = None
        if texto_neumatico and texto_neumatico.strip():
            resultado_texto_neumatico = _procesar_texto_neumatico(texto_neumatico.strip())

        respuesta = {
            **resultado_carroceria,
            "neumaticos": resultados_neumaticos,
            "profundidad_neumatico": resultado_profundidad,
            "neumatico_texto": resultado_texto_neumatico,
        }

        with open(out_dir / "resultado.json", "w", encoding="utf-8") as f:
            json.dump(respuesta, f, indent=2, ensure_ascii=False)

        return respuesta
    except Exception as e:
        print(f"[ERROR Inspección Completa] {e}", flush=True)
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        if tmp_video.exists():
            tmp_video.unlink()