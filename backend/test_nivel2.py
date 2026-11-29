"""Pruebas del nivel 2 sin conexión: se simula lo que lee Gemini."""
import io
import os
import tempfile
import unittest

from PIL import Image

from nivel2 import analizar, corregir_confusiones, preparar_foto


def simular(texto):
    return [("prueba", lambda rutas: texto)]


def fallar(rutas):
    raise ConnectionError("sin conexión")


class TestReintentos(unittest.TestCase):
    def test_si_falla_el_primero_usa_el_reintento(self):
        r = analizar(["a.jpg"], [("gemini", fallar),
                                 ("gemini-reintento",
                                  lambda rutas: "205/55 R16 91V")])
        self.assertEqual(r["leido_con"], "gemini-reintento")
        self.assertEqual(r["medida"], "205/55 R16 91V")
        self.assertTrue(any("gemini" in a for a in r["avisos"]))

    def test_si_no_lee_la_medida_reintenta(self):
        r = analizar(["a.jpg"], [("gemini", lambda rutas: "MICHELIN"),
                                 ("gemini-reintento",
                                  lambda rutas: "205/55 R16 91V")])
        self.assertEqual(r["leido_con"], "gemini-reintento")

    def test_si_el_primero_lee_bien_no_reintenta(self):
        r = analizar(["a.jpg"], [("gemini", lambda rutas: "205/55 R16 91V"),
                                 ("gemini-reintento", fallar)])
        self.assertEqual(r["leido_con"], "gemini")
        self.assertEqual(r["avisos"], [])

    def test_orden_groq_y_luego_gemini(self):
        from unittest import mock
        import nivel2
        claves = {"GROQ_API_KEY": "a", "GEMINI_API_KEY": "b"}
        with mock.patch.dict(os.environ, claves, clear=True):
            self.assertEqual([n for n, _ in nivel2.lectores_disponibles()],
                             ["groq", "gemini", "gemini-reintento"])
        with mock.patch.dict(os.environ, {"GROQ_API_KEY": "a"}, clear=True):
            self.assertEqual([n for n, _ in nivel2.lectores_disponibles()],
                             ["groq"])

    def test_quita_el_razonamiento_de_qwen(self):
        from unittest import mock
        import nivel2
        falso = mock.MagicMock()
        falso.return_value.chat.completions.create.return_value.choices = [
            mock.Mock(message=mock.Mock(
                content="<think>veo un neumático...</think>205/55 R16 91V"))]
        with mock.patch.dict(os.environ, {"GROQ_API_KEY": "a"}), \
                mock.patch("openai.OpenAI", falso), \
                mock.patch.object(nivel2, "preparar_foto", lambda r: b"x"):
            self.assertEqual(nivel2.leer_con_groq(["a.jpg"]), "205/55 R16 91V")

    def test_si_fallan_todos_da_error(self):
        with self.assertRaises(RuntimeError):
            analizar(["a.jpg"], [("gemini", fallar),
                                 ("gemini-reintento", fallar)])


class TestFoto(unittest.TestCase):
    def test_reduce_tamano(self):
        ruta = os.path.join(tempfile.mkdtemp(), "grande.png")
        Image.new("RGB", (4000, 3000), "gray").save(ruta)
        foto = Image.open(io.BytesIO(preparar_foto(ruta)))
        self.assertEqual(foto.format, "JPEG")
        self.assertEqual(max(foto.size), 1568)


class TestCorreccion(unittest.TestCase):
    def test_medida_con_letras(self):
        self.assertIn("205/55 R16", corregir_confusiones("2O5/S5 R1G 91V"))

    def test_carga_con_letras(self):
        self.assertIn("R16 91V", corregir_confusiones("205/55 R16 9IV"))

    def test_zr_no_se_toca(self):
        self.assertIn("ZR19", corregir_confusiones("255/35 ZR19 96Y"))

    def test_fecha_dot(self):
        self.assertTrue(corregir_confusiones("DOT ABCD 23I9").endswith("2319"))

    def test_marca_no_se_toca(self):
        self.assertIn("MICHELIN", corregir_confusiones("Michelin 205/55 R16 91V"))


class TestAnalizar(unittest.TestCase):
    def test_lectura_buena(self):
        r = analizar(["a.jpg"], simular(
            "MICHELIN | PRIMACY 4 | 205/55 R16 91V | XL | DOT EX2C ABCD 2319"))
        self.assertEqual(r["medida"], "205/55 R16 91V")
        self.assertEqual(r["fabricacion"], {"semana": 23, "anio": 2019})
        self.assertEqual(r["reforzado"], True)
        self.assertEqual(r["avisos"], [])

    def test_lectura_con_confusiones(self):
        r = analizar(["a.jpg"], simular("2O5/S5 R16 9IV"))
        self.assertEqual(r["medida"], "205/55 R16 91V")

    def test_caracter_ilegible(self):
        r = analizar(["a.jpg"], simular("205/5? R16 91V"))
        self.assertIsNone(r["medida"])
        self.assertIn("No se ha podido leer la medida", r["avisos"])

    def test_medida_imposible(self):
        r = analizar(["a.jpg"], simular("207/55 R16 91V"))
        self.assertIsNone(r["ancho_mm"])
        self.assertIsNone(r["carga_kg"])
        self.assertTrue(r["avisos"])

    def test_carga_imposible(self):
        r = analizar(["a.jpg"], simular("205/55 R16 20V"))
        self.assertEqual(r["medida"], "205/55 R16")
        self.assertIsNone(r["indice_carga"])

    def test_anio_imposible(self):
        r = analizar(["a.jpg"], simular("205/55 R16 91V DOT ABCD 2399"))
        self.assertIsNone(r["fabricacion"])

    def test_sin_texto(self):
        r = analizar(["a.jpg"], simular(""))
        self.assertIsNone(r["medida"])


if __name__ == "__main__":
    unittest.main()
