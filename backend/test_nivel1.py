import unittest

from nivel1 import decodificar

CLAVES = {
    "marca", "medida", "ancho_mm", "perfil", "llanta_pulgadas",
    "indice_carga", "carga_kg", "codigo_velocidad", "velocidad_max_kmh",
    "fabricacion", "reforzado", "runflat", "invierno",
}


class TestNivel1(unittest.TestCase):
    def comprobar(self, texto, **esperado):
        r = decodificar(texto)
        self.assertEqual(set(r), CLAVES)  # siempre las mismas claves
        for campo, valor in esperado.items():
            with self.subTest(texto=texto, campo=campo):
                self.assertEqual(r[campo], valor)

    def test_basico(self):
        self.comprobar("205/55 R16 91V", medida="205/55 R16 91V",
                       ancho_mm=205, perfil=55, llanta_pulgadas=16,
                       indice_carga=91, carga_kg=615, codigo_velocidad="V",
                       velocidad_max_kmh=240, marca=None, fabricacion=None,
                       reforzado=None, runflat=None, invierno=None)

    def test_completo(self):
        self.comprobar(
            "Michelin Primacy 4 225/45R17 94W XL TL DOT ABCD EFGH 2319",
            marca="MICHELIN", medida="225/45 R17 94W", reforzado=True,
            fabricacion={"semana": 23, "anio": 2019})

    def test_furgoneta(self):
        self.comprobar("195/75 R16C 107/105R", medida="195/75 R16C 107R",
                       indice_carga=107, carga_kg=975, codigo_velocidad="R")

    def test_zr_con_parentesis(self):
        self.comprobar("255/35 ZR19 (96Y)", medida="255/35 ZR19 96Y",
                       indice_carga=96, codigo_velocidad="Y")

    def test_invierno_y_runflat(self):
        self.comprobar("215/60R16 95 H M+S RUN FLAT", invierno=True,
                       runflat=True, codigo_velocidad="H")
        self.comprobar("205/55 R16 91H 3PMSF", invierno=True)

    def test_sin_medida(self):
        self.comprobar("texto ilegible", medida=None, ancho_mm=None,
                       fabricacion=None)

    def test_dot_sin_fecha_valida(self):
        self.comprobar("205/55 R16 91V DOT ABCD 9999", fabricacion=None)


if __name__ == "__main__":
    unittest.main()
