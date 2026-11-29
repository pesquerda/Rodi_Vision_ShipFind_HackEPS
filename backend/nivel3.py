"""Nivel 3: mide la profundidad del dibujo central con una moneda metida en la ranura.

Cómo hacer la foto:
    Meted la moneda de canto en la ranura central principal, hasta el fondo, y
    haced la foto DE FRENTE a la moneda (con la cara de la moneda mirando a la
    cámara), a la altura de la banda de rodadura.

Uso:
    python nivel3.py foto.jpg
    python nivel3.py foto1.jpg foto2.jpg
    python nivel3.py carpeta/
    python nivel3.py --moneda 2 foto.jpg
    python nivel3.py foto.jpg --puntos 512,300 430,420 600,418
"""
import argparse
import io
import json
import math
import os
import re
import statistics
import sys
from pathlib import Path

import nivel2

# Diámetros oficiales de las monedas de euro, en mm
MONEDAS_MM = {
    "2": 25.75, "1": 23.25, "0.5": 24.25, "0.2": 22.25,
    "0.1": 19.75, "0.05": 21.25, "0.02": 18.75, "0.01": 16.25,
}
MINIMO_LEGAL_MM = 1.6
RECOMENDADO_MM = 3.0

INSTRUCCIONES = """En la foto hay una moneda metida de canto en una ranura \
del dibujo de un neumático. Parte de la moneda queda escondida dentro de la \
ranura (tapada por la goma) y parte sobresale por encima.

Detecta la parte VISIBLE de la moneda y devuelve su caja ajustada al borde \
metálico (sin incluir dedos ni sombras), en el formato box_2d: \
[ymin, xmin, ymax, xmax] normalizado de 0 a 1000. ymax es donde la moneda \
desaparece tapada por la goma.

Indica también "arriba_tapada": true si el borde de arriba de la moneda NO \
se ve (lo tapan dedos, guantes o sale cortado de la foto); false si se ve.

Responde solo con este JSON:
{"hay_moneda": true, "box_2d": [ymin, xmin, ymax, xmax], \
"arriba_tapada": false, "comentario": "..."}

Si no ves ninguna moneda apoyada o metida en el dibujo, responde \
{"hay_moneda": false, "comentario": "motivo"}."""


def _extraer_json(texto):
    """Extrae un JSON válido aunque venga envuelto en bloques markdown o <think>."""
    limpio = re.sub(r"<think>.*?</think>", "", texto or "", flags=re.DOTALL).strip()
    limpio = re.sub(r"^```(?:json)?\s*", "", limpio)
    limpio = re.sub(r"\s*```$", "", limpio)
    if not limpio:
        return {}
    try:
        return json.loads(limpio)
    except json.JSONDecodeError:
        inicio = limpio.find("{")
        fin = limpio.rfind("}")
        if inicio != -1 and fin != -1:
            return json.loads(limpio[inicio:fin + 1])
        raise


# ---------------------------------------------------------------- geometría
def profundidad_desde_puntos(arriba, izquierda, derecha, diametro_mm):
    """Profundidad (mm) a partir de 3 puntos (x, y) en píxeles."""
    (xi, yi), (xd, yd), (xa, ya) = izquierda, derecha, arriba
    cuerda = math.dist(izquierda, derecha)
    if cuerda == 0:
        raise ValueError("Los puntos izquierdo y derecho coinciden")
    c = cuerda / 2
    h = abs((xd - xi) * (yi - ya) - (xi - xa) * (yd - yi)) / cuerda
    if h == 0:
        raise ValueError("El punto más alto está sobre la cuerda")
    return diametro_mm * c * c / (c * c + h * h)


def profundidad_desde_caja(ancho, alto, diametro_mm):
    """Profundidad (mm) a partir de la caja de la parte visible de la moneda."""
    if ancho <= 0 or alto <= 0:
        raise ValueError("Caja vacía")
    if alto >= ancho:
        return 0.0  # la moneda se ve entera: no está metida en la ranura
    if alto >= ancho / 2:
        return diametro_mm * (1 - alto / ancho)
    c = ancho / 2
    return diametro_mm * c * c / (c * c + alto * alto)


def comprobar(profundidad, diametro_mm):
    """Devuelve la profundidad redondeada o None, y la lista de avisos."""
    avisos = []
    if profundidad is None:
        return None, avisos
    if profundidad >= diametro_mm / 2:
        avisos.append(f"Resultado imposible ({profundidad:.1f} mm): "
                      "revisad la foto o los puntos")
        return None, avisos
    if profundidad > 12:
        avisos.append(f"Profundidad muy alta ({profundidad:.1f} mm): revisadla")
    return round(profundidad, 1), avisos


# ---------------------------------------------------------------- Gemini
MARGEN_ZOOM = 0.35  # en la segunda pasada, recorte = caja + 35 % por lado


def _pedir_caja(imagen):
    """Envía una imagen PIL a Gemini y devuelve (deteccion, comentario)."""
    from google.genai import types

    buffer = io.BytesIO()
    imagen.save(buffer, format="JPEG", quality=92)
    contenido = [types.Part.from_bytes(data=buffer.getvalue(),
                                       mime_type="image/jpeg"),
                 INSTRUCCIONES]
    respuesta = nivel2._pedir_con_reintentos(
        nivel2.MODELO, contenido,
        types.GenerateContentConfig(temperature=0,
                                    response_mime_type="application/json"))
    datos = _extraer_json(respuesta.text or "{}")
    if isinstance(datos, list):
        datos = datos[0] if datos else {}
    box = datos.get("box_2d")
    if not datos.get("hay_moneda") or not isinstance(box, list) or len(box) != 4:
        return None, datos.get("comentario", "No se ve ninguna moneda")
    ymin, xmin, ymax, xmax = (float(v) / 1000.0 for v in box)
    deteccion = {"caja": (xmin, ymin, xmax, ymax),
                 "arriba_tapada": bool(datos.get("arriba_tapada"))}
    return deteccion, datos.get("comentario", "")


def _a_pixeles(deteccion, x0, y0, ancho, alto):
    """Pasa una detección de fracciones (0-1) a píxeles de la foto original."""
    xmin, ymin, xmax, ymax = deteccion["caja"]
    return {"caja": (x0 + xmin * ancho, y0 + ymin * alto,
                     x0 + xmax * ancho, y0 + ymax * alto),
            "arriba_tapada": deteccion["arriba_tapada"]}


def localizar_caja(ruta, zoom=True):
    """Localiza la parte visible de la moneda (1.ª pasada completa + 2.ª con zoom)."""
    from PIL import Image, ImageOps

    with Image.open(ruta) as img:
        original = ImageOps.exif_transpose(img).convert("RGB")
    ancho, alto = original.size
    reducida = original.copy()
    reducida.thumbnail((nivel2.LADO_MAXIMO, nivel2.LADO_MAXIMO))

    deteccion, comentario = _pedir_caja(reducida)
    if deteccion is None:
        return None, comentario
    deteccion = _a_pixeles(deteccion, 0, 0, ancho, alto)
    if not zoom:
        return deteccion, comentario

    xmin, ymin, xmax, ymax = deteccion["caja"]
    mx, my = (xmax - xmin) * MARGEN_ZOOM, (ymax - ymin) * MARGEN_ZOOM
    recorte = (max(0, int(xmin - mx)), max(0, int(ymin - my)),
               min(ancho, int(xmax + mx)), min(alto, int(ymax + my)))
    imagen = original.crop(recorte)
    if imagen.width == 0 or imagen.height == 0:
        return deteccion, comentario

    factor = max(1, 1024 // max(imagen.size))
    if factor > 1:
        resampling = getattr(Image, "Resampling", Image).LANCZOS
        imagen = imagen.resize((imagen.width * factor, imagen.height * factor),
                               resampling)
    fina, comentario2 = _pedir_caja(imagen)
    if fina is None:
        return deteccion, comentario
    rw, rh = recorte[2] - recorte[0], recorte[3] - recorte[1]
    return (_a_pixeles(fina, recorte[0], recorte[1], rw, rh),
            comentario2 or comentario)


def calcular(deteccion, diametro_mm, resultado):
    """Calcula profundidad con la caja (alto / ancho) y añade avisos si procede."""
    xmin, ymin, xmax, ymax = deteccion["caja"]
    resultado["caja_px"] = [round(v) for v in deteccion["caja"]]
    profundidad = profundidad_desde_caja(xmax - xmin, ymax - ymin, diametro_mm)
    if profundidad == 0:
        resultado["avisos"].append(
            "La moneda se ve entera: no está metida en la ranura")
    elif deteccion["arriba_tapada"]:
        resultado["avisos"].append(
            "Parece que algo tapa el borde de arriba de la moneda: si es así, "
            "la medida saldrá más alta de lo real. Repetid la foto con el "
            "borde de arriba visible")
    return profundidad


def medir_foto(ruta, diametro_mm, puntos=None):
    """Mide una foto de la ranura central y devuelve el resultado."""
    resultado = {"archivo": Path(ruta).name, "profundidad_mm": None,
                 "metodo": "manual" if puntos else "gemini", "avisos": []}
    try:
        if puntos is not None:
            bruta = profundidad_desde_puntos(
                puntos["arriba"], puntos["izquierda"], puntos["derecha"],
                diametro_mm)
            resultado["puntos_px"] = {k: [round(v[0]), round(v[1])]
                                      for k, v in puntos.items()}
        else:
            deteccion, comentario = localizar_caja(ruta)
            if comentario:
                resultado["comentario_ia"] = comentario
            if deteccion is None:
                resultado["avisos"].append("No se ve la moneda en la ranura")
                return resultado
            bruta = calcular(deteccion, diametro_mm, resultado)
        resultado["profundidad_mm"], avisos = comprobar(bruta, diametro_mm)
        resultado["avisos"] += avisos
    except Exception as error:
        resultado["avisos"].append(f"Error: {nivel2.describir_error(error)}")
    return resultado


# ---------------------------------------------------------------- informe
def estado(profundidad):
    if profundidad is None:
        return "sin medir"
    if profundidad < MINIMO_LEGAL_MM:
        return "ilegal: cambiar ya"
    if profundidad < RECOMENDADO_MM:
        return "cambiar pronto"
    return "correcto"


def medir_neumatico(rutas, diametro_mm, puntos=None):
    """Mide la profundidad central a partir de una o varias fotos."""
    medidas = [medir_foto(r, diametro_mm, puntos) for r in rutas]
    validas = [m["profundidad_mm"] for m in medidas
               if m["profundidad_mm"] is not None]
    # Si se pasan varias fotos del mismo dibujo, la mediana descarta lecturas raras
    profundidad_mm = round(statistics.median(validas), 1) if validas else None
    return {
        "profundidad_mm": profundidad_mm,
        "estado": estado(profundidad_mm),
        "moneda_diametro_mm": diametro_mm,
        "fotos": medidas,
    }


# ---------------------------------------------------------------- entrada
def buscar_fotos(entradas):
    fotos = []
    for entrada in map(Path, entradas):
        if entrada.is_dir():
            fotos += sorted(str(p) for p in entrada.iterdir()
                            if p.suffix.lower() in nivel2.EXTENSIONES)
        elif entrada.exists():
            fotos.append(str(entrada))
        else:
            sys.exit(f"No existe: {entrada}")
    if not fotos:
        sys.exit("No se ha encontrado ninguna foto")
    return fotos


def leer_puntos(texto):
    try:
        pares = [tuple(map(float, p.split(","))) for p in texto]
        return dict(zip(("arriba", "izquierda", "derecha"), pares))
    except ValueError:
        sys.exit('Formato de --puntos: x,y x,y x,y (arriba, izquierda, derecha)')


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("entradas", nargs="+", help="fotos o carpetas de la ranura central")
    parser.add_argument("--moneda", default="1", choices=MONEDAS_MM,
                        help="moneda usada, en euros (por defecto 1)")
    parser.add_argument("--puntos", nargs=3, metavar="X,Y",
                        help="puntos a mano: arriba, izquierda, derecha")
    parser.add_argument("-o", "--salida", help="archivo JSON de salida")
    args = parser.parse_args()

    fotos = buscar_fotos(args.entradas)
    puntos = leer_puntos(args.puntos) if args.puntos else None
    if puntos and len(fotos) > 1:
        parser.error("--puntos solo sirve con una única foto")
    if not puntos:
        nivel2.cargar_env()
        if not os.environ.get("GEMINI_API_KEY"):
            sys.exit("Falta GEMINI_API_KEY en el .env (o usa --puntos)")

    print("Midiendo...", file=sys.stderr)
    salida = medir_neumatico(fotos, MONEDAS_MM[args.moneda], puntos)
    texto = json.dumps(salida, indent=2, ensure_ascii=False)
    if args.salida:
        Path(args.salida).write_text(texto, encoding="utf-8")
        print(f"Guardado en {args.salida}", file=sys.stderr)
    else:
        print(texto)


if __name__ == "__main__":
    main()