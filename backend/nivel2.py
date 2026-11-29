"""Nivel 2: lee los datos de un neumático a partir de una foto del flanco.

Uso:
    python nivel2.py foto.jpg                 # una foto
    python nivel2.py carpeta_fotos/           # todas las fotos, un JSON por foto
    python nivel2.py --juntar a.jpg b.jpg     # varias fotos del MISMO neumático
    python nivel2.py carpeta/ -o salida.json  # guarda el resultado en un archivo
    python nivel2.py --modelos                # lista los modelos disponibles

Pasos: preparar foto -> Gemini transcribe el texto -> corregir confusiones
típicas (O/0, S/5, guiones en DOT...) -> decodificar con el nivel 1 -> validar.

Usa únicamente Gemini con timeout corto y rotación instantánea entre modelos.
"""
import argparse
import datetime
import io
import json
import os
import re
import sys
import time
from pathlib import Path

from nivel1 import CARGAS, decodificar

# Se pueden cambiar en el .env si vuestra clave usa otros modelos
MODELO = os.environ.get("GEMINI_MODEL", "gemini-3.5-flash-lite")
# Modelo más preciso que solo se llama si el primero responde pero NO lee la medida
MODELO_REINTENTO = os.environ.get("GEMINI_MODEL_REINTENTO", "gemini-3.6-flash")
MODELOS_RESERVA = [
    "gemini-3.5-flash-lite",
    "gemini-3.1-flash-lite",
    "gemini-3.6-flash",
    "gemini-3.7-flash",
    "gemini-3.5-flash",
    "gemma-4-31b-it",
]
# Timeout por modelo (segundos). Si tarda más, corta y salta al siguiente.
ESPERA_MAXIMA = int(os.environ.get("GEMINI_TIMEOUT_SEG", "15"))

EXTENSIONES = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}
LADO_MAXIMO = 1024  # píxeles; reduce peso y evita saturar tokens/timeouts

INSTRUCCIONES = """Eres un experto en neumáticos. Te paso una o varias fotos del \
flanco de un mismo neumático (pueden incluir rotaciones de la misma foto).

Transcribe literalmente las marcas que se leen en el flanco: marca, modelo, \
medida (por ejemplo 205/55 R16 91V o 225/45 RF18 95W), código DOT completo \
(separando sus grupos con espacios, sin guiones) y marcas como XL, EXTRA LOAD, \
REINFORCED, RUN FLAT, RFT, ROF, SSR, ZP, M+S o 3PMSF (el símbolo de montaña \
con copo de nieve escríbelo como 3PMSF) y añade construcción (antes de las pulgadas y después del perfil).

Reglas:
- Copia solo lo que ves. No deduzcas, no completes y no corrijas nada.
- Si un carácter no se lee con seguridad, escribe ? en su lugar.
- Responde solo con el texto, en una línea, separando cada marca con " | ".
- Si no hay ningún texto legible, responde exactamente: NADA"""

# Letras que se confunden con números cuando deberían ser cifras
A_CIFRA = str.maketrans("OQDISLBZG", "001151826")
C = "[0-9OQDISLBZG]"  # una cifra, posiblemente mal leída

# Alineado con nivel1.py: soporta ZR/RF/R/D/B/-, llantas .5 y comercial C
MEDIDA_SUCIA = re.compile(
    rf"(?<![A-Z0-9])({C}{{3}})\s*/\s*({C}{{2}})\s*(ZR|RF|R|D|B|-)\s*"
    rf"({C}{{2}}(?:[.,]5)?)(C?)(?![A-Z0-9])"
)
# Alineado con nivel1.py: soporta doble carga (104/102R), paréntesis y separador |
SERVICIO_SUCIO = re.compile(
    rf"(\d{{3}}/\d{{2}}\s*(?:ZR|RF|R|D|B|-)\d{{2}}(?:[.,]5)?C?\s*(?:\|\s*)?\(?)"
    rf"({C}{{2,3}})(?:\s*/\s*({C}{{2,3}}))?"
    rf"(?=\s*(?:\(Y\)|[JKLMNPQRSTUHVWY](?![A-Z0-9])))"
)


# ---------------------------------------------------------------- corrección
def corregir_confusiones(texto):
    """Limpia separadores y cambia letras por cifras donde la norma exige cifra."""
    t = " ".join(texto.upper().split())

    t = MEDIDA_SUCIA.sub(
        lambda m: f"{m[1].translate(A_CIFRA)}/{m[2].translate(A_CIFRA)} "
                  f"{m[3]}{m[4].translate(A_CIFRA)}{m[5]}", t)
    t = SERVICIO_SUCIO.sub(
        lambda m: (
            m[1]
            + m[2].translate(A_CIFRA)
            + (f"/{m[3].translate(A_CIFRA)}" if m[3] else "")
        ), t)

    # Normaliza guiones o barras dentro del bloque DOT para que nivel1.py lo lea
    t = re.sub(
        r"\bDOT\b\s*\|?((?:[\s\-/]+[A-Z0-9]+){1,5})",
        lambda m: "DOT " + " ".join(re.findall(r"[A-Z0-9]+", m[1])),
        t,
    )

    # Fecha DOT: busca de derecha a izquierda el bloque de 4 caracteres de semana+año
    dot = re.search(r"\bDOT\b((?:\s+[A-Z0-9]+){1,5})", t)
    if dot:
        grupos = dot[1].split()
        for idx in range(len(grupos) - 1, -1, -1):
            grupo = grupos[idx]
            if len(grupo) == 4 and sum(c.isdigit() for c in grupo) >= 2:
                candidato = grupo.translate(A_CIFRA)
                if candidato.isdigit() and 1 <= int(candidato[:2]) <= 53:
                    grupos[idx] = candidato
                    t = t[:dot.start(1)] + " " + " ".join(grupos) + t[dot.end(1):]
                    break
    return t


# ---------------------------------------------------------------- validación
def validar(r):
    """Anula los valores imposibles y devuelve la lista de avisos."""
    avisos = []
    campos_medida = ["medida", "ancho_mm", "perfil", "llanta_pulgadas",
                     "indice_carga", "carga_kg", "codigo_velocidad",
                     "velocidad_max_kmh"]

    if r["medida"] is None:
        avisos.append("No se ha podido leer la medida")
    else:
        ancho, perfil, llanta = r["ancho_mm"], r["perfil"], r["llanta_pulgadas"]
        if not (125 <= ancho <= 355 and ancho % 5 == 0):
            avisos.append(f"Ancho imposible: {ancho}")
        if not (25 <= perfil <= 85 and perfil % 5 == 0):
            avisos.append(f"Perfil imposible: {perfil}")
        if not 12 <= llanta <= 24:
            avisos.append(f"Llanta imposible: {llanta}")
        if avisos:  # medida mal leída: no nos fiamos de nada de ella
            for campo in campos_medida:
                r[campo] = None
        elif r["indice_carga"] is None:
            avisos.append("No se ha podido leer la carga y la velocidad")
        elif r["indice_carga"] not in CARGAS:
            avisos.append(f"Índice de carga imposible: {r['indice_carga']}")
            for campo in ("indice_carga", "carga_kg", "codigo_velocidad",
                          "velocidad_max_kmh"):
                r[campo] = None
            r["medida"] = r["medida"].rsplit(" ", 1)[0]

    fecha = r["fabricacion"]
    if fecha and not 2000 <= fecha["anio"] <= datetime.date.today().year:
        avisos.append(f"Año de fabricación imposible: {fecha['anio']}")
        r["fabricacion"] = None
    return avisos


# ---------------------------------------------------------------- entorno y fotos
def cargar_env():
    """Carga las variables del archivo .env."""
    global MODELO, MODELO_REINTENTO, ESPERA_MAXIMA, _cliente
    env = Path(__file__).with_name(".env")
    if env.exists():
        for linea in env.read_text(encoding="utf-8").splitlines():
            clave, _, valor = linea.partition("=")
            clave, valor = clave.strip(), valor.strip().strip('"').strip("'")
            if clave and not clave.startswith("#") and valor:
                os.environ[clave] = valor
    MODELO = os.environ.get("GEMINI_MODEL", MODELO)
    MODELO_REINTENTO = os.environ.get("GEMINI_MODEL_REINTENTO", MODELO_REINTENTO)
    try:
        ESPERA_MAXIMA = int(os.environ.get("GEMINI_TIMEOUT_SEG", str(ESPERA_MAXIMA)))
    except ValueError:
        pass
    _cliente = None
    _modelos_404.clear()


def preparar_foto(ruta):
    """Gira según el móvil, reduce el tamaño y devuelve los bytes en JPEG."""
    from PIL import Image, ImageOps

    with Image.open(ruta) as img:
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((LADO_MAXIMO, LADO_MAXIMO))
        buffer = io.BytesIO()
        img.save(buffer, format="JPEG", quality=90)
    return buffer.getvalue()


def preparar_fotos(ruta, angulos=(0, 180)):
    """Devuelve la foto rotada en los ángulos indicados con contraste mejorado."""
    from PIL import Image, ImageOps, ImageEnhance

    with Image.open(ruta) as img:
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.thumbnail((LADO_MAXIMO, LADO_MAXIMO))
        img = ImageEnhance.Contrast(img).enhance(1.3)

        salidas = []
        for angulo in angulos:
            buffer = io.BytesIO()
            img.rotate(angulo, expand=True).save(buffer, format="JPEG", quality=90)
            salidas.append(buffer.getvalue())
        return salidas


# ---------------------------------------------------------------- Gemini
_cliente = None
_modelos_404 = set()


def cliente_gemini():
    global _cliente
    if _cliente is None:
        from google import genai
        from google.genai import types
        _cliente = genai.Client(
            api_key=os.environ["GEMINI_API_KEY"],
            http_options=types.HttpOptions(
                timeout=ESPERA_MAXIMA * 1000,
                retry_options=types.HttpRetryOptions(attempts=1)),
        )
    return _cliente


def _pedir_con_reintentos(modelo, contenido, config):
    """Timeout corto por modelo: si tarda > ESPERA_MAXIMA o falla, salta al siguiente."""
    from google.genai import errors

    orden = [modelo, MODELO_REINTENTO] + MODELOS_RESERVA
    modelos = [m for m in dict.fromkeys(orden) if m and m not in _modelos_404]

    ultimo_error = None
    for nombre in modelos:
        inicio = time.monotonic()
        try:
            return cliente_gemini().models.generate_content(
                model=nombre, contents=contenido, config=config)
        except errors.ClientError as error:
            ultimo_error = error
            codigo = getattr(error, "code", None)
            if codigo in (401, 403):
                raise
            if codigo == 404:
                _modelos_404.add(nombre)
            print(
                f"  {nombre} falló ({codigo}) en {time.monotonic() - inicio:.1f}s, pruebo siguiente...",
                file=sys.stderr,
            )
        except Exception as error:
            ultimo_error = error
            print(
                f"  {nombre} lento/saturado ({time.monotonic() - inicio:.1f}s), pruebo siguiente...",
                file=sys.stderr,
            )
    raise ultimo_error or RuntimeError("Fallaron todos los modelos de Gemini")


def leer_con_gemini(rutas, modelo=None, angulos_1_foto=(0, 180)):
    """Devuelve el texto que Gemini lee en las fotos de un neumático."""
    from google.genai import types

    angulos = angulos_1_foto if len(rutas) == 1 else (0,)
    contenido = [
        types.Part.from_bytes(data=foto, mime_type="image/jpeg")
        for ruta in rutas
        for foto in preparar_fotos(ruta, angulos)
    ]
    contenido.append(INSTRUCCIONES)
    respuesta = _pedir_con_reintentos(
        modelo or MODELO,
        contenido,
        types.GenerateContentConfig(temperature=0),
    )
    texto = (respuesta.text or "").strip()
    if not texto and respuesta.prompt_feedback:
        raise RuntimeError(f"Gemini ha bloqueado la foto: {respuesta.prompt_feedback}")
    return "" if texto.upper() == "NADA" else texto


# ---------------------------------------------------------------- proceso
def lectores_disponibles():
    """Solo Gemini: lectura principal y reintento con otro modelo si falta la medida."""
    if not os.environ.get("GEMINI_API_KEY"):
        return []
    lectores = [("gemini", leer_con_gemini)]
    if MODELO_REINTENTO and MODELO_REINTENTO != MODELO:
        lectores.append((
            "gemini-reintento",
            lambda r: leer_con_gemini(r, MODELO_REINTENTO, angulos_1_foto=(90, 270)),
        ))
    return lectores


def analizar(rutas, lectores):
    """Analiza las fotos de UN neumático y devuelve su JSON."""
    errores, texto, usado, resultado = [], "", None, None
    for nombre, lector in lectores:
        try:
            texto_nuevo = lector(rutas)
        except Exception as error:
            errores.append(f"{nombre}: {describir_error(error)}")
            print(f"  {nombre} ha fallado...", file=sys.stderr)
            # Si ya fallaron todos los modelos de Gemini, no repetimos el bucle
            if nombre == "gemini":
                break
            continue
        candidato = decodificar(corregir_confusiones(texto_nuevo))
        if resultado is None or candidato["medida"]:
            texto, usado, resultado = texto_nuevo, nombre, candidato
        if candidato["medida"]:
            break
    if resultado is None:
        raise RuntimeError("; ".join(errores) or "Falta GEMINI_API_KEY en el .env")
    avisos = validar(resultado) + [f"Fallo de {e}" for e in errores]
    return {"archivos": [Path(r).name for r in rutas], "leido_con": usado,
            "texto_leido": texto, **resultado, "avisos": avisos}


def describir_error(error):
    """Traduce los errores más habituales a un mensaje corto."""
    codigo = getattr(error, "code", None) or getattr(error, "status_code", None)
    mensaje = str(error)
    if codigo in (401, 403) or "api key" in mensaje.lower():
        return "la clave no es válida"
    if codigo == 404:
        return "el modelo no existe (mira: python nivel2.py --modelos)"
    if codigo in (429,):
        return "límite de uso superado"
    if codigo in (500, 502, 503):
        return "servicio saturado"
    if "timeout" in type(error).__name__.lower() or "timed out" in mensaje:
        return "no responde (tiempo de espera agotado)"
    return mensaje[:300]


def buscar_fotos(entradas):
    fotos = []
    for entrada in map(Path, entradas):
        if entrada.is_dir():
            fotos += sorted(p for p in entrada.iterdir()
                            if p.suffix.lower() in EXTENSIONES)
        elif entrada.exists():
            fotos.append(entrada)
        else:
            sys.exit(f"No existe: {entrada}")
    if not fotos:
        sys.exit("No se ha encontrado ninguna foto")
    return fotos


def listar_modelos():
    if os.environ.get("GEMINI_API_KEY"):
        print("== Gemini ==")
        try:
            for m in cliente_gemini().models.list():
                if "generateContent" in (m.supported_actions or []):
                    print(m.name.removeprefix("models/"))
        except Exception as error:
            print(f"  Error: {describir_error(error)}")


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("entradas", nargs="*", help="fotos o carpetas")
    parser.add_argument("--juntar", action="store_true",
                        help="todas las fotos son del mismo neumático")
    parser.add_argument("-o", "--salida", help="archivo JSON de salida")
    parser.add_argument("--modelos", action="store_true",
                        help="lista los modelos disponibles en Gemini")
    args = parser.parse_args()

    cargar_env()
    lectores = lectores_disponibles()
    if not lectores:
        sys.exit("Falta GEMINI_API_KEY en el .env")

    if args.modelos:
        listar_modelos()
        return
    if not args.entradas:
        parser.error("indica al menos una foto o carpeta")

    fotos = buscar_fotos(args.entradas)
    grupos = [fotos] if args.juntar else [[f] for f in fotos]
    resultados = []
    for grupo in grupos:
        print(f"Analizando {', '.join(f.name for f in grupo)}...",
              file=sys.stderr)
        try:
            resultados.append(analizar(grupo, lectores))
        except (RuntimeError, OSError) as error:
            resultados.append({"archivos": [f.name for f in grupo],
                               "error": str(error)})

    salida = resultados[0] if len(resultados) == 1 else resultados
    texto = json.dumps(salida, indent=2, ensure_ascii=False)
    if args.salida:
        Path(args.salida).write_text(texto, encoding="utf-8")
        print(f"Guardado en {args.salida}", file=sys.stderr)
    else:
        print(texto)


if __name__ == "__main__":
    main()