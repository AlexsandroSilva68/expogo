"""Testes da montagem e certificação de pacotes (ADR-F53-001, Fase 5).

    python -m unittest discover -s tool/package -p "test_*.py" -v

Tudo em pastas temporárias; os assets certificados nunca são alterados.
"""
from __future__ import annotations

import hashlib
import json
import shutil
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))
sys.path.insert(0, str(AQUI.parent / "geometry_campaign"))
import gerar_manifesto as g  # noqa: E402
import montar_pacote as m  # noqa: E402

RAIZ = g.RAIZ
PLANTA = RAIZ / g.PLANTA
TEM_PLANTA = PLANTA.is_file()
REGRAS = json.loads((RAIZ / g.MANIFESTO).read_text(encoding="utf-8"))["regrasLocais"]


@unittest.skipUnless(TEM_PLANTA, "planta local ausente (fora do git)")
class Base(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="expogo_montagem_")
        self.tmp = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def entrada(self, nome="entrada", troca: dict | None = None) -> Path:
        """Cópia dos 6 CSVs do pacote atual, com [troca] (arquivo → função
        texto → texto) aplicada, mantendo CRLF."""
        destino = self.tmp / nome
        destino.mkdir()
        for arquivo in g.CSVS:
            dados = (RAIZ / g.PASTA / arquivo).read_bytes()
            if troca and arquivo in troca:
                dados = troca[arquivo](dados.decode("utf-8")).encode("utf-8")
            (destino / arquivo).write_bytes(dados)
        return destino

    def montar(self, entrada: Path, saida: str, **kw) -> Path:
        kw.setdefault("declarados", {})
        if "anterior" not in kw:
            kw.setdefault("regras", REGRAS)
        m.montar(entrada, PLANTA, self.tmp / saida, **kw)
        return self.tmp / saida

    def reprova(self, contem: str, funcao, *args, **kw):
        with self.assertRaises(m.Reprovado) as ctx:
            funcao(*args, **kw)
        self.assertTrue(any(contem in p for p in ctx.exception.problemas), ctx.exception.problemas)


class TestMontagem(Base):
    def test_revisao_1_reproduz_o_pacote_certificado(self):
        saida = self.montar(self.entrada(), "rev1")
        self.assertEqual((saida / g.MANIFESTO).read_bytes(), (RAIZ / g.MANIFESTO).read_bytes())
        for arquivo in g.CSVS:
            self.assertEqual((saida / g.PASTA / arquivo).read_bytes(),
                             (RAIZ / g.PASTA / arquivo).read_bytes(), arquivo)
        self.assertEqual((saida / g.PLANTA).read_bytes(), PLANTA.read_bytes())

    def test_deterministica(self):
        a = self.montar(self.entrada("e1"), "a")
        b = self.montar(self.entrada("e2"), "b")
        lista = lambda d: {p.relative_to(d).as_posix(): p.read_bytes() for p in d.rglob("*") if p.is_file()}
        self.assertEqual(lista(a), lista(b))

    def test_saida_existente_e_entrada_lf_sao_recusadas(self):
        (self.tmp / "ja").mkdir()
        self.reprova("já existe", self.montar, self.entrada(), "ja")
        lf = self.entrada("lf", {"pois.csv": lambda t: t.replace("\r\n", "\n")})
        self.reprova("CRLF", self.montar, lf, "x")
        self.assertFalse((self.tmp / "x").exists())

    def test_sem_regras_nem_anterior_e_recusado(self):
        with self.assertRaises(m.Reprovado):
            m.montar(self.entrada(), PLANTA, self.tmp / "s", declarados={})

    def test_revisao_1_nao_inventa_historico(self):
        self.reprova("nada é inventado", self.montar, self.entrada(), "h",
                     historico={"idsRetirados": ["POI999"], "idsReativados": []})


class TestCertificacao(Base):
    def setUp(self):
        super().setUp()
        self.pacote = self.montar(self.entrada(), "rev1")

    def copia(self) -> Path:
        destino = self.tmp / "copia"
        shutil.copytree(self.pacote, destino)
        return destino

    def manifesto(self, raiz: Path, mudar):
        caminho = raiz / g.MANIFESTO
        dados = json.loads(caminho.read_text(encoding="utf-8"))
        mudar(dados)
        caminho.write_text(json.dumps(dados), encoding="utf-8")

    def test_pacote_montado_e_certificado(self):
        self.assertEqual(m.certificar(self.pacote)["packageVersion"], 1)

    def test_planta_truncada_com_manifesto_coerente_e_recusada(self):
        """Auditoria INT-A: tamanho e hash batem, a imagem não."""
        c = self.copia()
        planta = c / g.PLANTA
        cortada = planta.read_bytes()[: planta.stat().st_size // 2]
        planta.write_bytes(cortada)
        self.manifesto(c, lambda d: d["planta"].update(
            bytes=len(cortada), sha256=hashlib.sha256(cortada).hexdigest()))
        self.reprova("planta", m.certificar, c)
        with self.assertRaises(g.ErroGeracao):
            g.dimensoes_png(cortada)

    def test_manifesto_com_estrutura_invalida_e_recusado_sem_excecao(self):
        """Auditoria INT-C: as mesmas regras do parser do app, antes de
        transformar `arquivos` em dicionário ou ler a planta."""
        casos = {
            "repetido": lambda d: d["arquivos"].append(d["arquivos"][0]),
            "booleano": lambda d: d["arquivos"][0].update(bytes=True),
            "sem chave": lambda d: d["arquivos"][0].pop("sha256"),
            "chave a mais": lambda d: d["arquivos"][0].update(extra=1),
            "não lista": lambda d: d.update(arquivos={"a": 1}),
            "não objeto": lambda d: d["arquivos"].__setitem__(0, "x"),
            "planta fora": lambda d: d["planta"].update(arquivo="assets/map/../../fora.png"),
        }
        for nome, mudar in casos.items():
            with self.subTest(nome):
                c = self.tmp / f"c_{abs(hash(nome))}"
                shutil.copytree(self.pacote, c)
                self.manifesto(c, mudar)
                self.reprova("manifesto:", m.certificar, c)

    def test_arquivo_ausente_ou_a_mais(self):
        c = self.copia()
        (c / g.PASTA / "pois.csv").unlink()
        self.reprova("arquivo ausente", m.certificar, c)
        c2 = self.tmp / "c2"
        shutil.copytree(self.pacote, c2)
        (c2 / g.PASTA / "extra.csv").write_bytes(b"x\r\n")
        self.reprova("arquivo a mais", m.certificar, c2)

    def test_hash_ou_tamanho_divergente(self):
        c = self.copia()
        alvo = c / g.PASTA / "arestas_geometria.csv"
        dados = bytearray(alvo.read_bytes())
        dados[-5] = ord("9") if dados[-5] != ord("9") else ord("8")
        alvo.write_bytes(bytes(dados))
        self.reprova("SHA-256 divergente", m.certificar, c)

    def test_planta_invalida_ou_com_outras_dimensoes(self):
        c = self.copia()
        (c / g.PLANTA).write_bytes(b"GIF89a" + b"\0" * 40)
        self.reprova("planta", m.certificar, c)
        c2 = self.tmp / "c2"
        shutil.copytree(self.pacote, c2)
        self.manifesto(c2, lambda d: d["planta"].update(largura=2917))
        self.reprova("imagem 2918 × 3040", m.certificar, c2)

    def test_esquema_ou_versao_minima_incompativel(self):
        c = self.copia()
        self.manifesto(c, lambda d: d["compatibilidade"].update(schemaBase=5))
        self.reprova("schemaBase", m.certificar, c)
        c2 = self.tmp / "c2"
        shutil.copytree(self.pacote, c2)
        self.manifesto(c2, lambda d: d["compatibilidade"].update(appMinimo=99))
        self.reprova("appMinimo", m.certificar, c2)

    def test_regras_espaciais(self):
        casos = {
            "fora do quadro": {"nos.csv": lambda t: t.replace(",1514,291,", ",9999,291,", 1)},
            "nó inexistente": {"arestas.csv": lambda t: t.replace("E0001,X|Rua 10|Avenida G", "E0001,X|INEXISTENTE", 1)},
            "ids duplicados": {"pois.csv": lambda t: t.replace("POI005,", "POI001,", 1)},
            "maxImageY": None,
        }
        for contem, troca in casos.items():
            with self.subTest(contem):
                if troca is None:
                    c = self.tmp / "mx"
                    shutil.copytree(self.pacote, c)
                    self.manifesto(c, lambda d: d["convencaoEspacial"].update(maxImageY=2820))
                    self.reprova(contem, m.certificar, c)
                else:
                    self.reprova(contem, self.montar, self.entrada(f"e_{abs(hash(contem))}", troca),
                                 f"s_{abs(hash(contem))}")


class TestHistorico(Base):
    """D3, com a revisão 1 montada como anterior. POI001 (credenciamento
    norte) só existe no catálogo: tirá-lo ou renomeá-lo não afeta o grafo."""

    def setUp(self):
        super().setUp()
        self.rev1 = self.montar(self.entrada("e1"), "rev1")

    sem_poi001 = {"pois.csv": lambda t: "".join(
        linha for linha in t.splitlines(keepends=True) if not linha.startswith("POI001,"))}

    def v2(self, nome="rev2", troca=None, **kw):
        return self.montar(self.entrada(f"e_{nome}", troca), nome, anterior=self.rev1,
                           declarados={"package_version": kw.pop("versao", 2)}, **kw)

    def test_revisao_posterior_sem_mudanca_de_lugares(self):
        self.assertEqual(m.certificar(self.v2(), anterior=self.rev1)["packageVersion"], 2)

    def test_versao_precisa_crescer(self):
        self.reprova("não é maior", self.v2, versao=1)

    def test_id_que_sai_precisa_ser_retirado(self):
        self.reprova("sem constar em idsRetirados", self.v2, troca=self.sem_poi001)
        v2 = self.v2("rev2b", troca=self.sem_poi001, historico={"idsRetirados": ["POI001"]})
        self.assertEqual(json.loads((v2 / g.MANIFESTO).read_text(encoding="utf-8"))["idsRetirados"], ["POI001"])

    def test_reativacao_so_com_historico_e_justificativa(self):
        v2 = self.v2(troca=self.sem_poi001, historico={"idsRetirados": ["POI001"]})
        # Volta na revisão 3 sem confirmação: reprovado (id retirado reutilizado).
        with self.assertRaises(m.Reprovado):
            m.montar(self.entrada("e3"), PLANTA, self.tmp / "rev3", anterior=v2,
                     declarados={"package_version": 3}, historico={"idsRetirados": ["POI001"]})
        # Com reativação: certificado.
        m.montar(self.entrada("e3b"), PLANTA, self.tmp / "rev3b", anterior=v2,
                 declarados={"package_version": 3},
                 historico={"idsRetirados": ["POI001"],
                            "idsReativados": [{"id": "POI001", "justificativa": "o credenciamento voltou"}]})
        # Reativar o que nunca foi retirado: reprovado.
        self.reprova("sem ter sido retirado", self.v2, "rev2x", historico={
            "idsRetirados": ["POI005"], "idsReativados": [{"id": "POI005", "justificativa": "x"}]})
        # O histórico é cumulativo: retirar da lista um id retirado antes.
        with self.assertRaises(m.Reprovado) as ctx:
            m.montar(self.entrada("e3c", self.sem_poi001), PLANTA, self.tmp / "rev3c", anterior=v2,
                     declarados={"package_version": 3})
        self.assertTrue(any("cumulativo" in p for p in ctx.exception.problemas))

    def test_mudanca_de_nome_exige_confirmacao(self):
        renomeia = {"pois.csv": lambda t: t.replace("CREDENCIAMENTO NORTE", "CREDENCIAMENTO PRINCIPAL", 1)}
        self.reprova("--confirmar-renome POI001", self.v2, troca=renomeia)
        self.v2("rev2b", troca=renomeia, renomes_confirmados=frozenset({"POI001"}))
        # Só acento, caixa ou espaços: não é mudança de nome.
        caixa = {"pois.csv": lambda t: t.replace("CREDENCIAMENTO NORTE", "Credenciamento  Norte", 1)}
        self.v2("rev2c", troca=caixa)


class TestConferirApk(Base):
    def apk(self, mudar=None) -> Path:
        """APK falso com os assets do pacote atual em `assets/flutter_assets/`."""
        self._n = getattr(self, "_n", 0) + 1
        destino = self.tmp / f"fake{self._n}.apk"
        manifesto = json.loads((RAIZ / g.MANIFESTO).read_text(encoding="utf-8"))
        itens = [a["caminho"] for a in manifesto["arquivos"]] + [manifesto["planta"]["arquivo"], g.MANIFESTO]
        with zipfile.ZipFile(destino, "w") as z:
            for rel in itens:
                dados = (RAIZ / rel).read_bytes()
                if mudar and rel in mudar:
                    dados = mudar[rel](dados)
                if dados is not None:
                    z.writestr("assets/flutter_assets/" + rel, dados)
        return destino

    def test_apk_conforme_ao_pacote_e_ao_lote(self):
        import conferir_apk as ca
        apk = str(self.apk())
        self.assertEqual(ca.conferir_pacote(apk), [])
        self.assertEqual(ca.conferir(apk, str(AQUI.parent / "geometry_campaign" / "lote_f51c2.json")), [])

    def test_apk_divergente_do_pacote(self):
        import conferir_apk as ca
        erros = ca.conferir_pacote(str(self.apk({f"{g.PASTA}/pois.csv": lambda d: d + b"x"})))
        self.assertTrue(any("pois.csv" in e for e in erros), erros)
        erros = ca.conferir_pacote(str(self.apk({g.PLANTA: lambda d: None})))
        self.assertTrue(any("ausente no APK" in e for e in erros), erros)
        erros = ca.conferir_pacote(str(self.apk({g.MANIFESTO: lambda d: d.replace(b'"packageVersion": 1', b'"packageVersion": 2')})))
        self.assertTrue(any("diferente da working tree" in e for e in erros), erros)
        self.assertEqual(hashlib.sha256((RAIZ / g.MANIFESTO).read_bytes()).hexdigest()[:8], "de4d96fc")

    def test_main_exige_o_pacote_quando_o_apk_o_traz_ou_quando_pedido(self):
        import contextlib
        import io

        import conferir_apk as ca
        sem_manifesto = str(self.apk({g.MANIFESTO: lambda d: None}))
        divergente = str(self.apk({f"{g.PASTA}/pois.csv": lambda d: d + b"x"}))
        with contextlib.redirect_stdout(io.StringIO()):
            # APK anterior à Fase 1: só o lote (preserva as campanhas).
            self.assertEqual(ca.main([sem_manifesto]), 0)
            self.assertEqual(ca.main([sem_manifesto, "--pacote"]), 1)
            self.assertEqual(ca.main([sem_manifesto, "--sem-lote"]), 1)
            # APK com o manifesto: a conferência do pacote é obrigatória.
            self.assertEqual(ca.main([str(self.apk())]), 0)
            self.assertEqual(ca.main([str(self.apk()), "--sem-lote"]), 0)
            self.assertEqual(ca.main([divergente, "--sem-lote"]), 1)


if __name__ == "__main__":
    unittest.main()


def _png_indexado(plte: bytes, *, filtro: int = 0, cor: int = 3, depois: bool = False) -> bytes:
    import struct
    import zlib

    def bloco(tipo: bytes, corpo: bytes) -> bytes:
        return (struct.pack(">I", len(corpo)) + tipo + corpo
                + struct.pack(">I", zlib.crc32(tipo + corpo) & 0xFFFFFFFF))

    dados = b"".join(bytes([filtro, 0]) for _ in range(4))  # 8 × 4, 1 bit
    paleta = bloco(b"PLTE", plte)
    return (b"\x89PNG\r\n\x1a\n" + bloco(b"IHDR", struct.pack(">IIBBBBB", 8, 4, 1, cor, 0, 0, 0))
            + (b"" if depois else paleta) + bloco(b"IDAT", zlib.compress(dados))
            + (paleta if depois else b"") + bloco(b"IEND", b""))


class TestValidadores(unittest.TestCase):
    """Correção final das auditorias: paleta do PNG e data do manifesto
    (sem depender da planta local)."""

    def test_png_indexado(self):
        self.assertEqual(g.dimensoes_png(_png_indexado(b"\0\0\0\xff\xff\xff")), (8, 4))
        for nome, png in {
            "paleta vazia": _png_indexado(b""),
            "bytes soltos": _png_indexado(b"\0\0\0\xff"),
            "acima de 2^bits": _png_indexado(bytes(27)),
            "PLTE depois do IDAT": _png_indexado(b"\0\0\0", depois=True),
            "PLTE em cinza": _png_indexado(b"\0\0\0", cor=0),
            "filtro inválido": _png_indexado(b"\0\0\0", filtro=7),
        }.items():
            with self.subTest(nome), self.assertRaises(g.ErroGeracao):
                g.dimensoes_png(png)

    def test_data_publicado_em(self):
        for data in ("2024-02-29", "2000-02-29", "2026-10-20", "2026-12-31"):
            self.assertTrue(m._data_valida(data), data)
        for data in ("2026-02-31", "2023-02-29", "1900-02-29", "2026-13-01", "2026-00-10",
                     "2026-01-00", "2026-1-01", "2026-01-01\n", "٢٠٢٦-٠١-٠١", ""):
            self.assertFalse(m._data_valida(data), repr(data))
