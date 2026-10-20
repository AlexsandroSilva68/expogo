"""Testes do lote F5.1A (Anexo Oeste: Rua 4 e Rua 5 entre as Avenidas C e F)
e das extensões da ferramenta para campanhas encadeadas.

Toda escrita acontece em CÓPIAS temporárias. A baseline do F5.1A é
reconstruída do Git — fixture pós-M2 (``tool/approach_audit``) + traçado vazio
do M3.2.3A + M3.2.3B aplicada pela própria ferramenta — e nunca é a working
tree. A working tree só é LIDA, nos testes de integridade operacional.

A conferência contra a planta (PNG local, fora do git) roda só onde ela
existe; sem ela esses testes são pulados e os demais continuam valendo.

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
import gerar_lote_f51a as G  # noqa: E402
import pos_m2_fixture as POS  # noqa: E402
import validar_planta as V  # noqa: E402
from test_campaign import (HEADER_ONLY, OUTROS_PROTEGIDOS, RETIDOS, XLSX, edit_csv_field, fpath,  # noqa: E402
                           hashes, sha, working_tree_hashes)

MANIFEST = os.path.join(HERE, 'lote_f51a.json')
M323B = os.path.join(HERE, 'lote_m323b.json')
SCRIPT = os.path.join(HERE, 'campaign.py')

CRUZ_RUA5 = ['X|Rua 5|Avenida %s' % a for a in 'CDE']
CRUZ_RUA4 = ['X|Rua 4|Avenida %s' % a for a in 'CDEF']
PONTOS_RUA5 = ['P|PA' + p for p in '0346 0348 0142 0562 0688 0440 0769 0178 0468 0190 0588'.split()]
PONTOS_RUA4 = ['P|PA' + p for p in '0437 0830 0089 0107 0328 0168 0795 0353 0884 0058 0245'.split()]
CONTROLE = 'C|CTR003'
MOVIDOS = sorted(CRUZ_RUA5 + CRUZ_RUA4 + PONTOS_RUA5 + PONTOS_RUA4 + [CONTROLE])
TRACADOS = {
    'E0267': ('X|Rua 5|Avenida E', 'X|Rua 5|Avenida F', [[800, 2230]], '151', '221'),
    'E0647': ('P|PA0178', 'X|Rua 5|Avenida F', [[800, 2230]], '113.2', '183.2'),
    'E1226': ('P|PA0468', 'X|Rua 5|Avenida F', [[800, 2230]], '113.2', '183.2'),
    'E0672': ('P|PA0190', 'X|Rua 5|Avenida F', [[800, 2230]], '37.8', '107.8'),
    'E1466': ('P|PA0588', 'X|Rua 5|Avenida F', [[800, 2230]], '37.8', '107.8'),
    'E0921': ('P|PA0315', 'X|Rua 4|Avenida F', [[800, 2380]], '738.0', '792.0'),
}
PESO_MANTIDO = {'E2059': 'PORTAO', 'E2117': 'ACESSO_POI', 'E2118': 'ACESSO_POI'}
FORA_DO_ESCOPO = ['P|PA0666', 'P|PA0786', 'P|PA0315']


F51B = os.path.join(HERE, 'lote_f51b.json')
F51B1 = os.path.join(HERE, 'lote_f51b1.json')
F51C1 = os.path.join(HERE, 'lote_f51c1.json')
F51C2 = os.path.join(HERE, 'lote_f51c2.json')


def operacional_ate_f51a() -> str:
    """Cópia da base operacional (working tree) com as campanhas seguintes
    revertidas, do topo para baixo (F5.1C.2, F5.1C.1, F5.1B.1, F5.1B): é a base operacional no fim
    da F5.1A. A working tree só é lida."""
    op = POS.make_copy()
    for rel in C.ALL_FILES:
        shutil.copyfile(fpath(C.PROJECT_ROOT, rel), fpath(op, rel))
    for manifesto in (F51C2, F51C1, F51B1, F51B):
        C.commit(C.prepare(C.load_manifest(manifesto), op, 'revert'))
    return op


def baseline_copy() -> str:
    """Pós-M2 (do Git) + traçado vazio do M3.2.3A + M3.2.3B aplicada."""
    root = POS.make_copy()
    with open(fpath(root, C.GEOMETRIA), 'wb') as f:
        f.write(HEADER_ONLY)
    C.commit(C.prepare(C.load_manifest(M323B), root, 'apply'))
    return root


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.wt = working_tree_hashes()
        cls.man = C.load_manifest(MANIFEST)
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
        self.assertEqual(m['campanha'], 'F5.1A')
        self.assertEqual(m['contagens'], {
            'controles': 1, 'cruzamentos': 7, 'pontos_aproximacao': 22, 'arestas_incidentes': 108,
            'pesos_alterados': 60, 'pesos_corredor': 12, 'pesos_acesso': 48, 'arestas_com_geometria': 6})
        self.assertEqual(sorted(n['id'] for n in m['nos']), MOVIDOS)
        self.assertEqual(len(m['arestas']), 60)
        self.assertEqual(len(m['arestas_incidentes_sem_alteracao']), 45)
        self.assertEqual({e['id'] for e in m['arestas_incidentes_peso_mantido']}, set(PESO_MANTIDO))

    def test_eixos_medidos_e_so_y(self):
        for n in self.man['nos']:
            rua5 = n['id'] in CRUZ_RUA5 + PONTOS_RUA5
            with self.subTest(no=n['id']):
                self.assertEqual(n['y_depois'], '2230' if rua5 else '2434')
                self.assertEqual(n['y_antes'], '2160' if rua5 else '2380')
                self.assertTrue(n['justificativa'].strip())

    def test_rua5_avenida_f_e_avenidas_nao_entram(self):
        ids = {n['id'] for n in self.man['nos']}
        self.assertNotIn('X|Rua 5|Avenida F', ids)
        for n in self.man['nos']:
            if n['identidade']['tipo'] == 'CRUZAMENTO':
                self.assertIn(n['identidade']['rua'], ('Rua 4', 'Rua 5'))
                self.assertIn(n['identidade']['avenida'], ['Avenida %s' % a for a in 'CDEF'])
        for n in self.man['nos']:
            if n['identidade']['tipo'] == 'APROXIMACAO':
                self.assertIn(n['identidade']['rua'], ('Rua 4', 'Rua 5'))
                self.assertTrue(387 < float(n['identidade']['x']) < 800, n['id'])

    def test_seis_tracados_ortogonais_pela_avenida_f(self):
        com = {e['id']: e for e in self.man['arestas'] if e['geometria']}
        self.assertEqual(set(com), set(TRACADOS))
        for eid, (a, b, g, p0, p1) in TRACADOS.items():
            e = com[eid]
            with self.subTest(eid=eid):
                self.assertEqual((e['identidade']['origem'], e['identidade']['destino']), (a, b))
                self.assertEqual(e['geometria'], g)
                self.assertEqual((e['peso_antes'], e['peso_depois']), (p0, p1))
                self.assertEqual(g[0][0], 800)  # o degrau é a Avenida F

    def test_peso_mantido_so_para_quem_ja_estava_fora_da_regra(self):
        base = self.base()
        for e in self.man['arestas_incidentes_peso_mantido']:
            row = base.edges[e['id']]
            a, b = base.nodes[row['origem']], base.nodes[row['destino']]
            l1 = abs(float(a['x']) - float(b['x'])) + abs(float(a['y']) - float(b['y']))
            with self.subTest(eid=e['id']):
                self.assertEqual(row['tipo'], PESO_MANTIDO[e['id']])
                self.assertEqual(row['peso'], '1')
                self.assertNotEqual(float(row['peso']), l1)

    def test_geometria_herdada_e_a_da_m323b(self):
        herdada = {e['id']: e['geometria'] for e in self.man['geometria_herdada']}
        self.assertEqual(herdada, {e['id']: e['geometria'] for e in self.m323b['arestas'] if e['geometria']})

    def test_baseline_e_a_saida_da_m323b(self):
        self.assertEqual(self.man['baseline']['sha256'], self.m323b['saida']['sha256'])
        self.assertEqual(hashes(self.root), self.man['baseline']['sha256'])

    def test_protegidos_fora_do_delta(self):
        prot = self.man['protegidos']['nos']
        self.assertEqual(sorted(prot), sorted(RETIDOS + OUTROS_PROTEGIDOS + FORA_DO_ESCOPO))
        self.assertTrue({'E1621', 'E1859', 'E0350'} <= set(self.man['protegidos']['arestas']))
        delta = {n['id'] for n in self.man['nos']}
        self.assertFalse(delta & set(prot))

    def test_gerador_reproduz_o_manifesto(self):
        # O manifesto é reproduzível a partir das decisões primárias — da
        # baseline reconstruída do Git e da working tree (lote já aplicado).
        esperado = json.load(open(MANIFEST, encoding='utf-8'))
        self.assertEqual(G.gerar(self.root), esperado)
        op = operacional_ate_f51a()
        self.addCleanup(shutil.rmtree, op, True)
        self.assertEqual(G.gerar(op), esperado)

    def test_manifesto_malformado_recusado(self):
        for mut in (
            lambda m: m.pop('saida'),
            lambda m: m.update(extra=1),
            lambda m: m['nos'][0].update(y_depois=m['nos'][0]['y_antes']),
            lambda m: m['geometria_herdada'].append(copy.deepcopy(m['geometria_herdada'][0])),
            lambda m: m['geometria_herdada'].append({'id': 'E0267', 'identidade': m['arestas'][0]['identidade'],
                                                     'geometria': [[1, 1]]}),
            lambda m: m['arestas_incidentes_peso_mantido'][0].update(justificativa=''),
            lambda m: m['arestas_incidentes_peso_mantido'].append(
                copy.deepcopy(m['arestas_incidentes_sem_alteracao'][0]) | {'justificativa': 'x'}),
            lambda m: m['contagens'].update(outra=1),
            lambda m: m['protegidos']['arestas'].update({'E2059': {}}),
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
        self.assertEqual(len(s['incidentes']), 108)
        self.assertEqual(s['peso_mantido'], sorted(PESO_MANTIDO))

    def test_horizontais_do_recorte_preservam_peso(self):
        sem = [e for e in self.man['arestas_incidentes_sem_alteracao']]
        self.assertEqual({e['identidade']['via'] for e in sem}, {'Rua 4', 'Rua 5'})
        corredores = sorted(e['id'] for e in sem if e['identidade']['tipo'] == 'CORREDOR')
        self.assertEqual(corredores, ['E0216', 'E0217', 'E0218', 'E0265', 'E0266'])

    def test_controle_sem_contagem_recusado(self):
        m = copy.deepcopy(self.man)
        m['contagens'].pop('controles')
        with self.assertRaisesRegex(C.CampaignError, 'CONTROLE'):
            C.derive(m, self.base())

    def test_controle_deixado_para_tras_recusado(self):
        m = copy.deepcopy(self.man)
        m['nos'] = [n for n in m['nos'] if n['id'] != CONTROLE]
        with self.assertRaisesRegex(C.CampaignError, 'coincide'):
            C.derive(m, self.base())

    def test_peso_mantido_que_segue_l1_recusado(self):
        m = copy.deepcopy(self.man)
        e = m['arestas_incidentes_sem_alteracao'].pop()
        m['arestas_incidentes_peso_mantido'].append(e | {'justificativa': 'x'})
        with self.assertRaisesRegex(C.CampaignError, 'segue a regra L1'):
            C.derive(m, self.base())

    def test_peso_depois_errado_recusado(self):
        m = copy.deepcopy(self.man)
        m['arestas'][0]['peso_depois'] = '999'
        with self.assertRaisesRegex(C.CampaignError, 'L1 recalculado'):
            C.derive(m, self.base())

    def test_incidente_esquecido_recusado(self):
        for lista in ('arestas_incidentes_sem_alteracao', 'arestas_incidentes_peso_mantido'):
            m = copy.deepcopy(self.man)
            m[lista].pop()
            with self.subTest(lista=lista), self.assertRaisesRegex(C.CampaignError, 'incidentes recalculadas'):
                C.derive(m, self.base())

    def test_tracado_ausente_gera_diagonal_e_e_recusado(self):
        for eid in TRACADOS:
            m = copy.deepcopy(self.man)
            for e in m['arestas']:
                if e['id'] == eid:
                    e['geometria'] = []
            with self.subTest(eid=eid), self.assertRaisesRegex(C.CampaignError, 'diagonal'):
                C.derive(m, self.base())

    def test_mover_rua5_avenida_f_sem_tracado_e_recusado(self):
        # Mover a fronteira deixaria a Rua 5 F->G (salão principal) diagonal.
        m = copy.deepcopy(self.man)
        row = self.base().nodes['X|Rua 5|Avenida F']
        m['nos'].append({'id': 'X|Rua 5|Avenida F',
                         'identidade': {k: row[k] for k in C.NOS_COLS if k not in ('id', 'y')},
                         'y_antes': row['y'], 'y_depois': '2230', 'justificativa': 'teste'})
        with self.assertRaises(C.CampaignError):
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

    def test_apply_deterministico(self):
        outro = baseline_copy()
        self.addCleanup(shutil.rmtree, outro, True)
        C.commit(C.prepare(self.man, outro, 'apply'))
        self.applied_copy()
        self.assertEqual(hashes(self.root), hashes(outro))

    def test_geometria_gerada_herda_a_m323b(self):
        self.applied_copy()
        self.assertEqual(open(fpath(self.root, C.GEOMETRIA), 'rb').read(), (
            'id_aresta,ordem,x,y\r\n'
            'E0156,1,1030,1869\r\n'
            'E0163,1,2135,1880\r\n'
            'E0163,2,2276,1880\r\n'
            'E0267,1,800,2230\r\n'
            'E0647,1,800,2230\r\n'
            'E0672,1,800,2230\r\n'
            'E0723,1,2135,1880\r\n'
            'E0724,1,2276,1880\r\n'
            'E0811,1,1030,1869\r\n'
            'E0921,1,800,2380\r\n'
            'E1226,1,800,2230\r\n'
            'E1281,1,1030,1869\r\n'
            'E1466,1,800,2230\r\n'
            'E1857,1,2135,1880\r\n'
            'E1858,1,2276,1880\r\n').encode())

    def test_so_campos_autorizados_mudam(self):
        before = self.base()
        self.applied_copy()
        after = self.base()
        nd = {k for k in before.nodes if before.nodes[k] != after.nodes[k]}
        ed = {k for k in before.edges if before.edges[k] != after.edges[k]}
        self.assertEqual(sorted(nd), MOVIDOS)
        self.assertEqual(len(ed), 60)
        for k in nd:
            self.assertEqual({c for c in C.NOS_COLS if before.nodes[k][c] != after.nodes[k][c]}, {'y'})
        for k in ed:
            self.assertEqual({c for c in C.ARESTAS_COLS if before.edges[k][c] != after.edges[k][c]}, {'peso'})
        for eid in PESO_MANTIDO:
            self.assertEqual(before.edges[eid], after.edges[eid])
        for pid in RETIDOS + OUTROS_PROTEGIDOS + FORA_DO_ESCOPO:
            self.assertEqual(before.nodes[pid], after.nodes[pid], pid)
        # Avenidas: nenhum x muda.
        self.assertTrue(all(before.nodes[k]['x'] == after.nodes[k]['x'] for k in before.nodes))

    def test_reaplicacao_recusada(self):
        self.applied_copy()
        with self.assertRaisesRegex(C.CampaignError, 'já aplicada'):
            C.prepare(self.man, self.root, 'apply')

    def test_revert_sem_aplicacao_recusado(self):
        with self.assertRaisesRegex(C.CampaignError, 'não está aplicada'):
            C.prepare(self.man, self.root, 'revert')

    def test_apply_revert_volta_byte_a_byte(self):
        original = {rel: open(fpath(self.root, rel), 'rb').read() for rel in C.FILES}
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual({rel: open(fpath(self.root, rel), 'rb').read() for rel in C.FILES}, original)
        self.assertEqual(C.status(self.man, self.root), C.BASELINE)
        self.assertEqual(C.status(self.m323b, self.root), C.APLICADO)

    def test_encadeamento_m323b_nao_reverte_por_baixo_do_f51a(self):
        self.applied_copy()
        for op in ('apply', 'revert'):
            with self.assertRaises(C.CampaignError):
                C.prepare(self.m323b, self.root, op)

    def test_estado_parcial_recusado(self):
        aplicado = baseline_copy()
        self.addCleanup(shutil.rmtree, aplicado, True)
        C.commit(C.prepare(self.man, aplicado, 'apply'))
        shutil.copyfile(fpath(aplicado, C.NOS), fpath(self.root, C.NOS))
        for op in ('apply', 'revert'):
            with self.assertRaisesRegex(C.CampaignError, 'PARCIAL'):
                C.prepare(self.man, self.root, op)

    def test_campo_fora_do_manifesto_alterado_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0001', 'rotulo', 'ADULTERADO')
        with self.assertRaisesRegex(C.CampaignError, 'hash inesperado'):
            C.prepare(self.man, self.root, 'apply')

    def test_identidade_de_no_alvo_diferente_recusada(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0769', 'lado', 'Sul (voltado para a Rua 5)')
        with self.assertRaisesRegex(C.CampaignError, 'identidade estrutural'):
            C.prepare(self.man, self.root, 'apply')

    def test_protegido_alterado_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0315', 'y', '2381')
        with self.assertRaisesRegex(C.CampaignError, 'protegido'):
            C.prepare(self.man, self.root, 'apply')

    def test_peso_mantido_alterado_recusado(self):
        edit_csv_field(self.root, C.ARESTAS, 'E2117', 'peso', '86')
        with self.assertRaisesRegex(C.CampaignError, 'sem alteração E2117'):
            C.prepare(self.man, self.root, 'apply')

    def test_geometria_herdada_editada_recusada(self):
        with open(fpath(self.root, C.GEOMETRIA), 'ab') as f:
            f.write(b'E0001,1,1,1\r\n')
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'apply')

    def test_xlsx_nunca_e_tocado(self):
        before = sha(fpath(self.root, XLSX))
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, XLSX)), before)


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
        self.assertEqual(self.run_cli('status', MANIFEST)[1].strip(), 'F5.1A: APLICADO')
        self.assertEqual(self.run_cli('apply', MANIFEST, '--write')[0], 3)
        rc, out = self.run_cli('revert', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(hashes(self.root), before)


# ---------------------------------------------------------------------------
class BaseOperacional(Base):
    """A base operacional é pós-M2 + M3.2.3B + F5.1A (+ F5.1B, a campanha
    seguinte, encadeada — ver test_campaign_f51b.py). Só leitura da working
    tree; a reconstrução acontece em cópias."""

    def test_working_tree_e_pos_m2_mais_m323b_mais_f51a(self):
        self.applied_copy()
        op = operacional_ate_f51a()
        self.addCleanup(shutil.rmtree, op, True)
        for rel in C.FILES:
            with self.subTest(rel=rel):
                self.assertEqual(sha(fpath(self.root, rel)), sha(fpath(op, rel)))
        self.assertEqual(C.status(self.man, op), C.APLICADO)

    def test_validate_da_working_tree(self):
        op = operacional_ate_f51a()
        self.addCleanup(shutil.rmtree, op, True)
        r = C.validate(self.man, op)
        self.assertEqual(r['estado'], C.APLICADO)
        self.assertEqual(r['contagens'], self.man['contagens'])

    def test_revert_da_cadeia_e_o_pos_m2(self):
        op = operacional_ate_f51a()
        self.addCleanup(shutil.rmtree, op, True)
        C.commit(C.prepare(self.man, op, 'revert'))
        C.commit(C.prepare(self.m323b, op, 'revert'))
        self.assertEqual(sha(fpath(op, C.NOS)), POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(sha(fpath(op, C.ARESTAS)), POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(open(fpath(op, C.GEOMETRIA), 'rb').read(), HEADER_ONLY)


# ---------------------------------------------------------------------------
@unittest.skipUnless(V.planta_disponivel(), 'planta de referência local ausente (fora do git)')
class ContraAPlanta(Base):
    """Conferência local contra a planta oficial: só onde a PNG existe."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.planta = V.Planta()

    def test_recorte_resolvido_sem_regressao_fora_dele(self):
        antes = V.conferir(self.root, self.planta)
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        self.assertEqual(len(antes['recorte']), 51)
        self.assertEqual(len(antes['sinalizadas_recorte']), 34)
        self.assertEqual(depois['sinalizadas_recorte'], set())
        self.assertEqual(sum(antes['cruzamentos_recorte'].values()), 8)
        self.assertEqual(sum(depois['cruzamentos_recorte'].values()), 0)
        # Fora do recorte: exatamente o mesmo conjunto, com os mesmos trechos.
        self.assertEqual(depois['sinalizadas_fora'], antes['sinalizadas_fora'])
        for eid in antes['sinalizadas_fora']:
            self.assertEqual(depois['trechos'][eid], antes['trechos'][eid], eid)

    def test_nenhuma_aresta_do_lote_toca_estande(self):
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        ids = ([e['id'] for e in self.man['arestas']] +
               [e['id'] for e in self.man['arestas_incidentes_sem_alteracao']] +
               [e['id'] for e in self.man['arestas_incidentes_peso_mantido']])
        self.assertEqual({i: depois['trechos'][i] for i in ids if depois['trechos'][i]}, {})
        self.assertEqual(max(depois['com_tracado'].values()), 0)


if __name__ == '__main__':
    unittest.main()
