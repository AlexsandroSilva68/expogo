"""Testes do lote F5.1B.1 (correções da validação física da Ala Leste, depois
do teste no Android) e da extensão de topologia da ferramenta: mudança de x,
remoção e adição de arestas, desempilhamento declarado e aresta empilhada.

Toda escrita acontece em CÓPIAS temporárias. A baseline da F5.1B.1 é
reconstruída do Git — fixture pós-M2 + traçado vazio do M3.2.3A + M3.2.3B +
F5.1A + F5.1B aplicadas pela própria ferramenta — e nunca é a working tree, que
só é LIDA nos testes de integridade operacional.

A conferência contra a planta (PNG local, fora do git) roda só onde ela existe.

    python -m unittest discover -s tool/geometry_campaign -p "test_*.py" -v
"""
from __future__ import annotations

import contextlib
import copy
import io
import json
import os
import shutil
import subprocess
import sys
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'approach_audit'))

import campaign as C  # noqa: E402
import conferir_apk as APK  # noqa: E402
import gerar_lote_f51b1 as G  # noqa: E402
import pos_m2_fixture as POS  # noqa: E402
import validar_planta as V  # noqa: E402
from test_campaign import HEADER_ONLY, XLSX, edit_csv_field, fpath, hashes, sha, working_tree_hashes  # noqa: E402

MANIFEST = os.path.join(HERE, 'lote_f51b1.json')
F51C1 = os.path.join(HERE, 'lote_f51c1.json')
F51C2 = os.path.join(HERE, 'lote_f51c2.json')
F51B = os.path.join(HERE, 'lote_f51b.json')
F51A = os.path.join(HERE, 'lote_f51a.json')
M323B = os.path.join(HERE, 'lote_m323b.json')
SCRIPT = os.path.join(HERE, 'campaign.py')

# Decisões verificadas (coordenadas de imagem). Ponto de rua: centro da
# fachada x eixo do corredor; ponto de avenida: eixo x centro da fachada.
POSICOES = {
    'P|PA0254': ('2728', '482.0'),     # CLEAN TECH, Avenida R: posição mantida, só o lado muda
    'P|PA0080': ('2772.0', '930'),     # FU XING, Rua 11 a leste de R
    'P|PA0081': ('2772.0', '1197'),    # FU XING, Rua 10 a leste de R
    'P|PA0112': ('2772.0', '1197'),    # LP HOUSE, Rua 10 a leste de R
    'P|PA0123': ('2772.0', '1411'),    # MAXEB, Rua 9 a leste de R
    'P|PA0862': ('2772.0', '1462'),    # TT BRASIL, Rua 9 a leste de R, 7 px da própria fachada
    'P|PA0841': ('2772.0', '1880'),    # SAKÕES, Rua 7 a leste de R
    'P|PA0379': ('2773.0', '2062'),    # RIO DE OURO, Rua 6 a leste de R (faixa 2048-2077)
    'P|PA0378': ('2773.0', '2321'),    # RIO DE OURO, Rua 4 a leste de R
    'P|PA0783': ('2728.0', '1727'),    # L&T, fim da Rua 8 (esquina)
    'P|PA0784': ('2728', '1743.5'),    # L&T, Avenida R
    'P|PA0113': ('2728', '1251.0'),    # LP HOUSE, Avenida R
    'P|PA0124': ('2728', '1322.0'),    # MAXEB, Avenida R
    'P|PA0405': ('2594', '1251.0'),    # TOP ÚTIL, Avenida Q
    'P|PA0406': ('2705', '1251.0'),    # TOP ÚTIL, Avenida R, 7 px da própria fachada
    'P|PA0681': ('2594', '1343.0'),    # ALLMIX, Avenida Q
    'P|PA0682': ('2705', '1343.0'),    # ALLMIX, Avenida R, 7 px da própria fachada
    'P|PA0255': ('2686.0', '413'),     # CLEAN TECH, fim da Rua 15 (entre a entrada do vão e a fachada)
    'P|PA0256': ('2706.0', '551'),     # CLEAN TECH, centro da fachada sul (Rua 14)
}
REMOVIDAS_TOPOLOGIA = {'E0054', 'E0802', 'E0286', 'E0799', 'E0115', 'E1123', 'E0803', 'E0801'}
REMOVIDAS = REMOVIDAS_TOPOLOGIA | {'E0451', 'E0453', 'E0515', 'E0537', 'E2009', 'E1046', 'E1048', 'E1853', 'E1967'}
ADICIONADAS = {'E2128', 'E2129', 'E2130', 'E2131', 'E2132', 'E2133', 'E2134'}
NO_FALSO = 'X|Rua 15|Avenida R'
JUNCAO = 'X|Rua 14|Passagem NIX-CLEAN'
ENTRADA = 'X|Rua 15|Passagem NIX-CLEAN'
PASSAGEM = 'Passagem entre NIX HOUSE e CLEAN TECH'
# Ajuste à própria fachada (F5.1B.1 final): no eixo da avenida/rua o ponto
# ficava mais perto do stand vizinho; vai a 7 px da própria fachada (a mesma
# folga do eixo da Avenida R à coluna leste), ainda no piso.
AJUSTADOS = {'P|PA0406': 'x', 'P|PA0682': 'x', 'P|PA0862': 'y'}
LADOS = {'P|PA0254': ('Oeste (voltado para a Avenida R)', 'Leste (voltado para a Avenida R)'),
         'P|PA0255': ('Norte (voltado para a Rua 15)', 'Oeste (voltado para a Rua 15)')}


def core(h: dict) -> dict:
    return {k: v for k, v in h.items() if k in C.FILES}


def all_bytes(root) -> dict:
    return {rel: open(fpath(root, rel), 'rb').read() for rel in C.ALL_FILES}
COLUNA_LESTE = ['P|PA0080', 'P|PA0081', 'P|PA0112', 'P|PA0123', 'P|PA0862', 'P|PA0841', 'P|PA0379', 'P|PA0378']


def baseline_copy() -> str:
    """Pós-M2 (do Git) + traçado vazio do M3.2.3A + M3.2.3B + F5.1A + F5.1B."""
    root = POS.make_copy()
    with open(fpath(root, C.GEOMETRIA), 'wb') as f:
        f.write(HEADER_ONLY)
    for m in (M323B, F51A, F51B):
        C.commit(C.prepare(C.load_manifest(m), root, 'apply'))
    return root


def operacional_ate_f51b1() -> str:
    """Cópia da base operacional (working tree) com as campanhas seguintes,
    F5.1C.2 e F5.1C.1, revertidas: é a base operacional no fim da F5.1B.1. A working tree
    só é lida."""
    op = POS.make_copy()
    for rel in C.ALL_FILES:
        shutil.copyfile(fpath(C.PROJECT_ROOT, rel), fpath(op, rel))
    for manifesto in (F51C2, F51C1):
        C.commit(C.prepare(C.load_manifest(manifesto), op, 'revert'))
    return op


def edge_line(root, eid) -> bytes:
    for line in open(fpath(root, C.ARESTAS), 'rb').read().split(b'\r\n'):
        if line.startswith(eid.encode() + b','):
            return line
    return b''


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.wt = working_tree_hashes()
        cls.man = C.load_manifest(MANIFEST)
        cls.f51b = C.load_manifest(F51B)
        cls.f51a = C.load_manifest(F51A)
        cls.m323b = C.load_manifest(M323B)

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
        self.assertEqual(m['campanha'], 'F5.1B.1')
        self.assertEqual(m['contagens'], {
            'cruzamentos': 0, 'pontos_aproximacao': 19, 'arestas_incidentes': 25, 'pesos_alterados': 24,
            'pesos_corredor': 0, 'pesos_acesso': 24, 'arestas_com_geometria': 6, 'arestas_removidas': 17,
            'arestas_adicionadas': 7, 'deslocamentos_x': 13, 'nos_adicionados': 2, 'nos_removidos': 1,
            'lados_alterados': 2})
        self.assertEqual([e['id'] for e in m['nos_removidos']], [NO_FALSO])
        self.assertEqual([e['id'] for e in m['nos_adicionados']], [ENTRADA, JUNCAO])
        self.assertEqual({r['id']: (r['lado_antes'], r['lado_depois']) for r in m['referencias_alteradas']}, LADOS)
        self.assertEqual(set(m['baseline']['sha256']), set(C.ALL_FILES))
        self.assertEqual(sorted(n['id'] for n in m['nos']), sorted(POSICOES))
        self.assertEqual({e['id'] for e in m['arestas_removidas']}, REMOVIDAS)
        self.assertEqual({e['id'] for e in m['arestas_adicionadas']}, ADICIONADAS)
        self.assertEqual([e['id'] for e in m['arestas_empilhadas']], ['E1854'])

    def test_posicoes_decididas(self):
        for n in self.man['nos']:
            with self.subTest(n=n['id']):
                x, y = POSICOES[n['id']]
                self.assertEqual(n['y_depois'], y)
                self.assertEqual(n.get('x_depois', n['identidade'].get('x')), x)

    def test_regra_de_derivacao_das_coordenadas(self):
        # As coordenadas vêm das caixas medidas, não são digitadas.
        for pa, (est, rua, _, _) in G.PONTOS_RUA_LESTE.items():
            x0, _, x1, _ = G.ESTANDES[est]
            with self.subTest(pa=pa):
                self.assertEqual(float(POSICOES['P|' + pa][0]), round((x0 + x1) / 2))
                y0, y1, eixo = G.CORREDORES[rua]
                self.assertTrue(y0 <= eixo <= y1)
                if 'P|' + pa in AJUSTADOS:
                    # Fachada norte da TT BRASIL menos a folga, dentro da faixa da Rua 9.
                    self.assertEqual(float(POSICOES['P|' + pa][1]), G.ESTANDES[est][1] - G.DIST_FACHADA)
                    self.assertTrue(y0 <= float(POSICOES['P|' + pa][1]) <= y1)
                else:
                    self.assertEqual(float(POSICOES['P|' + pa][1]), eixo)
        for pa, (est, _) in G.PONTOS_AVENIDA.items():
            _, y0, _, y1 = G.ESTANDES[est]
            self.assertEqual(float(POSICOES['P|' + pa][1]), (y0 + y1) / 2, pa)
            if 'P|' + pa in AJUSTADOS:
                # Fachada leste do stand Q-R (2698) mais a folga: 2705, no piso da Avenida R (2700-2734).
                self.assertEqual(float(POSICOES['P|' + pa][0]), G.ESTANDES[est][2] + G.DIST_FACHADA, pa)
        self.assertEqual(G.DIST_FACHADA, 7)
        self.assertEqual(float(POSICOES['P|PA0255'][0]), G.centro(G.PASSAGEM_X, G.ESTANDES['CLEAN TECH'][0]))

    def test_coluna_leste_sem_ligacao_com_a_avenida_q(self):
        for e in self.man['arestas_removidas']:
            if e['id'] in REMOVIDAS_TOPOLOGIA:
                continue
            with self.subTest(e=e['id']):
                self.assertIn(e['linha']['origem'], COLUNA_LESTE + ['P|PA0783'])
                self.assertTrue(e['linha']['destino'].endswith('|Avenida Q'))

    def test_topologia_da_passagem(self):
        add = {e['id']: e['linha'] for e in self.man['arestas_adicionadas']}
        geo = {e['id']: e['geometria'] for e in self.man['arestas_adicionadas']}
        # A passagem tem identidade própria (via) e dois nós estruturais de
        # circulação — entrada (fim da Rua 15) e junção (Rua 14) —, ambos sem
        # avenida: não selecionáveis e não se passam por rua x avenida.
        self.assertEqual({k: (v['origem'], v['destino'], v['peso'], v['tipo'], v['via']) for k, v in add.items()}, {
            'E2128': ('X|Rua 15|Avenida Q', ENTRADA, '87', 'CORREDOR', 'Rua 15'),
            'E2129': (ENTRADA, JUNCAO, '138', 'CORREDOR', PASSAGEM),
            'E2130': ('X|Rua 14|Avenida Q', JUNCAO, '87', 'CORREDOR', 'Rua 14'),
            'E2131': (JUNCAO, 'X|Rua 14|Avenida R', '47', 'CORREDOR', 'Rua 14'),
            'E2132': ('P|PA0416', JUNCAO, '20.0', 'ACESSO', 'Rua 14'),
            'E2133': ('P|PA0256', JUNCAO, '25.0', 'ACESSO', 'Rua 14'),
            'E2134': ('P|PA0255', ENTRADA, '5.0', 'ACESSO', 'Rua 15')})
        self.assertTrue(all(v['sentido'] == 'bidirecional' for v in add.values()))
        # Todas retas: nenhuma curva escondida dentro da passagem.
        self.assertEqual({k: g for k, g in geo.items() if g}, {})
        nos = {e['id']: e['linha'] for e in self.man['nos_adicionados']}
        self.assertEqual({k: (j['tipo'], j['x'], j['y'], j['rua'], j['avenida']) for k, j in nos.items()}, {
            ENTRADA: ('CRUZAMENTO', '2681', '413', 'Rua 15', ''),
            JUNCAO: ('CRUZAMENTO', '2681', '551', 'Rua 14', '')})
        rem = {e['id']: e for e in self.man['arestas_removidas']}
        # PA0255 deixa de ligar direto à Rua 15 x Q: vira ponto sem saída na
        # entrada (E2134) — sem o empate frágil E0801+E2129 x E2128.
        self.assertEqual((rem['E0801']['linha']['origem'], rem['E0801']['linha']['destino']),
                         ('P|PA0255', 'X|Rua 15|Avenida Q'))
        self.assertEqual(rem['E0054']['geometria'], [[2681, 413], [2681, 540]])
        # Tudo o que tocava o falso cruzamento sai junto com ele.
        self.assertEqual({k for k, e in rem.items() if NO_FALSO in (e['linha']['origem'], e['linha']['destino'])},
                         {'E0054', 'E0802', 'E0286', 'E0799'})

    def test_desempilhados_explicitos(self):
        d = {x['parado']: x['movidos'] for x in self.man['desempilhados']}
        self.assertEqual(d['P|PA0404'], ['P|PA0081', 'P|PA0112'])   # TOP ÚTIL fica na Rua 10
        self.assertEqual(d['P|PA0842'], ['P|PA0784'])               # SAKÕES fica na Avenida R
        self.assertEqual(len(d), 15)

    def test_baseline_e_a_saida_da_f51b(self):
        self.assertEqual(core(self.man['baseline']['sha256']), self.f51b['saida']['sha256'])
        self.assertEqual(self.man['baseline']['sha256'][C.REFERENCIAS], sha(fpath(self.root, C.REFERENCIAS)))
        self.assertEqual(self.man['baseline']['campanha_anterior'], 'F5.1B')
        self.assertEqual(C.check_ancestry(self.man)['campanha'], 'F5.1B')
        self.assertEqual(hashes(self.root), core(self.man['baseline']['sha256']))

    def test_protegidos_herdados_intactos(self):
        self.assertEqual(self.man['protegidos'], self.f51b['protegidos'])
        self.assertNotIn('protegidos_movidos', self.man)

    def test_gerador_reproduz_o_manifesto(self):
        with open(MANIFEST, encoding='utf-8') as f:
            esperado = json.load(f)
        self.assertEqual(G.gerar(self.root), esperado)
        self.assertEqual(G.gerar(C.PROJECT_ROOT), esperado)   # aplicado: revert em memória

    def test_gerador_recusa_desempilhamento_nao_declarado(self):
        original = dict(G.DESEMPILHADOS)
        self.addCleanup(lambda: (G.DESEMPILHADOS.clear(), G.DESEMPILHADOS.update(original)))
        G.DESEMPILHADOS.pop('P|PA0404')
        with self.assertRaisesRegex(SystemExit, 'Coincidências desfeitas'):
            G.gerar(self.root)

    def test_manifesto_malformado_recusado(self):
        rem0 = lambda m: m['arestas_removidas'][0]  # noqa: E731
        add0 = lambda m: m['arestas_adicionadas'][0]  # noqa: E731
        for nome, mut in (
            ('removida sem justificativa', lambda m: rem0(m).update(justificativa=' ')),
            ('linha com coluna a menos', lambda m: rem0(m)['linha'].pop('via')),
            ('id da linha difere', lambda m: add0(m)['linha'].update(id='E9999')),
            ('removida repetida', lambda m: m['arestas_removidas'].append(copy.deepcopy(rem0(m)))),
            ('removida e alterada', lambda m: m['arestas_removidas'].append(
                {'id': m['arestas'][0]['id'], 'linha': {**rem0(m)['linha'], 'id': m['arestas'][0]['id']},
                 'geometria': [], 'justificativa': 'x'})),
            ('sem contagem de removidas', lambda m: m['contagens'].pop('arestas_removidas')),
            ('sem contagem de x', lambda m: m['contagens'].pop('deslocamentos_x')),
            ('aresta protegida removida', lambda m: m['arestas_removidas'].append(
                {'id': 'E0350', 'linha': {**rem0(m)['linha'], 'id': 'E0350'}, 'geometria': [], 'justificativa': 'x'})),
            ('nó com x_antes sem x_depois', lambda m: m['nos'][1].pop('x_depois')),
            ('desempilhado no delta', lambda m: m['desempilhados'][0].update(parado=m['nos'][0]['id'])),
            ('empilhada fora do delta', lambda m: m['arestas_empilhadas'].append({'id': 'E0001', 'justificativa': 'x'})),
            ('adicionada com tipo inválido', lambda m: add0(m)['linha'].update(tipo='INVALID_TYPE')),
            ('adicionada com sentido inválido', lambda m: add0(m)['linha'].update(sentido='INVALID_DIRECTION')),
            ('adicionada sem via', lambda m: add0(m)['linha'].update(via='')),
            ('adicionada com peso zero', lambda m: add0(m)['linha'].update(peso='0')),
            ('nó adicionado com tipo inválido', lambda m: m['nos_adicionados'][0]['linha'].update(tipo='JUNCAO')),
            ('nó adicionado com x inválido', lambda m: m['nos_adicionados'][0]['linha'].update(x='abc')),
            ('lado só em nos.csv', lambda m: m['referencias_alteradas'].pop()),
            ('lado diferente nas referências', lambda m: m['referencias_alteradas'][0].update(lado_depois='Sul (x)')),
            ('referências sem o hash do 4º arquivo', lambda m: m['saida']['sha256'].pop(C.REFERENCIAS)),
            ('sem contagem de lados', lambda m: m['contagens'].pop('lados_alterados')),
            ('nó removido também no delta', lambda m: m['nos_removidos'][0].update(
                id='P|PA0080', linha={**m['nos_removidos'][0]['linha'], 'id': 'P|PA0080'})),
        ):
            with self.subTest(nome=nome), self.assertRaises((C.CampaignError, KeyError)):
                C.validate_manifest(self.mutated(mut))


# ---------------------------------------------------------------------------
class Derivacao(Base):
    def test_derivacao_recalcula_tudo(self):
        r = C.derive(self.man, self.base())
        self.assertEqual(r['contagens'], self.man['contagens'])

    def assert_derive_recusa(self, mut, padrao):
        with self.assertRaisesRegex(C.CampaignError, padrao):
            C.derive(self.mutated(mut), self.base())

    def test_adicionada_com_peso_errado(self):
        self.assert_derive_recusa(lambda m: m['arestas_adicionadas'][0]['linha'].update(peso='224'), 'L1 recalculado')

    def test_adicionada_diagonal(self):
        # Rua 15 x Q direto à junção, sem traçado: o L1 confere (87 + 138) mas
        # a reta corta o quarteirão.
        self.assert_derive_recusa(lambda m: m['arestas_adicionadas'][0]['linha'].update(destino=JUNCAO, peso='225'),
                                  'diagonal')

    def test_no_removido_com_aresta_restante(self):
        self.assert_derive_recusa(lambda m: m.update(arestas_removidas=[
            e for e in m['arestas_removidas'] if e['id'] != 'E0286']), 'ainda tem arestas')

    def test_no_adicionado_sem_aresta(self):
        def mut(m):
            m['nos_adicionados'].append({'id': 'X|Rua 99|Teste', 'linha': {
                **m['nos_adicionados'][0]['linha'], 'id': 'X|Rua 99|Teste'}, 'justificativa': 'x'})
            m['contagens']['nos_adicionados'] = 2
        self.assert_derive_recusa(mut, 'sem aresta')

    def test_aresta_para_no_removido(self):
        self.assert_derive_recusa(lambda m: m['arestas_adicionadas'][0]['linha'].update(destino=NO_FALSO),
                                  'inexistente')

    def test_esquema_da_base_resultante(self):
        b = self.base()
        b.edges['E0001'] = dict(b.edges['E0001'], sentido='INVALID_DIRECTION')
        with self.assertRaisesRegex(C.CampaignError, 'esquema: aresta E0001: sentido'):
            C.check_schema(b)
        b = self.base()
        b.edges['E0001'] = dict(b.edges['E0001'], destino='X|Nao|Existe')
        with self.assertRaisesRegex(C.CampaignError, 'inexistente'):
            C.check_schema(b)

    def test_adicionada_com_id_existente(self):
        self.assert_derive_recusa(lambda m: m['arestas_adicionadas'][0].update(
            id='E0001', linha={**m['arestas_adicionadas'][0]['linha'], 'id': 'E0001'}), 'já existe')

    def test_removida_diferente_da_baseline(self):
        self.assert_derive_recusa(lambda m: m['arestas_removidas'][0]['linha'].update(peso='1'), 'difere da baseline')

    def test_ligacao_falsa_nao_removida_vira_diagonal(self):
        # Esquecer de remover PA0112 -> Rua 10 x Q: com o ponto a leste de R a
        # ligação passaria a ser contada como incidente não declarada.
        def mut(m):
            m['arestas_removidas'] = [e for e in m['arestas_removidas'] if e['id'] != 'E0515']
            m['contagens']['arestas_removidas'] -= 1
        self.assert_derive_recusa(mut, 'E0515')

    def test_desempilhamento_sem_declaracao(self):
        self.assert_derive_recusa(lambda m: m.update(desempilhados=[d for d in m['desempilhados']
                                                                    if d['parado'] != 'P|PA0680']),
                                  'P\\|PA0680 coincide com')

    def test_desempilhamento_declarado_sem_coincidencia(self):
        self.assert_derive_recusa(lambda m: m['desempilhados'].append(
            {'parado': 'P|PA0001', 'movidos': ['P|PA0080'], 'justificativa': 'x'}), 'não coincide')

    def test_empilhada_nao_declarada(self):
        self.assert_derive_recusa(lambda m: m.update(arestas_empilhadas=[]), 'comprimento zero')

    def test_empilhada_com_comprimento(self):
        def mut(m):
            n = next(n for n in m['nos'] if n['id'] == 'P|PA0783')
            n['x_depois'] = '2729.0'
        self.assert_derive_recusa(mut, 'empilhada')


# ---------------------------------------------------------------------------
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
        self.assertEqual(set(depois.edges) - set(antes.edges), ADICIONADAS)
        self.assertEqual(len(depois.edges), 2117)
        self.assertEqual(set(antes.nodes) - set(depois.nodes), {NO_FALSO})
        self.assertEqual(set(depois.nodes) - set(antes.nodes), {ENTRADA, JUNCAO})
        self.assertEqual(len(depois.nodes), 1100)
        # PA0255 só alcança a rede pela entrada da passagem.
        self.assertEqual({(e['origem'], e['destino']) for e in depois.edges.values()
                          if 'P|PA0255' in (e['origem'], e['destino'])}, {('P|PA0255', ENTRADA)})
        self.assertEqual(list(depois.nodes), sorted(depois.nodes))
        for nid, (lado0, lado1) in LADOS.items():
            self.assertEqual((antes.nodes[nid]['lado'], depois.nodes[nid]['lado']), (lado0, lado1))
        self.assertEqual(list(depois.edges), sorted(depois.edges))
        for nid, (x, y) in POSICOES.items():
            self.assertEqual((depois.nodes[nid]['x'], depois.nodes[nid]['y']), (x, y), nid)
        # Nenhum ponto da coluna leste continua ligado à Avenida Q.
        for pa in COLUNA_LESTE:
            vizinhos = {e['destino'] for e in depois.edges.values() if e['origem'] == pa}
            self.assertEqual(vizinhos, {next(e['destino'] for e in antes.edges.values()
                                             if e['origem'] == pa and e['destino'].endswith('|Avenida R'))}, pa)

    def test_so_campos_autorizados_mudam(self):
        before = self.base()
        self.applied_copy()
        after = self.base()
        for k in set(before.nodes) & set(after.nodes):
            diff = {c for c in C.NOS_COLS if before.nodes[k][c] != after.nodes[k][c]}
            if k in POSICOES:
                self.assertLessEqual(diff, {'x', 'y', 'lado'}, k)
            else:
                self.assertEqual(diff, set(), k)
        ra, rd = C._referencias(before), C._referencias(after)
        self.assertEqual(list(ra), list(rd))
        for k in ra:
            diff = {c for c in C.REFERENCIAS_COLS if ra[k][c] != rd[k][c]}
            self.assertEqual(diff, {'lado'} if k in LADOS else set(), k)
        for k in set(before.edges) & set(after.edges):
            diff = {c for c in C.ARESTAS_COLS if before.edges[k][c] != after.edges[k][c]}
            self.assertLessEqual(diff, {'peso'}, k)

    def test_reaplicacao_e_revert_sem_aplicacao_recusados(self):
        with self.assertRaisesRegex(C.CampaignError, 'não está aplicada'):
            C.prepare(self.man, self.root, 'revert')
        self.applied_copy()
        with self.assertRaisesRegex(C.CampaignError, 'já aplicada'):
            C.prepare(self.man, self.root, 'apply')

    def test_apply_revert_volta_byte_a_byte_a_f51b(self):
        original = all_bytes(self.root)
        self.applied_copy()
        self.assertNotEqual(all_bytes(self.root)[C.REFERENCIAS], original[C.REFERENCIAS])
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(all_bytes(self.root), original)   # os quatro, inclusive as referências
        self.assertEqual(hashes(self.root), self.f51b['saida']['sha256'])

    def test_referencia_adulterada_impede_apply_e_revert(self):
        def troca(root, antes, depois):
            p = fpath(root, C.REFERENCIAS)
            data = open(p, 'rb').read()
            assert data.count(antes.encode()) == 1
            with open(p, 'wb') as f:
                f.write(data.replace(antes.encode(), depois.encode()))
        troca(self.root, 'P|PA0254,PA0254,EXP114,Avenida R,Oeste', 'P|PA0254,PA0254,EXP114,Avenida R,Sul')
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'apply')
        root = baseline_copy()
        self.addCleanup(shutil.rmtree, root, True)
        C.commit(C.prepare(self.man, root, 'apply'))
        troca(root, 'P|PA0255,PA0255,EXP114,Rua 15,Oeste', 'P|PA0255,PA0255,EXP114,Rua 15,Norte')
        before = all_bytes(root)
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, root, 'revert')
        self.assertEqual(all_bytes(root), before)

    def test_campanha_antiga_nao_toca_as_referencias(self):
        # Na cadeia, a F5.1B (3 arquivos) reverte e reaplica sem tocar o 4º.
        ref = all_bytes(self.root)[C.REFERENCIAS]
        C.commit(C.prepare(self.f51b, self.root, 'revert'))
        C.commit(C.prepare(self.f51b, self.root, 'apply'))
        self.assertEqual(all_bytes(self.root)[C.REFERENCIAS], ref)
        self.assertEqual(C.residues(self.root), [])

    def test_aresta_adicionada_adulterada_impede_revert(self):
        self.applied_copy()
        edit_csv_field(self.root, C.ARESTAS, 'E2128', 'peso', '273')
        before = hashes(self.root)
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'revert')
        self.assertEqual(hashes(self.root), before)

    def test_aresta_removida_reintroduzida_impede_revert(self):
        # Estado aplicado com uma aresta removida de volta: nem apply nem revert.
        self.applied_copy()
        data = open(fpath(self.root, C.ARESTAS), 'rb').read()
        linha = next(e['linha'] for e in self.man['arestas_removidas'] if e['id'] == 'E0515')
        novo = C.splice_rows(data, C.ARESTAS_COLS, [], [linha], C.ARESTAS)
        with open(fpath(self.root, C.ARESTAS), 'wb') as f:
            f.write(novo)
        for op in ('apply', 'revert'):
            with self.subTest(op=op), self.assertRaises(C.CampaignError):
                C.prepare(self.man, self.root, op)

    def test_x_do_no_adulterado_impede_apply(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0112', 'x', '2662.0')
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'apply')

    def test_linha_extra_removida_fora_do_delta_recusada(self):
        # Base com uma aresta a menos que não está no manifesto: hash e
        # registros não batem — recusado, nada escrito.
        data = open(fpath(self.root, C.ARESTAS), 'rb').read()
        e = self.base().edges['E0001']
        with open(fpath(self.root, C.ARESTAS), 'wb') as f:
            f.write(C.splice_rows(data, C.ARESTAS_COLS, [e], [], C.ARESTAS))
        before = hashes(self.root)
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'apply')
        self.assertEqual(hashes(self.root), before)

    def test_encadeamento_campanhas_anteriores_nao_revertem_por_baixo(self):
        self.applied_copy()
        for m in (self.f51b, self.f51a, self.m323b):
            for op in ('apply', 'revert'):
                with self.subTest(campanha=m['campanha'], op=op), self.assertRaises(C.CampaignError):
                    C.prepare(m, self.root, op)

    def test_cadeia_completa_volta_ao_pos_m2(self):
        self.applied_copy()
        for m in (self.man, self.f51b, self.f51a, self.m323b):
            C.commit(C.prepare(m, self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, C.NOS)), POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(sha(fpath(self.root, C.ARESTAS)), POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(open(fpath(self.root, C.GEOMETRIA), 'rb').read(), HEADER_ONLY)

    def test_reverter_ate_reconstroi_em_memoria(self):
        self.applied_copy()
        b = C.reverter_ate(self.base(), self.f51b['saida']['sha256'])
        self.assertEqual(core(b.hashes), self.f51b['saida']['sha256'])
        self.assertEqual(b.hashes[C.REFERENCIAS], self.man['baseline']['sha256'][C.REFERENCIAS])
        self.assertEqual(hashes(self.root), core(self.man['saida']['sha256']))   # nada escrito

    def test_estado_parcial_recusado(self):
        aplicado = baseline_copy()
        self.addCleanup(shutil.rmtree, aplicado, True)
        C.commit(C.prepare(self.man, aplicado, 'apply'))
        shutil.copyfile(fpath(aplicado, C.NOS), fpath(self.root, C.NOS))
        for op in ('apply', 'revert'):
            with self.subTest(op=op), self.assertRaises(C.CampaignError):
                C.prepare(self.man, self.root, op)

    def test_protegido_alterado_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0391', 'y', '1934')
        with self.assertRaisesRegex(C.CampaignError, 'protegido'):
            C.prepare(self.man, self.root, 'apply')

    def test_xlsx_nunca_e_tocado(self):
        before = sha(os.path.join(C.PROJECT_ROOT, *XLSX.split('/')))
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(sha(os.path.join(C.PROJECT_ROOT, *XLSX.split('/'))), before)


# ---------------------------------------------------------------------------
class Transacao(Base):
    def tearDown(self):
        C.CRASH_AT = None

    def test_crash_em_cada_ponto_e_recuperavel(self):
        for op, point, esperado in (('apply', 'prepared', 'baseline'), ('apply', 'troca_1', 'baseline'),
                                    ('apply', 'committed', 'saida'), ('revert', 'troca_2', 'saida')):
            with self.subTest(op=op, point=point):
                root = baseline_copy()
                self.addCleanup(shutil.rmtree, root, True)
                if op == 'revert':
                    C.commit(C.prepare(self.man, root, 'apply'))
                plan = C.prepare(self.man, root, op)
                C.CRASH_AT = point
                with self.assertRaises(C.SimulatedCrash):
                    C.commit(plan)
                C.CRASH_AT = None
                with self.assertRaisesRegex(C.CampaignError, 'recover'):
                    C.prepare(self.man, root, op)
                C.recover(root)
                self.assertEqual(hashes(root), core(self.man[esperado]['sha256']))
                self.assertEqual(C.residues(root), [])


# ---------------------------------------------------------------------------
class Cli(Base):
    def run_cli(self, *args):
        p = subprocess.run([sys.executable, SCRIPT, *args, '--raiz', self.root], capture_output=True,
                           text=True, encoding='utf-8', errors='replace')
        return p.returncode, p.stdout + p.stderr

    def test_dry_run_write_status_validate_e_revert(self):
        before = hashes(self.root)
        rc, out = self.run_cli('apply', MANIFEST)
        self.assertEqual((rc, hashes(self.root)), (0, before), out)
        rc, out = self.run_cli('apply', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.run_cli('status', MANIFEST)[1].strip(), 'F5.1B.1: APLICADO')
        rc, out = self.run_cli('validate', MANIFEST)
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.run_cli('apply', MANIFEST, '--write')[0], 3)
        rc, out = self.run_cli('revert', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(hashes(self.root), before)


    def adulterado_com_hashes_coerentes(self, campo, valor):
        """Cópia do manifesto com E2128 adulterada e a saída RECALCULADA
        (hashes coerentes com o adulterado), como na reauditoria."""
        m = copy.deepcopy(self.man)
        e = next(a for a in m['arestas_adicionadas'] if a['id'] == 'E2128')
        e['linha'][campo] = valor
        base = C.parse(C.read_files(self.root))
        m['saida']['sha256'] = C.parse(C.build(m, base, 'apply')).hashes_of(C.files_of(m))
        path = os.path.join(self.root, 'lote_adulterado.json')
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(m, f, ensure_ascii=False)
        return path

    def test_tipo_e_sentido_invalidos_recusados_sem_escrita(self):
        for campo, valor in (('tipo', 'INVALID_TYPE'), ('sentido', 'INVALID_DIRECTION')):
            path = self.adulterado_com_hashes_coerentes(campo, valor)
            for args in (('status',), ('validate',), ('apply', '--write'), ('apply',)):
                with self.subTest(campo=campo, args=args):
                    before = all_bytes(self.root)
                    rc, out = self.run_cli(*args[:1], path, *args[1:])
                    self.assertEqual(rc, 3, out)
                    self.assertIn('RECUSADO (nada foi escrito', out)
                    self.assertIn(valor, out)
                    self.assertEqual(all_bytes(self.root), before)
                    self.assertEqual(C.residues(self.root), [])


# ---------------------------------------------------------------------------
class BaseOperacional(Base):
    """A working tree é pós-M2 + M3.2.3B + F5.1A + F5.1B + F5.1B.1 (+ F5.1C.1 e
    F5.1C.2, encadeadas — ver test_campaign_f51c1.py e test_campaign_f51c2.py).
    Só leitura; as duas são revertidas numa cópia."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.op = operacional_ate_f51b1()

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.op, True)
        super().tearDownClass()

    def test_working_tree_e_a_cadeia_ate_f51b1(self):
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
        """Conexão fisicamente falsa: a aresta atravessa um cruzamento sem se
        ligar a ele (era o padrão das ligações com a Avenida Q). Na base toda,
        só resta a E1270 (CLINK IMPORT -> Rua 14 x R, passando pela Rua 13 x
        R) — preexistente, fora do escopo autorizado; resolvida pela F5.1C.1
        (test_campaign_f51c1.py)."""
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
        self.assertEqual(achadas, {('E1270', 'X|Rua 13|Avenida R')})


# ---------------------------------------------------------------------------
@unittest.skipUnless(V.planta_disponivel(), 'planta de referência local ausente (fora do git)')
class ContraAPlanta(Base):
    """Conferência local contra a planta oficial: só onde a PNG existe."""

    # Achados do oráculo de fachada na faixa da Avenida Q para leste (x >= 2594)
    # que NÃO são deste lote — pendências registradas para a 5.1C: pontos sem
    # estande à frente (LILA HOME, BEST KAZA, JMD) e pares de pontos de avenida
    # no meio do quarteirão que encaram o mesmo estande (regra do ponto médio).
    # A CLEAN TECH (PA0254, PA0255) é deste lote: lado corrigido.
    SEM_FACHADA_PENDENTE = {'P|PA0327', 'P|PA0466', 'P|PA0467', 'P|PA0780'}
    DISPUTADOS_PENDENTES = {
        ('P|PA0394', 'P|PA0533'), ('P|PA0150', 'P|PA0879'), ('P|PA0611', 'P|PA0768'), ('P|PA0485', 'P|PA0883'),
        ('P|PA0248', 'P|PA0881'), ('P|PA0004', 'P|PA0606'), ('P|PA0013', 'P|PA0104'), ('P|PA0450', 'P|PA0617'),
        ('P|PA0412', 'P|PA0535'), ('P|PA0413', 'P|PA0536'),
    }
    ESCOPO = {'CLINK IMPORT', 'FU XING / COSY', 'LP HOUSE', 'MAXEB', 'TT BRASIL', 'L&T IMPORTADORA', 'SAKÕES',
              'RIO DE OURO', 'TOP ÚTIL', 'ALLMIX'}

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.planta = V.Planta()

    def test_medidas_do_gerador_conferem_com_a_planta(self):
        # As caixas do gerador vêm do preenchimento contínuo (inclui o pixel
        # anti-aliased da borda); a varredura por linha do validador pode ficar
        # 1 px para dentro. Tolerância de 1 px, e a coordenada derivada não
        # se move mais que 1 unidade.
        for nome, (x0, y0, x1, y1) in G.ESTANDES.items():
            with self.subTest(estande=nome):
                seed = ((x0 + x1) // 2, y0 + 3)   # perto da borda: fora do texto do rótulo
                self.assertEqual(self.planta.classe(*seed), 'S')
                medido = self.planta.retangulo(*seed)
                for a, b in zip(medido, (x0, y0, x1, y1)):
                    self.assertLessEqual(abs(a - b), 1, (medido, (x0, y0, x1, y1)))
                self.assertLessEqual(abs(G.centro(medido[0], medido[2]) - G.centro(x0, x1)), 1)
                self.assertLessEqual(abs(G.centro_meio(medido[1], medido[3]) - G.centro_meio(y0, y1)), 1)
        for rua, (y0, y1, eixo) in G.CORREDORES.items():
            with self.subTest(rua=rua):
                self.assertEqual(self.planta.classe(2771, eixo), '.')
                self.assertNotEqual(self.planta.classe(2771, y0 - 1), '.')
                self.assertNotEqual(self.planta.classe(2771, y1 + 1), '.')
                self.assertTrue(all(self.planta.classe(2771, y) == '.' for y in range(y0, y1 + 1)))
        # Avenida R ao norte da Rua 14: faixa sem saída (piso desde y 439; acima,
        # área externa) — não há cruzamento com a Rua 15.
        self.assertEqual(self.planta.classe(2728, 450), '.')
        self.assertEqual(self.planta.classe(2728, 438), 'W')
        # Rua 15 termina na fachada oeste da CLEAN TECH; o vão e a junção são piso.
        self.assertEqual(self.planta.classe(2700, 413), 'S')
        for p in ((2681, 413), (2681, 480), (2681, 551), (2661, 551), (2706, 551)):
            self.assertEqual(self.planta.classe(*p), '.', p)

    def test_clean_tech_encarada_pelos_tres_pontos(self):
        self.applied_copy()
        f = V.conferir_fachadas(self.root, self.planta, xmin=2594)
        caixa = next(c for c, v in f['encarado'].items() if ('P|PA0256', 'CLEAN TECH') in v)
        self.assertEqual({p for p, e in f['encarado'][caixa]} | {
            p for c, v in f['encarado'].items() if c != caixa for p, e in v if e == 'CLEAN TECH'},
            {'P|PA0254', 'P|PA0255', 'P|PA0256'})
        for pa in ('P|PA0254', 'P|PA0255', 'P|PA0256'):
            self.assertNotIn(pa, f['sem_fachada'])

    def test_oraculo_de_fachada_detecta_o_defeito_antes_do_lote(self):
        antes = V.conferir_fachadas(self.root, self.planta, xmin=2594)
        pares = {tuple(sorted(p for p, _ in v)) for v in antes['disputados'].values()}
        donos = {e for v in antes['disputados'].values() for _, e in v}
        # Os casos do teste no Android: o ponto do expositor da coluna leste
        # encarava o vizinho do quarteirão Q-R (ou o vizinho de coluna).
        for par in [('P|PA0112', 'P|PA0404'), ('P|PA0123', 'P|PA0680'), ('P|PA0317', 'P|PA0862'),
                    ('P|PA0113', 'P|PA0124'), ('P|PA0784', 'P|PA0842')]:
            self.assertIn(par, pares)
        self.assertTrue({'LP HOUSE', 'MAXEB', 'TT BRASIL', 'TOP ÚTIL', 'ALLMIX', 'L&T IMPORTADORA',
                         'FU XING / COSY', 'RIO DE OURO'} <= donos)

    def test_oraculo_de_fachada_depois_do_lote(self):
        self.applied_copy()
        depois = V.conferir_fachadas(self.root, self.planta, xmin=2594)
        self.assertEqual(depois['esquinas'], {'P|PA0206', 'P|PA0779', 'P|PA0783'})
        self.assertEqual(set(depois['sem_fachada']), self.SEM_FACHADA_PENDENTE)
        pares = {tuple(sorted(p for p, _ in v)) for v in depois['disputados'].values()}
        self.assertEqual(pares, self.DISPUTADOS_PENDENTES)
        donos = {e for v in depois['disputados'].values() for _, e in v}
        self.assertFalse(donos & self.ESCOPO)

    def test_arestas_sem_regressao_contra_a_planta(self):
        antes = V.conferir(self.root, self.planta)
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        # Nenhum alerta novo; os que ficam são os mesmos, com o mesmo trecho.
        self.assertTrue(depois['sinalizadas'] <= antes['sinalizadas'] - REMOVIDAS)
        for eid in depois['sinalizadas']:
            self.assertEqual(depois['trechos'][eid], antes['trechos'][eid], eid)
        lote = ({e['id'] for e in self.man['arestas']} | ADICIONADAS
                | {e['id'] for e in self.man['arestas_incidentes_sem_alteracao']})
        self.assertEqual({i: depois['trechos'][i] for i in lote if depois['trechos'][i]}, {})

    def test_percursos_novos_so_em_piso(self):
        self.applied_copy()
        base, geo = V.carregar(self.root)
        lote = {e['id'] for e in self.man['arestas']} | ADICIONADAS
        for eid in sorted(lote):
            pts = V.percurso(base, geo, eid)
            with self.subTest(eid=eid):
                for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
                    n = int(abs(x1 - x0) + abs(y1 - y0))
                    for k in range(n + 1):
                        x = round(x0 + (x1 - x0) * k / max(n, 1))
                        y = round(y0 + (y1 - y0) * k / max(n, 1))
                        self.assertNotIn(self.planta.classe(x, y), ('S', 'W'), (eid, x, y))

    # Triagem de ambiguidade visual (x >= 2594). Os que ficam são o mesmo
    # padrão sistemático, fora do escopo autorizado: ponto no eixo da Avenida
    # Q ou R voltado para o quarteirão do outro lado (a 25-30 px dele e a 7-11
    # do stand de lá) e pontos de rua no meio do quarteirão. Pendência para
    # validação humana — a triagem não autoriza edição automática.
    AMBIGUOS_PENDENTES = {
        'P|PA0003', 'P|PA0081', 'P|PA0150', 'P|PA0221', 'P|PA0247', 'P|PA0248', 'P|PA0317', 'P|PA0320',
        'P|PA0378', 'P|PA0394', 'P|PA0413', 'P|PA0419', 'P|PA0450', 'P|PA0465', 'P|PA0485', 'P|PA0533',
        'P|PA0536', 'P|PA0553', 'P|PA0605', 'P|PA0611', 'P|PA0615', 'P|PA0617', 'P|PA0714', 'P|PA0716',
        'P|PA0751', 'P|PA0768', 'P|PA0777', 'P|PA0840', 'P|PA0841', 'P|PA0879', 'P|PA0880', 'P|PA0881',
        'P|PA0883'}
    AUDITADOS = {'P|PA0254', 'P|PA0255', 'P|PA0256', 'P|PA0405', 'P|PA0406', 'P|PA0681', 'P|PA0682',
                 'P|PA0862', 'P|PA0863', 'P|PA0113', 'P|PA0124'}

    def test_ambiguidade_visual_depois_do_lote(self):
        self.applied_copy()
        a = V.conferir_ambiguidade(self.root, self.planta, xmin=2594)
        self.assertEqual(set(a['vizinho_mais_perto']), self.AMBIGUOS_PENDENTES)
        self.assertEqual(set(a['empate_largo']), {'P|PA0123'})   # MAXEB na Rua 9: corredor de 111 px
        self.assertFalse((set(a['vizinho_mais_perto']) | set(a['empate_largo'])) & self.AUDITADOS)

    def test_pontos_auditados_junto_da_propria_fachada(self):
        self.applied_copy()
        base, _ = V.carregar(self.root)
        medidas = {}
        for pa in sorted(self.AUDITADOS):
            n = base.nodes[pa]
            x, y = float(n['x']), float(n['y'])
            caixa, d = self.planta.fachada(x, y, n['lado'])
            outro = self.planta.fachada(x, y, V.OPOSTO[n['lado'].split()[0]])
            medidas[pa] = (d, outro[1] if outro[0] else None)
            self.assertIn(self.planta.classe(round(x), round(y)), ('.',), pa)   # continua no piso
        # TOP ÚTIL, ALLMIX (Avenida R) e TT BRASIL (Rua 9) a 7 px da própria
        # fachada; o vizinho do outro lado fica a 30/31 (ou não há).
        self.assertEqual(medidas['P|PA0406'], (7, 30))
        self.assertEqual(medidas['P|PA0682'], (7, 31))
        self.assertEqual(medidas['P|PA0862'], (7, None))
        self.assertEqual(medidas['P|PA0255'], (5, None))
        # Controles sem mudança: LP HOUSE e MAXEB na Avenida R, a 7 da própria.
        self.assertEqual(medidas['P|PA0113'], (7, 30))
        self.assertEqual(medidas['P|PA0124'], (7, 30))

    def test_triagem_detecta_o_ponto_no_eixo(self):
        # Contraexemplo: TOP ÚTIL de volta ao eixo (2728) — o pin parece da LP HOUSE.
        self.applied_copy()
        edit_csv_field(self.root, C.NOS, 'P|PA0406', 'x', '2728')
        a = V.conferir_ambiguidade(self.root, self.planta, xmin=2594)
        self.assertEqual(a['vizinho_mais_perto']['P|PA0406'], (30, 7))


class ProvenienciaDoApk(Base):
    """conferir_apk: o teste no aparelho só vale com a base em teste no APK.
    APK sintético (zip com os assets no caminho do Flutter) — nada é gerado
    pelo Flutter nem instalado. A working tree está na F5.1C.2; o estado
    F5.1B.1 é reconstruído numa cópia (``self.op``)."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.op = operacional_ate_f51b1()

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.op, True)
        super().tearDownClass()

    def apk(self, root, trocar=None, faltar=None):
        path = os.path.join(self.root, 'teste.apk')
        with zipfile.ZipFile(path, 'w') as z:
            z.writestr('AndroidManifest.xml', b'')
            for rel in C.ALL_FILES:
                if rel == faltar:
                    continue
                data = open(fpath(root, rel), 'rb').read()
                z.writestr(APK.PREFIXO + rel, data + (b'x' if rel == trocar else b''))
        return path

    def test_apk_com_a_base_da_campanha_confere(self):
        apk = self.apk(self.op)
        self.assertEqual(APK.conferir(apk, MANIFEST, root=self.op), [])
        self.assertEqual(APK.hashes_do_apk(apk), self.man['saida']['sha256'])

    def test_apk_da_campanha_anterior_nao_vale(self):
        # O caso real: APK da F5.1B instalado, working tree já na F5.1B.1.
        apk = self.apk(self.root)   # baseline_copy = saída da F5.1B
        # (a F5.1B só versiona 3 arquivos; o 4º é a baseline desta campanha)
        self.assertEqual(APK.hashes_do_apk(apk), {**self.f51b['saida']['sha256'],
                                                  C.REFERENCIAS: self.man['baseline']['sha256'][C.REFERENCIAS]})
        erros = APK.conferir(apk, MANIFEST, root=self.op)
        self.assertEqual(len(erros), 4)
        self.assertTrue(all('APK' in e for e in erros))
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(APK.main([apk, '--manifesto', MANIFEST]), 1)
        self.assertIn('APK DIVERGENTE', out.getvalue())

    def test_um_byte_ou_um_arquivo_a_menos_nao_vale(self):
        for kw in ({'trocar': C.REFERENCIAS}, {'faltar': C.GEOMETRIA}):
            with self.subTest(**kw):
                erros = APK.conferir(self.apk(self.op, **kw), MANIFEST, root=self.op)
                self.assertEqual(len(erros), 1, erros)

    def test_manifesto_com_tres_arquivos_nao_certifica(self):
        # Manifesto da F5.1B (só nos, arestas, geometria) com APK e working
        # tree exatamente no estado dele: os 3 conferem, mas a certificação
        # completa é recusada pelo 4º arquivo — nunca ignorado.
        self.assertEqual(set(self.f51b['saida']['sha256']), set(C.FILES))
        apk = self.apk(self.root)
        erros = APK.conferir(apk, F51B, root=self.root)
        self.assertEqual(erros, ['%s: sem hash no manifesto — certificação completa recusada' % C.REFERENCIAS])
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(APK.main([apk, '--manifesto', F51B]), 1)
        self.assertIn('certificação completa recusada', out.getvalue())

    def test_manifesto_sem_um_dos_quatro_hashes_nao_certifica(self):
        for rel in C.ALL_FILES:
            with self.subTest(rel=rel):
                m = copy.deepcopy(self.man)
                del m['saida']['sha256'][rel]
                path = os.path.join(self.root, 'incompleto.json')
                with open(path, 'w', encoding='utf-8') as f:
                    json.dump(m, f, ensure_ascii=False)
                # O manifesto declara o arquivo e omite o hash: inválido, recusado.
                erros = APK.conferir(self.apk(self.op), path, root=self.op)
                self.assertEqual(len(erros), 1, erros)
                self.assertTrue(erros[0].startswith('manifesto inválido'), erros)
                self.assertTrue(erros[0].endswith('certificação completa recusada'), erros)
                with contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(APK.main([self.apk(self.op), '--manifesto', path]), 1)

    def test_apk_sem_cada_um_dos_quatro_assets_nao_certifica(self):
        for rel in C.ALL_FILES:
            with self.subTest(rel=rel):
                self.assertEqual(APK.conferir(self.apk(self.op, faltar=rel), MANIFEST, root=self.op),
                                 ['%s: ausente no APK' % rel])

    def test_hash_divergente_em_cada_um_dos_quatro_nao_certifica(self):
        for rel in C.ALL_FILES:
            with self.subTest(rel=rel):
                erros = APK.conferir(self.apk(self.op, trocar=rel), MANIFEST, root=self.op)
                self.assertEqual(len(erros), 1, erros)
                self.assertTrue(erros[0].startswith(rel + ': APK '), erros)

    def test_working_tree_fora_do_manifesto_tambem_acusa(self):
        # APK certo, mas a working tree (o que o próximo build empacotaria) não.
        apk = self.apk(self.op)
        self.assertEqual(len(APK.conferir(apk, MANIFEST, root=self.root)), 4)


class Semantica(Base):
    """Triagem semântica só com a base (não depende da planta)."""

    # Curvas > 45° dentro de uma aresta. As CORREDOR são preexistentes
    # (M3.2.3B/F5.1A/F5.1B, desvio de rua na mesma via) — pendência; as
    # ACESSO são o gancho final do eixo até o ponto, já na chegada.
    CURVA_CORREDOR_PENDENTE = {'E0091', 'E0156', 'E0163', 'E0267'}
    GANCHO_DE_CHEGADA = {'E0647', 'E0672', 'E0697', 'E0721', 'E0723', 'E0811', 'E0921', 'E1049', 'E1102',
                         'E1103', 'E1226', 'E1281', 'E1466', 'E1652', 'E1653', 'E1857', 'E2010'}

    def test_curvas_escondidas(self):
        root = self.applied_copy()   # estado F5.1B.1 (a working tree já tem a F5.1C.1 e a F5.1C.2)
        s = V.conferir_semantica(root)
        curvas = {eid: tipo for eid, tipo, _, _, _ in s['curva_escondida']}
        self.assertEqual({e for e, t in curvas.items() if t == 'CORREDOR'}, self.CURVA_CORREDOR_PENDENTE)
        self.assertEqual({e for e, t in curvas.items() if t != 'CORREDOR'}, self.GANCHO_DE_CHEGADA)
        # Na passagem e nas ruas que ela liga, nenhuma curva escondida.
        self.assertFalse(set(curvas) & (ADICIONADAS | {'E0054'}))
        # Todo gancho termina num ponto de aproximação (é a chegada, não meio de rota).
        base = C.parse(C.read_files(root))
        for eid in self.GANCHO_DE_CHEGADA:
            self.assertTrue(base.edges[eid]['origem'].startswith('P|'), eid)

    def test_via_coerente_com_a_direcao(self):
        self.assertEqual(V.conferir_semantica(C.PROJECT_ROOT)['via_x_direcao'], [])

    def test_coincidentes_opostos(self):
        antes = V.conferir_semantica(self.root)['coincidentes_opostos']
        self.applied_copy()
        depois = V.conferir_semantica(self.root)['coincidentes_opostos']
        # Nenhum par coincidente novo; nenhum envolve os pontos auditados.
        self.assertLessEqual(set(depois), set(antes))
        self.assertEqual(len(depois), 504)
        # Só um par toca os pontos auditados: PA0863 (TT BRASIL, Avenida R)
        # coincide no eixo com o PA0320 do quarteirão Q-R — convenção dos pontos
        # de avenida. O PA0863 fica a 7 px da própria fachada; o ambíguo é o
        # PA0320 (AMBIGUOS_PENDENTES).
        self.assertEqual([p for p in depois if set(p) & ContraAPlanta.AUDITADOS], [('P|PA0320', 'P|PA0863')])


if __name__ == '__main__':
    unittest.main()
