"""Testes da campanha F5.1C.1 (topologia crítica), encadeada sobre a F5.1B.1.

    python -m unittest discover -s tool/geometry_campaign -p "test_campaign_f51c1.py"

Escrevem só em cópias temporárias da baseline pós-M2 (do Git) com as campanhas
anteriores aplicadas; a working tree é só lida.
"""
from __future__ import annotations

import contextlib
import copy
import io
import json
import os
import shutil
import sys
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'approach_audit'))

import campaign as C  # noqa: E402
import conferir_apk as APK  # noqa: E402
import gerar_lote_f51c1 as G  # noqa: E402
import pos_m2_fixture as POS  # noqa: E402
import validar_planta as V  # noqa: E402
from test_campaign import HEADER_ONLY, fpath, sha, working_tree_hashes  # noqa: E402

MANIFEST = os.path.join(HERE, 'lote_f51c1.json')
F51B1 = os.path.join(HERE, 'lote_f51b1.json')
F51B = os.path.join(HERE, 'lote_f51b.json')
F51A = os.path.join(HERE, 'lote_f51a.json')
M323B = os.path.join(HERE, 'lote_m323b.json')
F51C2 = os.path.join(HERE, 'lote_f51c2.json')

NO_FALSO = 'X|Rua 16|Avenida Q'
CABECA = 'X|Avenida Q|Fim norte'
REMOVIDAS = {'E0068', 'E0139', 'E0464', 'E1503', 'E1850', 'E0022', 'E0467', 'E1847', 'E1848', 'E2066',
             'E2067', 'E1270'}
ADICIONADAS = {
    'E2135': ('P|PA0490', 'X|Rua 13|Avenida R', '59.5', 'ACESSO', 'Avenida R'),
    'E2136': ('P|PA0490', 'X|Rua 12|Avenida R', '56.5', 'ACESSO', 'Avenida R'),
    'E2137': ('X|Rua 15|Avenida Q', CABECA, '93', 'CORREDOR', 'Avenida Q'),
    'E2138': ('P|PA0088', CABECA, '32.0', 'ACESSO', 'Avenida Q'),
    'E2139': ('P|PA0780', CABECA, '89.0', 'ACESSO', 'Avenida Q'),
    'E2140': ('W|WC007', CABECA, '149', 'ACESSO_WC', 'Avenida Q'),
    'E2141': ('W|WC008', CABECA, '149', 'ACESSO_WC', 'Avenida Q'),
}
JMD = (2505, 34, 2533, 295)
WC_JK = (1532, 736, 1615, 911)


def baseline_copy() -> str:
    """Pós-M2 (do Git) + traçado vazio do M3.2.3A + M3.2.3B + F5.1A + F5.1B + F5.1B.1."""
    root = POS.make_copy()
    with open(fpath(root, C.GEOMETRIA), 'wb') as f:
        f.write(HEADER_ONLY)
    for m in (M323B, F51A, F51B, F51B1):
        C.commit(C.prepare(C.load_manifest(m), root, 'apply'))
    return root


def operacional_ate_f51c1() -> str:
    """Cópia da base operacional (working tree) com a campanha seguinte,
    F5.1C.2, revertida: é a base operacional no fim da F5.1C.1. A working tree
    só é lida."""
    op = POS.make_copy()
    for rel in C.ALL_FILES:
        shutil.copyfile(fpath(C.PROJECT_ROOT, rel), fpath(op, rel))
    C.commit(C.prepare(C.load_manifest(F51C2), op, 'revert'))
    return op


def all_bytes(root) -> dict:
    return {rel: open(fpath(root, rel), 'rb').read() for rel in C.ALL_FILES}


def cruza(pts, box) -> bool:
    """Algum ponto do percurso (amostrado a cada unidade) cai dentro de [box]."""
    x0, y0, x1, y1 = box
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        n = int(abs(bx - ax) + abs(by - ay))
        for k in range(n + 1):
            x = ax + (bx - ax) * k / max(n, 1)
            y = ay + (by - ay) * k / max(n, 1)
            if x0 <= x <= x1 and y0 <= y <= y1:
                return True
    return False


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.wt = working_tree_hashes()
        cls.man = C.load_manifest(MANIFEST)
        cls.f51b1 = C.load_manifest(F51B1)

    @classmethod
    def tearDownClass(cls):
        assert working_tree_hashes() == cls.wt, 'WORKING TREE ALTERADA POR TESTE'

    def setUp(self):
        self.root = baseline_copy()
        self.addCleanup(shutil.rmtree, self.root, True)

    def applied_copy(self):
        C.commit(C.prepare(self.man, self.root, 'apply'))
        return self.root

    def base(self, root=None):
        return C.parse(C.read_files(root or self.root))

    def mutated(self, mut):
        m = copy.deepcopy(self.man)
        mut(m)
        return m


# ---------------------------------------------------------------------------
class Manifesto(Base):
    def test_completo_e_coerente(self):
        m = self.man
        self.assertEqual(m['campanha'], 'F5.1C.1')
        self.assertEqual(m['baseline']['campanha_anterior'], 'F5.1B.1')
        self.assertEqual(m['baseline']['sha256'], self.f51b1['saida']['sha256'])
        self.assertEqual(m['contagens'], {
            'cruzamentos': 0, 'pontos_aproximacao': 1, 'arestas_incidentes': 0, 'pesos_alterados': 0,
            'pesos_corredor': 0, 'pesos_acesso': 0, 'arestas_com_geometria': 1, 'arestas_removidas': 12,
            'arestas_adicionadas': 7, 'deslocamentos_x': 1, 'nos_adicionados': 1, 'nos_removidos': 1,
            'lados_alterados': 1})
        self.assertEqual({e['id'] for e in m['arestas_removidas']}, REMOVIDAS)
        self.assertEqual({e['id']: (e['linha']['origem'], e['linha']['destino'], e['linha']['peso'],
                                    e['linha']['tipo'], e['linha']['via']) for e in m['arestas_adicionadas']},
                         ADICIONADAS)
        self.assertEqual([e['id'] for e in m['nos_removidos']], [NO_FALSO])
        self.assertEqual([e['id'] for e in m['nos_adicionados']], [CABECA])
        self.assertEqual([n['id'] for n in m['nos']], ['P|PA0780'])
        self.assertEqual({r['id']: r['lado_depois'] for r in m['referencias_alteradas']},
                         {'P|PA0780': 'Leste (voltado para a Avenida Q)'})
        self.assertEqual([(d['parado'], d['movidos']) for d in m['desempilhados']], [('P|PA0088', ['P|PA0780'])])

    def test_escopo_fechado(self):
        # Só os três problemas de topologia crítica. Nada das subfases .2/.3/.4.
        tocados = ({e['linha']['origem'] for e in self.man['arestas_removidas']}
                   | {e['linha']['destino'] for e in self.man['arestas_removidas']}
                   | {e['linha']['origem'] for e in self.man['arestas_adicionadas']}
                   | {n['id'] for n in self.man['nos']})
        self.assertEqual(tocados, {
            'X|Rua 12|Avenida J', 'X|Rua 12|Avenida K',                       # A
            'X|Rua 16|Avenida P', NO_FALSO, 'X|Rua 15|Avenida Q', 'P|PA0086',  # B
            'P|PA0607', 'P|PA0781', 'P|PA0088', 'P|PA0780', 'W|WC007', 'W|WC008',
            'P|PA0490', 'X|Rua 14|Avenida R',                                  # C
        })
        protegidos = set(self.f51b1['protegidos']['nos']) | set(self.f51b1['protegidos']['arestas'])
        self.assertFalse(tocados & protegidos)
        self.assertFalse(REMOVIDAS & protegidos)

    def test_posicoes_derivadas_das_medidas(self):
        n = self.man['nos'][0]
        self.assertEqual((n['x_antes'], n['y_antes'], n['x_depois'], n['y_depois']), ('2594', '352.0', '2540', '285.0'))
        self.assertEqual(G.PA0780_XY, (G.JMD_FACE_LESTE + G.DIST_FACHADA, 285))
        self.assertEqual(G.JMD_FACE_LESTE, JMD[2])
        cab = self.man['nos_adicionados'][0]['linha']
        self.assertEqual((cab['tipo'], cab['x'], cab['y'], cab['rua'], cab['avenida']),
                         ('CRUZAMENTO', '2594', '320', '', 'Avenida Q'))
        geo = {e['id']: e['geometria'] for e in self.man['arestas_adicionadas']}
        self.assertEqual({k: g for k, g in geo.items() if g}, {'E2139': [[2560, 285], [2560, 320]]})

    def test_protegidos_herdados_intactos(self):
        self.assertEqual(self.man['protegidos'], self.f51b1['protegidos'])
        self.assertNotIn('protegidos_movidos', self.man)

    def test_gerador_reproduz_o_manifesto(self):
        with open(MANIFEST, encoding='utf-8') as f:
            esperado = json.load(f)
        self.assertEqual(G.gerar(self.root), esperado)
        self.assertEqual(G.gerar(C.PROJECT_ROOT), esperado)


class Derivacao(Base):
    def assert_derive_recusa(self, mut, padrao):
        with self.assertRaisesRegex(C.CampaignError, padrao):
            C.derive(self.mutated(mut), self.base())

    def test_derivacao_recalcula_tudo(self):
        self.assertEqual(C.derive(self.man, self.base())['contagens'], self.man['contagens'])

    def _adicionada(self, m, eid):
        return next(e for e in m['arestas_adicionadas'] if e['id'] == eid)

    def test_peso_errado_recusado(self):
        self.assert_derive_recusa(lambda m: self._adicionada(m, 'E2135')['linha'].update(peso='60.5'),
                                  'L1 recalculado')

    def test_gancho_sem_tracado_vira_diagonal(self):
        self.assert_derive_recusa(lambda m: self._adicionada(m, 'E2139').update(geometria=[]), 'diagonal')

    def test_no_falso_nao_sai_com_aresta_restante(self):
        self.assert_derive_recusa(lambda m: m.update(arestas_removidas=[
            e for e in m['arestas_removidas'] if e['id'] != 'E2066']), 'ainda tem arestas')

    def test_jmd_sem_declarar_desempilhamento(self):
        self.assert_derive_recusa(lambda m: m.update(desempilhados=[]), 'coincide')

    def test_aresta_para_o_no_removido(self):
        self.assert_derive_recusa(lambda m: self._adicionada(m, 'E2137')['linha'].update(destino=NO_FALSO),
                                  'inexistente')


class ApplyRevert(Base):
    def test_apply_produz_a_saida_do_manifesto(self):
        self.applied_copy()
        self.assertEqual({rel: sha(fpath(self.root, rel)) for rel in C.ALL_FILES}, self.man['saida']['sha256'])
        self.assertEqual(C.status(self.man, self.root), C.APLICADO)
        self.assertEqual(C.residues(self.root), [])

    def test_topologia_resultante(self):
        antes = self.base()
        self.applied_copy()
        depois = self.base()
        self.assertEqual(set(antes.edges) - set(depois.edges), REMOVIDAS)
        self.assertEqual(set(depois.edges) - set(antes.edges), set(ADICIONADAS))
        self.assertEqual((len(antes.edges), len(depois.edges)), (2117, 2112))
        self.assertEqual(set(antes.nodes) - set(depois.nodes), {NO_FALSO})
        self.assertEqual(set(depois.nodes) - set(antes.nodes), {CABECA})
        self.assertEqual(len(depois.nodes), 1100)
        self.assertEqual(list(depois.edges), sorted(depois.edges))
        # Só o PA0780 muda de posição e lado; o resto dos nós, byte a byte.
        for nid in set(antes.nodes) & set(depois.nodes) - {'P|PA0780'}:
            self.assertEqual(antes.nodes[nid], depois.nodes[nid], nid)

    def test_reaplicacao_e_revert_sem_aplicacao_recusados(self):
        with self.assertRaisesRegex(C.CampaignError, 'não está aplicada'):
            C.prepare(self.man, self.root, 'revert')
        self.applied_copy()
        with self.assertRaisesRegex(C.CampaignError, 'já aplicada'):
            C.prepare(self.man, self.root, 'apply')

    def test_apply_revert_volta_byte_a_byte_a_f51b1(self):
        original = all_bytes(self.root)
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(all_bytes(self.root), original)   # os quatro arquivos
        self.assertEqual({rel: sha(fpath(self.root, rel)) for rel in C.ALL_FILES}, self.f51b1['saida']['sha256'])

    def test_cadeia_completa_volta_ao_pos_m2(self):
        self.applied_copy()
        for m in (MANIFEST, F51B1, F51B, F51A, M323B):
            C.commit(C.prepare(C.load_manifest(m), self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, C.NOS)), POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(sha(fpath(self.root, C.ARESTAS)), POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(open(fpath(self.root, C.GEOMETRIA), 'rb').read(), HEADER_ONLY)

    def test_campanha_anterior_nao_reverte_por_baixo(self):
        self.applied_copy()
        with self.assertRaises(C.CampaignError):
            C.prepare(self.f51b1, self.root, 'revert')

    def test_reverter_ate_reconstroi_em_memoria(self):
        self.applied_copy()
        b = C.reverter_ate(self.base(), self.f51b1['saida']['sha256'])
        self.assertEqual(b.hashes_of(C.ALL_FILES), self.f51b1['saida']['sha256'])


class BaseOperacional(Base):
    """A working tree é pós-M2 + M3.2.3B + F5.1A + F5.1B + F5.1B.1 + F5.1C.1 (+ F5.1C.2,
    encadeada — ver test_campaign_f51c2.py). Só leitura; a F5.1C.2 é revertida
    numa cópia (``self.op``)."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.op = operacional_ate_f51c1()

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.op, True)
        super().tearDownClass()

    def test_working_tree_e_a_cadeia_ate_f51c1(self):
        self.applied_copy()
        for rel in C.ALL_FILES:
            with self.subTest(rel=rel):
                self.assertEqual(sha(fpath(self.root, rel)), sha(fpath(self.op, rel)))
        self.assertEqual(C.status(self.man, self.op), C.APLICADO)

    def test_validate_da_working_tree(self):
        r = C.validate(self.man, self.op)
        self.assertEqual(r['estado'], C.APLICADO)
        self.assertEqual(r['contagens'], self.man['contagens'])

    def test_working_tree_sem_residuo(self):
        self.assertEqual(C.residues(C.PROJECT_ROOT), [])

    def test_nenhuma_aresta_passa_por_cima_de_cruzamento(self):
        """A E1270 (CLINK, por cima da Rua 13 x R) era a última; não resta nenhuma."""
        base = C.parse(C.read_files(self.op))
        _, geo = V.carregar(self.op)
        cruz = {(float(n['x']), float(n['y'])): k for k, n in base.nodes.items() if n['tipo'] == 'CRUZAMENTO'}
        achadas = set()
        for eid, e in base.edges.items():
            pts = V.percurso(base, geo, eid)
            for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
                for (cx, cy), cid in cruz.items():
                    if cid in (e['origem'], e['destino']):
                        continue
                    if (x0 == x1 == cx and min(y0, y1) < cy < max(y0, y1)) or \
                            (y0 == y1 == cy and min(x0, x1) < cx < max(x0, x1)):
                        achadas.add((eid, cid))
        self.assertEqual(achadas, set())

    def test_nenhuma_linha_atravessa_o_wc_jk_nem_o_jmd(self):
        base = C.parse(C.read_files(self.op))
        _, geo = V.carregar(self.op)
        for eid in base.edges:
            pts = V.percurso(base, geo, eid)
            with self.subTest(eid=eid):
                self.assertFalse(cruza(pts, WC_JK))
                self.assertFalse(cruza(pts, JMD))

    def test_apk_da_f51c1_certifica_com_o_proprio_manifesto(self):
        path = os.path.join(self.root, 'teste.apk')
        with zipfile.ZipFile(path, 'w') as z:
            for rel in C.ALL_FILES:
                z.writestr(APK.PREFIXO + rel, open(fpath(self.op, rel), 'rb').read())
        self.assertEqual(APK.conferir(path, MANIFEST, root=self.op), [])
        with contextlib.redirect_stdout(io.StringIO()):
            # Padrão (lote_f51c2.json, a versão em teste): um APK da F5.1C.1 não vale.
            self.assertEqual(APK.main([path]), 1)
            self.assertEqual(APK.main([path, '--manifesto', F51B1]), 1)


# ---------------------------------------------------------------------------
@unittest.skipUnless(V.planta_disponivel(), 'planta de referência local ausente (fora do git)')
class ContraAPlanta(Base):
    """Conferência local contra a planta oficial: só onde a PNG existe."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.planta = V.Planta()

    def test_rua12_jk_bloqueada_pelo_wc(self):
        p = self.planta
        # Em y 797: piso até 1531, WC (branco) 1532-1615, piso desde 1616.
        self.assertEqual(p.classe(1531, 797), '.')
        self.assertTrue(all(p.classe(x, 797) == 'W' for x in range(1533, 1615)))
        self.assertEqual(p.classe(1616, 797), '.')
        # O bloco vai da RESIMETAL até a Rua 11 (coluna x 1573). Dentro dele só
        # há a divisória fina entre os sanitários (y ~819-827): nenhuma faixa
        # de piso com mais de 4 px — não é passagem.
        corrida = maior = 0
        for y in range(736, 912):
            corrida = corrida + 1 if p.classe(1573, y) == '.' else 0
            maior = max(maior, corrida)
        self.assertLessEqual(maior, 4)
        # Contornos: Rua 13 (y 681) e Rua 11 (y 930) com piso contínuo de J a K.
        for y in (681, 930):
            self.assertTrue(all(p.classe(x, y) == '.' for x in range(1514, 1637)), y)

    def test_rua16_termina_no_jmd_e_falso_cruzamento_fora_da_parede(self):
        p = self.planta
        self.assertTrue(all(p.classe(x, 291) == 'S' for x in range(JMD[0], JMD[2] + 1)))
        self.assertEqual(p.classe(2503, 291), '.')
        self.assertEqual(p.classe(2594, 291), 'W')            # o nó falso ficava fora da parede
        self.assertEqual(p.classe(2594, 301), 'W')
        self.assertEqual(p.classe(2594, 302), '.')            # a Avenida Q começa em y 302
        # Fim norte da Avenida Q (2594, 320): no piso, a 14 px da parede.
        self.assertTrue(all(p.classe(x, 320) == '.' for x in range(2544, 2609)))
        self.assertNotEqual(p.classe(2609, 320), '.')

    def test_jmd_encarado_pela_face_leste(self):
        caixa, d = self.planta.fachada(2540, 285, 'Leste (voltado para a Avenida Q)')
        self.assertEqual(d, 7)                                 # 7 px até o preenchimento do JMD (x 2533)
        self.assertEqual((caixa[0], caixa[2]), (JMD[0], JMD[2]))

    def test_percursos_novos_so_em_piso(self):
        self.applied_copy()
        base, geo = V.carregar(self.root)
        # Os acessos dos WC externos (WC007/WC008) seguem a mesma reta de antes
        # (x 2594, para fora da parede): não são percurso novo.
        for eid in sorted(set(ADICIONADAS) - {'E2140', 'E2141'}):
            pts = V.percurso(base, geo, eid)
            with self.subTest(eid=eid):
                for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
                    n = int(abs(x1 - x0) + abs(y1 - y0))
                    for k in range(n + 1):
                        x = round(x0 + (x1 - x0) * k / max(n, 1))
                        y = round(y0 + (y1 - y0) * k / max(n, 1))
                        self.assertNotIn(self.planta.classe(x, y), ('S', 'W'), (eid, x, y))

    def test_wc_externos_mesma_reta(self):
        self.applied_copy()
        base, geo = V.carregar(self.root)
        for eid in ('E2140', 'E2141'):
            pts = V.percurso(base, geo, eid)
            self.assertEqual({p[0] for p in pts}, {2594.0})

    def test_validador_sem_alertas_novos(self):
        antes = V.conferir(self.root, self.planta)
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        # Saem os 4 alertas da Rua 16 (JMD); ficam só os da "Rua 6" fantasma (F5.1C.3).
        self.assertEqual(antes['sinalizadas'] - depois['sinalizadas'], {'E0139', 'E0464', 'E1503', 'E1850'})
        self.assertEqual(depois['sinalizadas'], {'E1621', 'E1859', 'E0350'})
        self.assertEqual(max(depois['com_tracado'].values()), 0)


if __name__ == '__main__':
    unittest.main()
