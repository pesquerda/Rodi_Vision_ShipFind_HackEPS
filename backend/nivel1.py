"""Nivel 1: interpreta los datos de un neumático a partir del texto transcrito.

Uso:  python nivel1.py "MICHELIN 205/55 R16 91V DOT ABCD 1234 2319"

Los nombres de los campos del JSON son provisionales: hay que ajustarlos
al formato oficial de Rodi.
"""
import json
import re
import sys

# Índice de carga -> kg por neumático (60 a 126)
CARGAS = dict(enumerate([
    250, 257, 265, 272, 280, 290, 300, 307, 315, 325,
    335, 345, 355, 365, 375, 387, 400, 412, 425, 437,
    450, 462, 475, 487, 500, 515, 530, 545, 560, 580,
    600, 615, 630, 650, 670, 690, 710, 730, 750, 775,
    800, 825, 850, 875, 900, 925, 950, 975, 1000, 1030,
    1060, 1090, 1120, 1150, 1180, 1215, 1250, 1285, 1320, 1360,
    1400, 1450, 1500, 1550, 1600, 1650, 1700,
], start=60))

# Código de velocidad -> km/h máximos
VELOCIDADES = {
    "J": 100, "K": 110, "L": 120, "M": 130, "N": 140, "P": 150,
    "Q": 160, "R": 170, "S": 180, "T": 190, "U": 200, "H": 210,
    "V": 240, "W": 270, "Y": 300, "(Y)": 300,  # (Y): más de 300
}

MARCAS = [
    "MICHELIN", "BRIDGESTONE", "CONTINENTAL", "PIRELLI", "GOODYEAR",
    "DUNLOP", "HANKOOK", "YOKOHAMA", "FIRESTONE", "KUMHO", "NEXEN",
    "TOYO", "FALKEN", "NOKIAN", "BFGOODRICH", "KLEBER", "UNIROYAL",
    "SEMPERIT", "BARUM", "VREDESTEIN", "MAXXIS", "SAILUN", "LINGLONG",
    "GITI", "NANKANG", "FULDA", "SAVA", "GENERAL TIRE", "APOLLO",
    "COOPER", "LAUFENN", "RIKEN", "KORMORAN", "TRIANGLE", "WESTLAKE",
]

MEDIDA = re.compile(
    r"(?<![A-Z0-9])(?P<tipo>LT|P)?\s*(?P<ancho>\d{3})\s*/\s*(?P<perfil>\d{2})"
    r"\s*(?P<construccion>ZR|R|D|B|-)\s*F?\s*(?P<llanta>\d{2}(?:[.,]5)?)"
    r"(?:\s*(?P<comercial>C)(?![A-Z]))?"
)

# El código de carga y velocidad va justo después de la medida (p. ej. 91V)
SERVICIO = re.compile(
    r"(?<![A-Z0-9/])\(?\s*(?P<carga>\d{2,3})(?:\s*/\s*(?P<carga_doble>\d{2,3}))?"
    r"\s*(?P<velocidad>\(Y\)|[JKLMNPQRSTUHVWY](?![A-Z0-9]))"
)

DOT = re.compile(r"\bDOT\b((?:\s+[A-Z0-9]+){1,5})")


def _contiene(texto, patron):
    return re.search(rf"(?<![A-Z0-9])(?:{patron})(?![A-Z0-9])", texto) is not None


def _fecha_dot(texto):
    """Semana y año de fabricación (formato de 4 cifras, desde el año 2000)."""
    bloque = DOT.search(texto)
    if not bloque:
        return None
    for grupo in reversed(bloque.group(1).split()):
        if re.fullmatch(r"\d{4}", grupo) and 1 <= int(grupo[:2]) <= 53:
            return {"codigo": grupo, "semana": int(grupo[:2]),
                    "anio": 2000 + int(grupo[2:])}
    return None


def _marcado(texto, patron):
    """True si se ve la marca; None si no (no verla no significa que no lo sea)."""
    return True if _contiene(texto, patron) else None


def decodificar(texto):
    """Devuelve siempre las mismas claves; None = dato no encontrado."""
    t = " ".join(texto.upper().split())
    r = dict.fromkeys([
        "marca", "medida", "ancho_mm", "perfil", "llanta_pulgadas",
        "indice_carga", "carga_kg", "codigo_velocidad", "velocidad_max_kmh",
        "fabricacion", "reforzado", "runflat", "invierno",
    ])

    r["marca"] = next((m for m in MARCAS if _contiene(t, m)), None)

    medida = MEDIDA.search(t)
    if medida:
        r["ancho_mm"] = int(medida["ancho"])
        r["perfil"] = int(medida["perfil"])
        llanta = float(medida["llanta"].replace(",", "."))
        r["llanta_pulgadas"] = int(llanta) if llanta.is_integer() else llanta
        r["medida"] = (f"{r['ancho_mm']}/{r['perfil']} "
                       f"{medida['construccion']}{r['llanta_pulgadas']}"
                       f"{medida['comercial'] or ''}")

        servicio = SERVICIO.search(t, medida.end())
        if servicio:
            r["indice_carga"] = int(servicio["carga"])
            r["carga_kg"] = CARGAS.get(r["indice_carga"])
            r["codigo_velocidad"] = servicio["velocidad"]
            r["velocidad_max_kmh"] = VELOCIDADES[servicio["velocidad"]]
            r["medida"] += f" {r['indice_carga']}{r['codigo_velocidad']}"

    fecha = _fecha_dot(t)
    if fecha:
        r["fabricacion"] = {"semana": fecha["semana"], "anio": fecha["anio"]}
    r["reforzado"] = _marcado(t, r"XL|EXTRA LOAD|REINFORCED|RF")
    r["runflat"] = _marcado(t, r"RUN ?-?FLAT|RFT|ROF|SSR|ZP")
    r["invierno"] = _marcado(t, r"M\+S|M&S|M\.S|3PMSF")
    return r


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) < 2:
        sys.exit('Uso: python nivel1.py "205/55 R16 91V"')
    print(json.dumps(decodificar(" ".join(sys.argv[1:])), indent=2,
                     ensure_ascii=False))
