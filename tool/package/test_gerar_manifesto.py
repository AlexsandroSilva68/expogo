"""Testes do gerador do manifesto (ADR-F53-001, Fase 1).

    python -m unittest discover -s tool/package -p "test_*.py" -v

Os testes que alteram arquivos trabalham numa cópia temporária do projeto
(só os arquivos lidos pelo gerador); o projeto real nunca é tocado.
"""
from __future__ import annotations

import hashlib
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gerar_manifesto as g  # noqa: E402

LIDOS = [f"{g.PASTA}/{n}" for n in g.CSVS] + [
    g.PLANTA,
    g.MANIFESTO,
    "lib/data/db/app_database.dart",
    "pubspec.yaml",
]


class CopiaDoProjeto:
    def __enter__(self) -> Path:
        self._tmp = tempfile.TemporaryDirectory(prefix="expogo_manifesto_")
        raiz = Path(self._tmp.name)
        for rel in LIDOS:
            destino = raiz / rel
            destino.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(g.RAIZ / rel, destino)
        return raiz

    def __exit__(self, *_):
        self._tmp.cleanup()


TEM_PLANTA = (g.RAIZ / g.PLANTA).is_file()


@unittest.skipUnless(TEM_PLANTA, "planta local ausente (fora do git)")
class TestGerador(unittest.TestCase):
    def test_deterministico(self):
        self.assertEqual(g.gerar(), g.gerar())

    def test_igual_ao_manifesto_gravado(self):
        self.assertEqual(g.gerar(), (g.RAIZ / g.MANIFESTO).read_bytes())
        self.assertEqual(g.main(["--verificar"]), 0)

    def test_formato_estavel(self):
        texto = g.gerar().decode("utf-8")
        self.assertTrue(texto.endswith("}\n"))
        self.assertNotIn("\r", texto)
        dados = json.loads(texto)
        self.assertEqual(
            list(dados),
            ["formatoPacote", "editionId", "packageVersion", "publicadoEm", "nomes",
             "compatibilidade", "arquivos", "planta", "convencaoEspacial",
             "idsRetirados", "idsReativados", "regrasLocais"],
        )
        caminhos = [a["caminho"] for a in dados["arquivos"]]
        self.assertEqual(caminhos, sorted(caminhos))

    def test_reflete_os_arquivos_reais(self):
        dados = json.loads(g.gerar())
        for item in dados["arquivos"]:
            bytes_reais = (g.RAIZ / item["caminho"]).read_bytes()
            self.assertEqual(item["bytes"], len(bytes_reais))
            self.assertEqual(item["sha256"], hashlib.sha256(bytes_reais).hexdigest())
        self.assertEqual((dados["planta"]["largura"], dados["planta"]["altura"]), (2918, 3040))
        self.assertEqual(dados["convencaoEspacial"]["maxImageY"], 2795)
        self.assertEqual(dados["compatibilidade"], {"schemaBase": 4, "appMinimo": 1})

    def test_csv_alterado_muda_o_manifesto_e_reprova_a_conferencia(self):
        with CopiaDoProjeto() as raiz:
            antes = g.gerar(raiz)
            (raiz / g.MANIFESTO).write_bytes(antes)
            self.assertEqual(g.main(["--verificar", "--raiz", str(raiz)]), 0)
            alvo = raiz / g.PASTA / "pois.csv"
            alvo.write_bytes(alvo.read_bytes() + b"\n")
            self.assertNotEqual(g.gerar(raiz), antes)
            self.assertEqual(g.main(["--verificar", "--raiz", str(raiz)]), 1)

    def test_planta_ausente_e_erro(self):
        with CopiaDoProjeto() as raiz:
            antes = (raiz / g.MANIFESTO).read_bytes()
            (raiz / g.PLANTA).unlink()
            with self.assertRaises(g.ErroGeracao):
                g.gerar(raiz)
            self.assertEqual(g.main(["--raiz", str(raiz)]), 2)
            # Falhou: nada é gravado, o manifesto fica como estava.
            self.assertEqual((raiz / g.MANIFESTO).read_bytes(), antes)

    def test_csv_ausente_e_erro(self):
        with CopiaDoProjeto() as raiz:
            (raiz / g.PASTA / "arestas_geometria.csv").unlink()
            with self.assertRaises(g.ErroGeracao):
                g.gerar(raiz)


class TestApoio(unittest.TestCase):
    CINCO = ["P|PA0029", "P|PA0309", "P|PA0391", "P|PA0668", "P|PA0790"]

    def test_regras_locais_preservadas_do_manifesto(self):
        self.assertEqual(g.regras_locais(g.RAIZ), {"pontosLadoNaoConfirmado": self.CINCO})

    @unittest.skipUnless(TEM_PLANTA, "planta local ausente (fora do git)")
    def test_regras_locais_sem_manifesto_sao_as_da_revisao_1(self):
        with CopiaDoProjeto() as raiz:
            (raiz / g.MANIFESTO).unlink()
            self.assertEqual(g.regras_locais(raiz), {"pontosLadoNaoConfirmado": self.CINCO})
            self.assertEqual(g.gerar(raiz), g.gerar())

    @unittest.skipUnless(TEM_PLANTA, "planta local ausente (fora do git)")
    def test_regras_locais_do_manifesto_atual_prevalecem(self):
        with CopiaDoProjeto() as raiz:
            atual = json.loads((raiz / g.MANIFESTO).read_text(encoding="utf-8"))
            atual["regrasLocais"]["pontosLadoNaoConfirmado"] = ["P|PA0790", "P|PA0001"]
            (raiz / g.MANIFESTO).write_text(json.dumps(atual), encoding="utf-8")
            novo = json.loads(g.gerar(raiz))
            self.assertEqual(novo["regrasLocais"]["pontosLadoNaoConfirmado"], ["P|PA0001", "P|PA0790"])

    def test_png_invalido(self):
        with self.assertRaises(g.ErroGeracao):
            g.dimensoes_png(b"GIF89a" + b"\0" * 30)

    def test_max_image_y(self):
        self.assertEqual(g.max_image_y(b"id,y\nA,10\nB,25.5\n"), 25.5)
        self.assertEqual(g.max_image_y(b"id,y\nA,10\nB,25\n"), 25)


if __name__ == "__main__":
    unittest.main()
