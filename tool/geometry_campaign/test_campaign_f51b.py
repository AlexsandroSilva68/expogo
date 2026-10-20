"""Testes do lote F5.1B (Ala Leste: Ruas 8, 7 e 4 entre as Avenidas O e R;
passagem da Rua 15 entre as Avenidas Q e R) e da extensão da ferramenta para
redefinir e remover traçado herdado.

Toda escrita acontece em CÓPIAS temporárias. A baseline do F5.1B é
reconstruída do Git — fixture pós-M2 + traçado vazio do M3.2.3A + M3.2.3B +
F5.1A aplicadas pela própria ferramenta — e nunca é a working tree, que só é
LIDA nos testes de integridade operacional.

A conferência contra a planta (PNG local, fora do git) roda só onde ela existe.

    python -m unittest discover -s tool/geometry_campaign -p "test_*.py" -v
"""
from __future__ import annotations

import copy
import json
import os
import shutil
import subprocess
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'approach_audit'))

import campaign as C  # noqa: E402
import gerar_lote_f51b as G  # noqa: E402
import pos_m2_fixture as POS  # noqa: E402
import validar_planta as V  # noqa: E402
from test_campaign import HEADER_ONLY, XLSX, edit_csv_field, fpath, hashes, sha, working_tree_hashes  # noqa: E402

MANIFEST = os.path.join(HERE, 'lote_f51b.json')
F51A = os.path.join(HERE, 'lote_f51a.json')
M323B = os.path.join(HERE, 'lote_m323b.json')
F51B1 = os.path.join(HERE, 'lote_f51b1.json')
F51C1 = os.path.join(HERE, 'lote_f51c1.json')
F51C2 = os.path.join(HERE, 'lote_f51c2.json')
SCRIPT = os.path.join(HERE, 'campaign.py')

CRUZ = {'X|Rua %s|Avenida %s' % (r, a): y for r, y in (('8', '1727'), ('7', '1880'), ('4', '2321'))
        for a in 'OPQR'}
CRUZ['X|Rua 15|Avenida R'] = '540'
RUA8 = ['P|PA' + p for p in '0012 0071 0318 0336 0491 0569 0616 0750 0783 0817 0838 0203 0215'.split()]
RUA7 = ['P|PA' + p for p in '0066 0103 0247 0323 0342 0449 0492 0605 0613 0761 0810 0839 0841'.split()]
RUA4 = ['P|PA' + p for p in '0063 0187 0378 0534 0610 0621 0309 0205 0206 0778 0779'.split()]
QUADRA = ['P|PA' + p for p in '0013 0072 0104 0217 0324 0337 0450 0493 0617 0784 0811 0840 0842'.split()]
WC = 'W|WC026'
MOVIDOS = sorted(list(CRUZ) + RUA8 + RUA7 + RUA4 + QUADRA + [WC])
PROTEGIDOS_MOVIDOS = ['P|PA0205', 'P|PA0206', 'P|PA0309', 'P|PA0778', 'P|PA0779']
NOVOS_TRACADOS = {
    'E0091': ([[2135, 1727]], '141', '203'),
    'E0697': ([[2135, 1727]], '70.5', '132.5'),
    'E0721': ([[2135, 1727]], '70.5', '132.5'),
    'E0054': ([[2681, 413], [2681, 540]], '134', '261'),
    'E0802': ([[2681, 413], [2681, 540]], '67.0', '194.0'),
}
ALTERADAS = {
    'E0163': ([[2135, 1880], [2276, 1880]], [[2135, 1880]], '206', '152'),
    'E0724': ([[2276, 1880]], [], '124.5', '70.5'),
    'E1858': ([[2276, 1880]], [], '124.5', '70.5'),
}
PESO_MANTIDO = ['E0703', 'E0704', 'E1845', 'E1846']


def baseline_copy() -> str:
    """Pós-M2 (do Git) + traçado vazio do M3.2.3A + M3.2.3B + F5.1A."""
    root = POS.make_copy()
    with open(fpath(root, C.GEOMETRIA), 'wb') as f:
        f.write(HEADER_ONLY)
    for m in (M323B, F51A):
        C.commit(C.prepare(C.load_manifest(m), root, 'apply'))
    return root


def operacional_ate_f51b() -> str:
    """Cópia da base operacional (working tree) com as campanhas seguintes
    revertidas, do topo para baixo (F5.1C.2, F5.1C.1, F5.1B.1): é a base operacional no
    fim da F5.1B. A working tree só é lida."""
    op = POS.make_copy()
    for rel in C.ALL_FILES:
        shutil.copyfile(fpath(C.PROJECT_ROOT, rel), fpath(op, rel))
    for manifesto in (F51C2, F51C1, F51B1):
        C.commit(C.prepare(C.load_manifest(manifesto), op, 'revert'))
    return op


def geometria(root) -> dict:
    out = {}
    for line in open(fpath(root, C.GEOMETRIA), encoding='utf-8').read().splitlines()[1:]:
        eid, _, x, y = line.split(',')
        out.setdefault(eid, []).append([float(x), float(y)])
    return out


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.wt = working_tree_hashes()
        cls.man = C.load_manifest(MANIFEST)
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


# ---------------------------------------------------------------------------
class Manifesto(Base):
    def test_completo_e_coerente(self):
        m = self.man
        self.assertEqual(m['campanha'], 'F5.1B')
        self.assertEqual(m['contagens'], {
            'pois': 1, 'cruzamentos': 13, 'pontos_aproximacao': 50, 'arestas_incidentes': 178,
            'pesos_alterados': 96, 'pesos_corredor': 20, 'pesos_acesso': 72, 'arestas_com_geometria': 5,
            'geometrias_redefinidas': 1, 'geometrias_removidas': 2})
        self.assertEqual(sorted(n['id'] for n in m['nos']), MOVIDOS)
        self.assertEqual(len(m['arestas_incidentes_sem_alteracao']), 78)

    def test_eixos_decididos(self):
        for n in self.man['nos']:
            nid, y = n['id'], n['y_depois']
            with self.subTest(no=nid):
                if nid in CRUZ:
                    self.assertEqual(y, CRUZ[nid])
                elif nid in RUA8:
                    self.assertEqual((n['y_antes'], y), ('1665', '1727'))
                elif nid in RUA7:
                    self.assertEqual((n['y_antes'], y), ('1826', '1880'))
                elif nid in RUA4:
                    self.assertEqual((n['y_antes'], y), ('2380', '2321'))
                elif nid in QUADRA:
                    self.assertEqual((n['y_antes'], y), ('1745.5', '1803.5'))
                else:
                    self.assertEqual((nid, n['y_antes'], y), (WC, '1826.0', '1880.0'))

    def test_fronteiras_e_avenidas_nao_entram(self):
        ids = {n['id'] for n in self.man['nos']}
        for nid in ('X|Rua 8|Avenida N', 'X|Rua 7|Avenida N', 'X|Rua 14|Avenida R', 'X|Rua 15|Avenida Q'):
            self.assertNotIn(nid, ids)
        for n in self.man['nos']:
            if n['identidade']['tipo'] == 'CRUZAMENTO':
                self.assertIn(n['identidade']['avenida'], ['Avenida %s' % a for a in 'OPQR'])

    def test_tracados_novos_alterados_e_herdados(self):
        com = {e['id']: e for e in self.man['arestas'] if e['geometria']}
        alt = {e['id']: e for e in self.man['geometria_herdada_alterada']}
        for eid, (g, p0, p1) in NOVOS_TRACADOS.items():
            with self.subTest(eid=eid):
                self.assertEqual(com[eid]['geometria'], g)
                self.assertEqual((com[eid]['peso_antes'], com[eid]['peso_depois']), (p0, p1))
        for eid, (antes, depois, p0, p1) in ALTERADAS.items():
            with self.subTest(eid=eid):
                self.assertEqual((alt[eid]['antes'], alt[eid]['depois']), (antes, depois))
                e = next(a for a in self.man['arestas'] if a['id'] == eid)
                self.assertEqual((e['peso_antes'], e['peso_depois']), (p0, p1))
        herdada = {e['id'] for e in self.man['geometria_herdada']}
        self.assertEqual(herdada, {'E0156', 'E0723', 'E0811', 'E1281', 'E1857',
                                   'E0267', 'E0647', 'E0672', 'E0921', 'E1226', 'E1466'})

    def test_peso_mantido_dos_pontos_empilhados(self):
        base = self.base()
        self.assertEqual(sorted(e['id'] for e in self.man['arestas_incidentes_peso_mantido']), PESO_MANTIDO)
        for eid in PESO_MANTIDO:
            row = base.edges[eid]
            a, b = base.nodes[row['origem']], base.nodes[row['destino']]
            with self.subTest(eid=eid):
                self.assertEqual(row['peso'], '1')
                self.assertEqual((a['x'], a['y']), (b['x'], b['y']))  # empilhado: comprimento 0

    def test_protegidos_movidos_declarados_e_restantes_intactos(self):
        self.assertEqual(sorted(e['id'] for e in self.man['protegidos_movidos']), PROTEGIDOS_MOVIDOS)
        for e in self.man['protegidos_movidos']:
            with self.subTest(id=e['id']):
                self.assertEqual((e['y_antes'], e['y_depois']), ('2380', '2321'))
                self.assertEqual(self.f51a['protegidos']['nos'][e['id']]['y'], '2380')
        prot = self.man['protegidos']['nos']
        self.assertFalse(set(prot) & set(PROTEGIDOS_MOVIDOS))
        self.assertTrue({'P|PA0029', 'P|PA0391', 'P|PA0790', 'P|PA0668', 'P|PA0302',
                         'P|PA0666', 'P|PA0786', 'P|PA0315'} <= set(prot))

    def test_baseline_e_a_saida_da_f51a(self):
        self.assertEqual(self.man['baseline']['sha256'], self.f51a['saida']['sha256'])
        self.assertEqual(hashes(self.root), self.man['baseline']['sha256'])

    def test_gerador_reproduz_o_manifesto(self):
        esperado = json.load(open(MANIFEST, encoding='utf-8'))
        self.assertEqual(G.gerar(self.root), esperado)
        self.assertEqual(G.gerar(C.PROJECT_ROOT), esperado)   # F5.1B.1 por cima: revert em memória

    def test_manifesto_malformado_recusado(self):
        alt0 = lambda m: m['geometria_herdada_alterada'][0]  # noqa: E731
        for mut in (
            lambda m: m.pop('saida'),
            lambda m: alt0(m).update(antes=[]),
            lambda m: alt0(m).update(depois=alt0(m)['antes']),
            lambda m: alt0(m).update(justificativa=' '),
            lambda m: m['geometria_herdada_alterada'].append(copy.deepcopy(alt0(m))),
            lambda m: m['geometria_herdada'].append({'id': alt0(m)['id'], 'identidade': alt0(m)['identidade'],
                                                     'geometria': [[1, 1]]}),
            lambda m: m['contagens'].pop('geometrias_removidas'),
            lambda m: m['protegidos_movidos'].append({'id': 'P|PA0001', 'justificativa': 'x'}),
            lambda m: next(a for a in m['arestas'] if a['id'] == 'E0163').update(geometria=[[1, 1]]),
        ):
            m = copy.deepcopy(self.man)
            mut(m)
            with self.assertRaises((C.CampaignError, KeyError)):
                C.validate_manifest(m)


# ---------------------------------------------------------------------------
class Derivacao(Base):
    def test_derivacao_recalcula_tudo(self):
        s = C.derive(self.man, self.base())
        self.assertEqual(s['contagens'], self.man['contagens'])
        self.assertEqual(len(s['incidentes']), 178)
        self.assertEqual(s['peso_mantido'], PESO_MANTIDO)

    def test_antes_da_alterada_divergente_recusado(self):
        m = copy.deepcopy(self.man)
        m['geometria_herdada_alterada'][0]['antes'] = [[2135, 1881], [2276, 1880]]
        with self.assertRaises(C.CampaignError):
            C.derive(m, self.base())
        with self.assertRaises(C.CampaignError):
            C.prepare(m, self.root, 'apply')

    def test_remover_tracado_sem_mover_o_no_gera_diagonal_e_e_recusado(self):
        # Sem a mudança do cruzamento O, a remoção do traçado de E0724 deixa a
        # aresta diagonal: a derivação recusa.
        m = copy.deepcopy(self.man)
        m['nos'] = [n for n in m['nos'] if n['id'] != 'X|Rua 7|Avenida O']
        with self.assertRaises(C.CampaignError):
            C.derive(m, self.base())

    def test_tracado_ausente_gera_diagonal_e_e_recusado(self):
        for eid in NOVOS_TRACADOS:
            m = copy.deepcopy(self.man)
            for e in m['arestas']:
                if e['id'] == eid:
                    e['geometria'] = []
            with self.subTest(eid=eid), self.assertRaisesRegex(C.CampaignError, 'diagonal'):
                C.derive(m, self.base())

    def test_herdada_intacta_nao_pode_ser_tocada(self):
        m = copy.deepcopy(self.man)
        alt = m['geometria_herdada_alterada'].pop(0)
        m['geometria_herdada'].append({'id': alt['id'], 'identidade': alt['identidade'], 'geometria': alt['antes']})
        with self.assertRaises(C.CampaignError):
            C.validate_manifest(m)
            C.derive(m, self.base())

    def test_ponto_empilhado_deixado_para_tras_recusado(self):
        m = copy.deepcopy(self.man)
        m['nos'] = [n for n in m['nos'] if n['id'] != 'P|PA0206']
        m['protegidos_movidos'] = [e for e in m['protegidos_movidos'] if e['id'] != 'P|PA0206']
        with self.assertRaisesRegex(C.CampaignError, 'coincide'):
            C.derive(m, self.base())

    def test_poi_wc_sem_contagem_recusado(self):
        m = copy.deepcopy(self.man)
        m['contagens'].pop('pois')
        with self.assertRaisesRegex(C.CampaignError, 'POI_WC'):
            C.derive(m, self.base())


# ---------------------------------------------------------------------------
class ApplyRevert(Base):
    def test_baseline_reconhecida(self):
        self.assertEqual(C.status(self.man, self.root), C.BASELINE)

    def test_apply_produz_a_saida_do_manifesto(self):
        self.applied_copy()
        self.assertEqual(hashes(self.root), self.man['saida']['sha256'])
        self.assertEqual(C.status(self.man, self.root), C.APLICADO)
        self.assertEqual(C.residues(self.root), [])

    def test_geometria_resultante(self):
        antes = geometria(self.root)
        self.applied_copy()
        depois = geometria(self.root)
        for eid, (g, _, _) in NOVOS_TRACADOS.items():
            self.assertNotIn(eid, antes)
            self.assertEqual(depois[eid], [[float(x), float(y)] for x, y in g])
        self.assertEqual(depois['E0163'], [[2135.0, 1880.0]])
        for eid in ('E0724', 'E1858'):
            self.assertIn(eid, antes)
            self.assertNotIn(eid, depois)
        for eid in set(antes) - set(ALTERADAS):
            self.assertEqual(depois[eid], antes[eid], eid)

    def test_so_campos_autorizados_mudam(self):
        before = self.base()
        self.applied_copy()
        after = self.base()
        nd = {k for k in before.nodes if before.nodes[k] != after.nodes[k]}
        ed = {k for k in before.edges if before.edges[k] != after.edges[k]}
        self.assertEqual(sorted(nd), MOVIDOS)
        self.assertEqual(len(ed), 96)
        for k in nd:
            self.assertEqual({c for c in C.NOS_COLS if before.nodes[k][c] != after.nodes[k][c]}, {'y'})
        for k in ed:
            self.assertEqual({c for c in C.ARESTAS_COLS if before.edges[k][c] != after.edges[k][c]}, {'peso'})
        for eid in PESO_MANTIDO:
            self.assertEqual(before.edges[eid], after.edges[eid])
        self.assertTrue(all(before.nodes[k]['x'] == after.nodes[k]['x'] for k in before.nodes))
        self.assertEqual(list(before.edges), list(after.edges))  # topologia: mesmas arestas

    def test_reaplicacao_recusada(self):
        self.applied_copy()
        with self.assertRaisesRegex(C.CampaignError, 'já aplicada'):
            C.prepare(self.man, self.root, 'apply')

    def test_revert_sem_aplicacao_recusado(self):
        with self.assertRaisesRegex(C.CampaignError, 'não está aplicada'):
            C.prepare(self.man, self.root, 'revert')

    def test_revert_duplicado_recusado(self):
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        with self.assertRaisesRegex(C.CampaignError, 'não está aplicada'):
            C.prepare(self.man, self.root, 'revert')

    def test_apply_revert_volta_byte_a_byte_a_f51a(self):
        original = {rel: open(fpath(self.root, rel), 'rb').read() for rel in C.FILES}
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual({rel: open(fpath(self.root, rel), 'rb').read() for rel in C.FILES}, original)
        self.assertEqual(C.status(self.man, self.root), C.BASELINE)
        self.assertEqual(C.status(self.f51a, self.root), C.APLICADO)

    def test_traçado_depois_adulterado_impede_revert(self):
        self.applied_copy()
        data = open(fpath(self.root, C.GEOMETRIA), 'rb').read().replace(b'E0163,1,2135,1880', b'E0163,1,2135,1881')
        with open(fpath(self.root, C.GEOMETRIA), 'wb') as f:
            f.write(data)
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'revert')

    def test_traçado_antes_adulterado_impede_apply(self):
        data = open(fpath(self.root, C.GEOMETRIA), 'rb').read().replace(b'E0724,1,2276,1880', b'E0724,1,2276,1879')
        with open(fpath(self.root, C.GEOMETRIA), 'wb') as f:
            f.write(data)
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'apply')

    def test_encadeamento_campanhas_anteriores_nao_revertem_por_baixo(self):
        self.applied_copy()
        for m in (self.f51a, self.m323b):
            for op in ('apply', 'revert'):
                with self.subTest(campanha=m['campanha'], op=op), self.assertRaises(C.CampaignError):
                    C.prepare(m, self.root, op)

    def test_cadeia_completa_volta_ao_pos_m2(self):
        self.applied_copy()
        for m in (self.man, self.f51a, self.m323b):
            C.commit(C.prepare(m, self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, C.NOS)), POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(sha(fpath(self.root, C.ARESTAS)), POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(open(fpath(self.root, C.GEOMETRIA), 'rb').read(), HEADER_ONLY)

    def test_estado_parcial_recusado(self):
        aplicado = baseline_copy()
        self.addCleanup(shutil.rmtree, aplicado, True)
        C.commit(C.prepare(self.man, aplicado, 'apply'))
        shutil.copyfile(fpath(aplicado, C.NOS), fpath(self.root, C.NOS))
        for op in ('apply', 'revert'):
            with self.assertRaisesRegex(C.CampaignError, 'PARCIAL'):
                C.prepare(self.man, self.root, op)

    def test_protegido_restante_alterado_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0391', 'y', '1934')
        with self.assertRaisesRegex(C.CampaignError, 'protegido'):
            C.prepare(self.man, self.root, 'apply')

    def test_peso_mantido_alterado_recusado(self):
        edit_csv_field(self.root, C.ARESTAS, 'E0703', 'peso', '0')
        with self.assertRaisesRegex(C.CampaignError, 'sem alteração E0703'):
            C.prepare(self.man, self.root, 'apply')

    def test_xlsx_nunca_e_tocado(self):
        before = sha(fpath(self.root, XLSX))
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, XLSX)), before)


# ---------------------------------------------------------------------------
def _declaracao(m, pid):
    return next(e for e in m['protegidos_movidos'] if e['id'] == pid)


def _no(m, nid):
    return next(n for n in m['nos'] if n['id'] == nid)


class ManifestoAdulterado(Base):
    """Cópia adulterada do manifesto, exercida pela CLI real (sem testes)."""

    def run_cli(self, manifesto, *args):
        p = subprocess.run([sys.executable, SCRIPT, *args, manifesto, '--raiz', self.root], capture_output=True,
                           text=True, encoding='utf-8', errors='replace')
        return p.returncode, p.stdout + p.stderr

    def manifesto_adulterado(self, mut):
        m = copy.deepcopy(self.man)
        mut(m)
        path = os.path.join(self.root, 'lote_adulterado.json')
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(m, f, ensure_ascii=False)
        return m, path

    def assert_recusado(self, mut, padrao, op='apply'):
        m, path = self.manifesto_adulterado(mut)
        before = hashes(self.root)
        rc, out = self.run_cli(path, op, '--write')
        self.assertEqual(rc, 3, out)
        self.assertRegex(out, padrao)
        self.assertEqual(hashes(self.root), before)
        with self.assertRaisesRegex(C.CampaignError, padrao):
            C.validate_manifest(m)
            C.prepare(m, self.root, op)


class ProtegidosMovidos(ManifestoAdulterado):
    """Achado da auditoria Codex: protegidos_movidos era só registro. Agora a
    proteção herdada da F5.1A é comparada com o que a F5.1B move: todo nó
    protegido movido exige declaração explícita (antes/depois), e nada além
    deles. Os cenários reproduzem o experimento da auditoria pela CLI, com uma
    cópia adulterada do manifesto."""

    # Cenários 1 e 10.
    def test_manifesto_correto_aplica_e_reverte_byte_a_byte(self):
        original = hashes(self.root)
        rc, out = self.run_cli(MANIFEST, 'apply', '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(hashes(self.root), self.man['saida']['sha256'])
        rc, out = self.run_cli(MANIFEST, 'revert', '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(hashes(self.root), original)
        self.assertEqual(original, self.f51a['saida']['sha256'])

    # Cenário 2 (o experimento da auditoria).
    def test_sem_a_chave_recusado(self):
        self.assert_recusado(lambda m: m.pop('protegidos_movidos'), 'sem a chave protegidos_movidos')

    def test_sem_a_chave_revert_tambem_recusado(self):
        self.applied_copy()
        self.assert_recusado(lambda m: m.pop('protegidos_movidos'), 'sem a chave protegidos_movidos', 'revert')

    # Cenário 3.
    def test_lista_vazia_recusada(self):
        self.assert_recusado(lambda m: m.update(protegidos_movidos=[]), 'protegidos_movidos vazio')

    # Cenário 4.
    def test_sem_pa0206_recusado(self):
        self.assert_recusado(lambda m: m['protegidos_movidos'].remove(_declaracao(m, 'P|PA0206')),
                             r"sem declaração: \['P\|PA0206'\]")

    # Cenário 5.
    def test_id_extra_movido_mas_nao_protegido_recusado(self):
        def mut(m):
            n = _no(m, 'P|PA0063')
            m['protegidos_movidos'].append({'id': n['id'], 'y_antes': n['y_antes'], 'y_depois': n['y_depois'],
                                            'justificativa': 'indevido'})
        self.assert_recusado(mut, r"sem nó protegido herdado movido: \['P\|PA0063'\]")

    def test_id_extra_protegido_mas_nao_movido_recusado(self):
        self.assert_recusado(
            lambda m: m['protegidos_movidos'].append({'id': 'P|PA0391', 'y_antes': '1869', 'y_depois': '1880',
                                                      'justificativa': 'indevido'}),
            'não está no delta')

    # Cenário 6.
    def test_y_antes_errado_recusado(self):
        self.assert_recusado(lambda m: _declaracao(m, 'P|PA0205').update(y_antes='2379'),
                             r'P\|PA0205: y_antes declarado')

    def test_y_antes_coerente_mas_diferente_do_herdado_recusado(self):
        def mut(m):
            _declaracao(m, 'P|PA0205').update(y_antes='2379')
            _no(m, 'P|PA0205').update(y_antes='2379')
        self.assert_recusado(mut, 'protegido herdado em')

    # Cenário 7.
    def test_y_depois_errado_recusado(self):
        self.assert_recusado(lambda m: _declaracao(m, 'P|PA0779').update(y_depois='2320'),
                             r'P\|PA0779: y_depois declarado')

    # Cenário 8: o movimento real (delta ou base) não corresponde à declaração.
    def test_movimento_do_delta_diverge_da_declaracao_recusado(self):
        self.assert_recusado(lambda m: _no(m, 'P|PA0778').update(y_depois='2300'),
                             r'P\|PA0778: y_depois declarado')

    def test_movimento_real_na_base_diverge_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0206', 'y', '2300')
        before = hashes(self.root)
        rc, out = self.run_cli(MANIFEST, 'apply', '--write')
        self.assertEqual(rc, 3, out)
        self.assertEqual(hashes(self.root), before)

    # Caso G: proteção herdada some da lista sem autorização.
    def test_protecao_retirada_sem_declaracao_recusada(self):
        self.assert_recusado(lambda m: m['protegidos']['nos'].pop('P|PA0391'),
                             r'proteção de P\|PA0391 retirada sem declaração')

    def test_aresta_protegida_retirada_sem_tratamento_recusada(self):
        self.assert_recusado(lambda m: m['protegidos']['arestas'].pop('E0895'),
                             'proteção da aresta E0895 retirada')

    def test_gerador_exige_autorizacao_explicita(self):
        original = dict(G.PROTEGIDOS_MOVIDOS)
        self.addCleanup(lambda: (G.PROTEGIDOS_MOVIDOS.clear(), G.PROTEGIDOS_MOVIDOS.update(original)))
        G.PROTEGIDOS_MOVIDOS.pop('P|PA0206')
        with self.assertRaisesRegex(SystemExit, 'Protegidos movidos'):
            G.gerar(self.root)
        G.PROTEGIDOS_MOVIDOS.update(original)
        G.PROTEGIDOS_MOVIDOS['P|PA0391'] = 'indevido'
        with self.assertRaisesRegex(SystemExit, 'Protegidos movidos'):
            G.gerar(self.root)

    # Cenário 9.
    def test_revert_com_protegido_divergente_recusado(self):
        self.applied_copy()
        edit_csv_field(self.root, C.NOS, 'P|PA0206', 'y', '2320')
        before = hashes(self.root)
        rc, out = self.run_cli(MANIFEST, 'revert', '--write')
        self.assertEqual(rc, 3, out)
        self.assertEqual(hashes(self.root), before)

    def test_campanhas_sem_protegido_movido_nao_exigem_declaracao(self):
        for m in (self.m323b, self.f51a):
            with self.subTest(campanha=m['campanha']):
                self.assertNotIn('protegidos_movidos', m)
                C.check_protection_chain(m)


# ---------------------------------------------------------------------------
class Ancestralidade(ManifestoAdulterado):
    """Reauditoria Codex: sem ``baseline.campanha_anterior`` a ferramenta
    tratava o manifesto como campanha inicial e não carregava a proteção
    herdada. Agora a ancestralidade vem dos HASHES: a baseline da F5.1B é a
    saída da F5.1A, e omitir o campo é recusado. Só a baseline inicial
    reconhecida (pós-M2 + traçado vazio) dispensa a declaração."""

    def bytes_da_base(self):
        return {rel: open(fpath(self.root, rel), 'rb').read() for rel in C.FILES}

    def sem_ancestralidade(self):
        def mut(m):
            m.pop('protegidos_movidos')
            m['baseline'].pop('campanha_anterior')
        return self.manifesto_adulterado(mut)

    def assert_recusa_sem_escrita(self, *args):
        _, path = self.sem_ancestralidade()
        before = self.bytes_da_base()
        rc, out = self.run_cli(path, *args)
        self.assertEqual(rc, 3, out)
        self.assertIn('RECUSADO (nada foi escrito por esta chamada)', out)
        self.assertIn('a baseline é a saída de F5.1A; campanha_anterior é obrigatória', out)
        self.assertEqual(self.bytes_da_base(), before)   # byte a byte
        self.assertEqual(C.residues(self.root), [])     # nem journal, lock ou temporário

    # O bypass encontrado, nos quatro fluxos da CLI.
    def test_bypass_status_recusado(self):
        self.assert_recusa_sem_escrita('status')

    def test_bypass_validate_recusado(self):
        self.assert_recusa_sem_escrita('validate')

    def test_bypass_apply_write_recusado_antes_da_escrita(self):
        self.assertEqual(hashes(self.root), self.man['baseline']['sha256'])
        self.assert_recusa_sem_escrita('apply', '--write')

    def test_bypass_revert_write_recusado_antes_da_escrita(self):
        self.applied_copy()
        self.assertEqual(hashes(self.root), self.man['saida']['sha256'])
        self.assert_recusa_sem_escrita('revert', '--write')

    def test_omitir_so_campanha_anterior_tambem_recusado(self):
        self.assert_recusado(lambda m: m['baseline'].pop('campanha_anterior'), 'campanha_anterior é obrigatória')

    def test_campanha_anterior_divergente_recusada(self):
        self.assert_recusado(lambda m: m['baseline'].update(campanha_anterior='M3.2.3B'),
                             r"campanha_anterior M3.2.3B, mas a baseline é a saída de \['F5.1A'\]")

    def test_sem_anterior_e_baseline_desconhecida_recusada(self):
        m = copy.deepcopy(self.man)
        m['baseline'].pop('campanha_anterior')
        m['baseline']['sha256'] = dict(m['baseline']['sha256'], **{C.NOS: '0' * 64})
        with self.assertRaisesRegex(C.CampaignError, 'inicial reconhecida'):
            C.check_ancestry(m)

    def test_raiz_nao_pode_declarar_anterior(self):
        m = copy.deepcopy(self.m323b)
        m['baseline']['campanha_anterior'] = 'F5.1A'
        with self.assertRaisesRegex(C.CampaignError, 'nenhuma campanha conhecida'):
            C.check_ancestry(m)

    # Controles.
    def test_f51b_integra_continua_valida(self):
        self.assertEqual(self.run_cli(MANIFEST, 'status')[1].strip(), 'F5.1B: BASELINE')
        rc, out = self.run_cli(MANIFEST, 'validate')
        self.assertEqual(rc, 0, out)
        self.assertEqual(C.check_ancestry(self.man)['campanha'], 'F5.1A')

    def test_cadeia_legitima_reconhece_os_ancestrais(self):
        self.assertIsNone(C.check_ancestry(self.m323b))   # raiz: sem campanha_anterior
        self.assertEqual(C.check_ancestry(self.f51a)['campanha'], 'M3.2.3B')
        self.assertEqual(C.check_ancestry(self.man)['campanha'], 'F5.1A')

    def test_baseline_inicial_reconhecida_e_a_da_m323b(self):
        self.assertNotIn('campanha_anterior', self.m323b['baseline'])
        self.assertEqual(self.m323b['baseline']['sha256'], C.BASELINE_INICIAL)
        raiz = POS.make_copy()
        self.addCleanup(shutil.rmtree, raiz, True)
        with open(fpath(raiz, C.GEOMETRIA), 'wb') as f:
            f.write(HEADER_ONLY)
        self.assertEqual(hashes(raiz), C.BASELINE_INICIAL)
        self.assertEqual(C.status(self.m323b, raiz), C.BASELINE)


# ---------------------------------------------------------------------------
class Transacao(Base):
    def tearDown(self):
        C.CRASH_AT = None

    def test_crash_em_cada_ponto_e_recuperavel(self):
        for point, esperado in (('prepared', 'baseline'), ('troca_0', 'baseline'), ('troca_1', 'baseline'),
                                ('troca_2', 'baseline'), ('committed', 'saida')):
            with self.subTest(point=point):
                root = baseline_copy()
                self.addCleanup(shutil.rmtree, root, True)
                plan = C.prepare(self.man, root, 'apply')
                C.CRASH_AT = point
                with self.assertRaises(C.SimulatedCrash):
                    C.commit(plan)
                C.CRASH_AT = None
                with self.assertRaisesRegex(C.CampaignError, 'recover'):
                    C.prepare(self.man, root, 'apply')
                C.recover(root)
                self.assertEqual(hashes(root), self.man[esperado]['sha256'])
                self.assertEqual(C.residues(root), [])

    def test_excecao_no_meio_faz_rollback(self):
        plan = C.prepare(self.man, self.root, 'apply')
        real = os.replace

        def flaky(a, b):
            if b.endswith('arestas_geometria.csv'):
                raise OSError('falha simulada')
            return real(a, b)
        C.os.replace = flaky
        try:
            with self.assertRaises(OSError):
                C.commit(plan)
        finally:
            C.os.replace = real
        self.assertEqual(hashes(self.root), self.man['baseline']['sha256'])
        self.assertEqual(C.residues(self.root), [])


# ---------------------------------------------------------------------------
class Cli(Base):
    def run_cli(self, *args):
        p = subprocess.run([sys.executable, SCRIPT, *args, '--raiz', self.root], capture_output=True,
                           text=True, encoding='utf-8', errors='replace')
        return p.returncode, p.stdout + p.stderr

    def test_dry_run_write_status_e_revert(self):
        before = hashes(self.root)
        rc, out = self.run_cli('apply', MANIFEST)
        self.assertEqual((rc, hashes(self.root)), (0, before), out)
        rc, out = self.run_cli('apply', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.run_cli('status', MANIFEST)[1].strip(), 'F5.1B: APLICADO')
        self.assertEqual(self.run_cli('apply', MANIFEST, '--write')[0], 3)
        rc, out = self.run_cli('revert', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(hashes(self.root), before)


# ---------------------------------------------------------------------------
class BaseOperacional(Base):
    """A working tree é pós-M2 + M3.2.3B + F5.1A + F5.1B (+ F5.1B.1, a campanha
    seguinte — ver test_campaign_f51b1.py). Só leitura; a reconstrução acontece
    numa cópia."""

    def test_working_tree_e_a_cadeia_ate_f51b(self):
        self.applied_copy()
        op = operacional_ate_f51b()
        self.addCleanup(shutil.rmtree, op, True)
        for rel in C.FILES:
            with self.subTest(rel=rel):
                self.assertEqual(sha(fpath(self.root, rel)), sha(fpath(op, rel)))
        self.assertEqual(C.status(self.man, op), C.APLICADO)

    def test_validate_da_working_tree(self):
        op = operacional_ate_f51b()
        self.addCleanup(shutil.rmtree, op, True)
        r = C.validate(self.man, op)
        self.assertEqual(r['estado'], C.APLICADO)
        self.assertEqual(r['contagens'], self.man['contagens'])

    def test_working_tree_sem_residuo(self):
        self.assertEqual(C.residues(C.PROJECT_ROOT), [])


# ---------------------------------------------------------------------------
@unittest.skipUnless(V.planta_disponivel(), 'planta de referência local ausente (fora do git)')
class ContraAPlanta(Base):
    """Conferência local contra a planta oficial: só onde a PNG existe."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.planta = V.Planta()

    def test_ala_leste_resolvida_sem_regressao(self):
        antes = V.conferir(self.root, self.planta)
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        self.assertEqual(len(antes['sinalizadas']), 78)
        # Nenhum alerta novo; os que ficam já existiam com o mesmo trecho.
        self.assertTrue(depois['sinalizadas'] <= antes['sinalizadas'])
        for eid in depois['sinalizadas']:
            self.assertEqual(depois['trechos'][eid], antes['trechos'][eid], eid)
        restantes = {e: self.base().edges[e]['via'] for e in depois['sinalizadas']}
        self.assertEqual(set(restantes.values()), {'Rua 6', 'Rua 16'})  # ambas pendências da 5.1C
        self.assertEqual(max(depois['com_tracado'].values()), 0)

    def test_rua16_pq_divergencia_preexistente_pendente(self):
        """Rua 16 P–Q: o segmento em y=291 atravessa o preenchimento de JMD II
        (x ~2505–2533, 29 px). É divergência espacial PREEXISTENTE entre a
        geometria e a planta, pendente de validação/correção na 5.1C — não é
        geometria validada. Este teste só prova que a F5.1B não a criou nem a
        agravou."""
        rua16 = {'E0139', 'E0464', 'E1503', 'E1850'}
        antes = V.conferir(self.root, self.planta)
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        base = self.base()
        sinal_rua16 = {e for e in depois['sinalizadas'] if base.edges[e]['via'] == 'Rua 16'}
        self.assertEqual(sinal_rua16, rua16)                 # continuam conhecidas (e pendentes)
        self.assertTrue(rua16 <= antes['sinalizadas'])       # já existiam antes da F5.1B
        for eid in rua16:
            with self.subTest(eid=eid):
                self.assertEqual(antes['trechos'][eid], 29)
                self.assertLessEqual(depois['trechos'][eid], antes['trechos'][eid])  # não agravada
        delta = ({e['id'] for e in self.man['arestas']} | {e['id'] for e in self.man['arestas_incidentes_sem_alteracao']}
                 | {e['id'] for e in self.man['arestas_incidentes_peso_mantido']})
        self.assertFalse(rua16 & delta)                      # a F5.1B não as toca

    def test_nenhuma_aresta_do_lote_toca_estande(self):
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        ids = ([e['id'] for e in self.man['arestas']] +
               [e['id'] for e in self.man['arestas_incidentes_sem_alteracao']] +
               [e['id'] for e in self.man['arestas_incidentes_peso_mantido']])
        self.assertEqual({i: depois['trechos'][i] for i in ids if depois['trechos'][i]}, {})


if __name__ == '__main__':
    unittest.main()
