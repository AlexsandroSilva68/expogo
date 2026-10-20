"""Testes da ferramenta de campanhas geométricas e do lote M3.2.3B.

Toda escrita acontece em CÓPIAS temporárias. A baseline é a fixture pós-M2
materializada do Git (``tool/approach_audit/pos_m2_fixture.py``) mais o
``arestas_geometria.csv`` só com o cabeçalho (M3.2.3A) — nunca a working tree.
A working tree só é LIDA, nos testes de integridade operacional.

    python -m unittest discover -s tool/geometry_campaign -p "test_*.py" -v
"""
from __future__ import annotations

import copy
import hashlib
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
import pos_m2_fixture as POS  # noqa: E402

MANIFEST = os.path.join(HERE, 'lote_m323b.json')
SCRIPT = os.path.join(HERE, 'campaign.py')
HEADER_ONLY = b'id_aresta,ordem,x,y\r\n'
XLSX = 'docs/base_espacial/ExpoGo_Grafo.xlsx'

CRUZAMENTOS = ['X|Rua 7|Avenida %s' % a for a in 'HIJKLMN']
PA17 = ['P|PA' + p for p in ('0260 0496 0060 0632 0630 0049 0874 0559 0602 0593 0155 0207 0249 '
                             '0263 0542 0433 0628').split()]
PA_NO = ['P|PA0216', 'P|PA0785']
GEOMETRIAS = {
    'E0156': ('X|Rua 7|Avenida G', 'X|Rua 7|Avenida H', [[1030, 1869]], '174', '217'),
    'E0163': ('X|Rua 7|Avenida N', 'X|Rua 7|Avenida O', [[2135, 1880], [2276, 1880]], '141', '206'),
    'E0811': ('P|PA0260', 'X|Rua 7|Avenida G', [[1030, 1869]], '87.0', '130.0'),
    'E1281': ('P|PA0496', 'X|Rua 7|Avenida G', [[1030, 1869]], '87.0', '130.0'),
    'E0723': ('P|PA0216', 'X|Rua 7|Avenida N', [[2135, 1880]], '70.5', '81.5'),
    'E0724': ('P|PA0216', 'X|Rua 7|Avenida O', [[2276, 1880]], '70.5', '124.5'),
    'E1857': ('P|PA0785', 'X|Rua 7|Avenida N', [[2135, 1880]], '70.5', '81.5'),
    'E1858': ('P|PA0785', 'X|Rua 7|Avenida O', [[2276, 1880]], '70.5', '124.5'),
}
RETIDOS = ['P|PA0029', 'P|PA0309', 'P|PA0391', 'P|PA0790']
OUTROS_PROTEGIDOS = ['P|PA0668', 'P|PA0302', 'P|PA0205', 'P|PA0206', 'P|PA0778', 'P|PA0779']


def sha(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def fpath(root, rel):
    return os.path.join(root, *rel.split('/'))


def baseline_copy() -> str:
    """Pós-M2 (do Git) + traçado vazio do M3.2.3A."""
    root = POS.make_copy()
    with open(fpath(root, C.GEOMETRIA), 'wb') as f:
        f.write(HEADER_ONLY)
    return root


def hashes(root):
    return {rel: sha(fpath(root, rel)) for rel in C.FILES}


def working_tree_hashes():
    return {rel: sha(fpath(C.PROJECT_ROOT, rel)) for rel in C.FILES + (XLSX,)}


def edit_csv_field(root, rel, key, col, value):
    """Muda um campo de uma linha, preservando o resto do arquivo."""
    cols = C.NOS_COLS if rel == C.NOS else C.ARESTAS_COLS
    data = open(fpath(root, rel), 'rb').read()
    row = C.parse_csv(data, cols, rel)[key]
    new = C.rewrite_csv(data, cols, {key: {col: (row[col], value)}}, rel)
    with open(fpath(root, rel), 'wb') as f:
        f.write(new)


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.wt = working_tree_hashes()
        cls.man = C.load_manifest(MANIFEST)

    @classmethod
    def tearDownClass(cls):
        assert working_tree_hashes() == cls.wt, 'WORKING TREE ALTERADA POR TESTE'

    def setUp(self):
        self.root = baseline_copy()
        self.addCleanup(shutil.rmtree, self.root, True)

    def applied_copy(self):
        C.commit(C.prepare(self.man, self.root, 'apply'))
        return self.root


# ---------------------------------------------------------------------------
class Manifesto(Base):
    def test_completo_e_coerente(self):
        m = self.man
        self.assertEqual(m['campanha'], 'M3.2.3B')
        self.assertEqual(m['contagens'], {
            'cruzamentos': 7, 'pontos_aproximacao': 19, 'arestas_incidentes': 103, 'pesos_alterados': 65,
            'pesos_corredor': 16, 'pesos_acesso': 49, 'arestas_com_geometria': 8})
        self.assertEqual([n['id'] for n in m['nos']], CRUZAMENTOS + PA17 + PA_NO)
        self.assertEqual(len(m['arestas']), 65)
        self.assertEqual(len(m['arestas_incidentes_sem_alteracao']), 38)
        for n in m['nos']:
            self.assertEqual(n['y_antes'], '1826', n['id'])
            self.assertEqual(n['y_depois'], '1880' if n['id'] in PA_NO else '1869', n['id'])

    def test_baseline_e_a_fixture_pos_m2_com_tracado_vazio(self):
        b = self.man['baseline']['sha256']
        self.assertEqual(b[C.NOS], POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(b[C.ARESTAS], POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(b[C.GEOMETRIA], hashlib.sha256(HEADER_ONLY).hexdigest())
        self.assertEqual(hashes(self.root), b)
        self.assertTrue(POS.POS_M2_COMMIT.startswith(self.man['baseline']['commit_pos_m2']))

    def test_oito_geometrias_com_identidade_estrutural(self):
        com = {e['id']: e for e in self.man['arestas'] if e['geometria']}
        self.assertEqual(set(com), set(GEOMETRIAS))
        for eid, (a, b, g, p0, p1) in GEOMETRIAS.items():
            e = com[eid]
            with self.subTest(eid=eid):
                self.assertEqual((e['identidade']['origem'], e['identidade']['destino']), (a, b))
                self.assertEqual(e['geometria'], g)
                self.assertEqual((e['peso_antes'], e['peso_depois']), (p0, p1))
                self.assertEqual(e['identidade']['sentido'], 'bidirecional')
        self.assertEqual(com['E0156']['identidade']['tipo'], 'CORREDOR')
        self.assertEqual(com['E0163']['identidade']['via'], 'Rua 7')

    def test_protegidos_fora_do_delta(self):
        prot = self.man['protegidos']['nos']
        self.assertEqual(sorted(prot), sorted(RETIDOS + OUTROS_PROTEGIDOS))
        delta = {n['id'] for n in self.man['nos']}
        self.assertFalse(delta & set(prot))
        for e in self.man['arestas'] + self.man['arestas_incidentes_sem_alteracao']:
            self.assertNotIn(e['identidade']['origem'], prot)
            self.assertNotIn(e['identidade']['destino'], prot)

    def test_manifesto_malformado_recusado(self):
        for mut in (
            lambda m: m.pop('saida'),
            lambda m: m['nos'].append(copy.deepcopy(m['nos'][0])),
            lambda m: m['nos'][0].update(y_depois=m['nos'][0]['y_antes']),
            lambda m: m['nos'][0]['identidade'].pop('x'),
            lambda m: m['arestas'][0].update(justificativa=' '),
            lambda m: m['arestas_incidentes_sem_alteracao'].append(copy.deepcopy(m['arestas'][0]) | {'peso': '1'}),
            lambda m: m['protegidos']['nos'].update({m['nos'][0]['id']: {}}),
        ):
            m = copy.deepcopy(self.man)
            mut(m)
            with self.assertRaises((C.CampaignError, KeyError)):
                C.validate_manifest(m)


# ---------------------------------------------------------------------------
class Derivacao(Base):
    def test_derivacao_recalcula_tudo(self):
        s = C.derive(self.man, C.parse(C.read_files(self.root)))
        self.assertEqual(s['contagens'], self.man['contagens'])
        self.assertEqual(len(s['incidentes']), 103)
        self.assertEqual(len(s['alteradas']), 65)

    def test_horizontais_internas_e_acessos_dos_17_preservam_peso(self):
        sem = {e['id']: e for e in self.man['arestas_incidentes_sem_alteracao']}
        internos = [e for e in sem.values() if e['identidade']['tipo'] == 'CORREDOR']
        self.assertEqual(len(internos), 6)            # H-I, I-J, J-K, K-L, L-M, M-N
        self.assertTrue(all(e['identidade']['via'] == 'Rua 7' for e in internos))
        acessos = [e for e in sem.values() if e['identidade']['tipo'] == 'ACESSO']
        self.assertEqual(len(acessos), 32)            # 17 x 2, menos os 2 da CROMUS a G
        alteradas_rua7 = {e['id'] for e in self.man['arestas']
                          if e['identidade']['via'] == 'Rua 7' and e['identidade']['tipo'] == 'ACESSO'}
        self.assertEqual(alteradas_rua7, {'E0811', 'E1281', 'E0723', 'E0724', 'E1857', 'E1858'})

    def test_peso_depois_errado_recusado(self):
        m = copy.deepcopy(self.man)
        m['arestas'][0]['peso_depois'] = '999'
        with self.assertRaisesRegex(C.CampaignError, 'L1 recalculado'):
            C.derive(m, C.parse(C.read_files(self.root)))

    def test_incidente_esquecido_recusado(self):
        m = copy.deepcopy(self.man)
        m['arestas_incidentes_sem_alteracao'].pop()
        with self.assertRaisesRegex(C.CampaignError, 'incidentes recalculadas'):
            C.derive(m, C.parse(C.read_files(self.root)))

    def test_tracado_ausente_gera_diagonal_e_e_recusado(self):
        m = copy.deepcopy(self.man)
        for e in m['arestas']:
            if e['id'] == 'E0811':
                e['geometria'] = []
        with self.assertRaisesRegex(C.CampaignError, 'diagonal'):
            C.derive(m, C.parse(C.read_files(self.root)))

    def test_mover_no_extra_sem_tracado_e_recusado(self):
        # Um PA de avenida que exigisse reposicionamento não pode entrar sozinho.
        m = copy.deepcopy(self.man)
        base = C.parse(C.read_files(self.root))
        row = base.nodes['P|PA0008']
        m['nos'].append({'id': 'P|PA0008', 'identidade': {k: row[k] for k in C.NOS_COLS if k not in ('id', 'y')},
                         'y_antes': row['y'], 'y_depois': '1999', 'justificativa': 'teste'})
        with self.assertRaises(C.CampaignError):
            C.derive(m, base)


# ---------------------------------------------------------------------------
class ApplyRevert(Base):
    def test_baseline_reconhecida(self):
        self.assertEqual(C.status(self.man, self.root), C.BASELINE)

    def test_apply_produz_a_saida_do_manifesto(self):
        self.applied_copy()
        self.assertEqual(hashes(self.root), self.man['saida']['sha256'])
        self.assertEqual(C.status(self.man, self.root), C.APLICADO)
        self.assertEqual(C.residues(self.root), [])

    def test_geometria_gerada(self):
        self.applied_copy()
        self.assertEqual(open(fpath(self.root, C.GEOMETRIA), 'rb').read(), (
            'id_aresta,ordem,x,y\r\n'
            'E0156,1,1030,1869\r\n'
            'E0163,1,2135,1880\r\n'
            'E0163,2,2276,1880\r\n'
            'E0723,1,2135,1880\r\n'
            'E0724,1,2276,1880\r\n'
            'E0811,1,1030,1869\r\n'
            'E1281,1,1030,1869\r\n'
            'E1857,1,2135,1880\r\n'
            'E1858,1,2276,1880\r\n').encode())

    def test_so_campos_autorizados_mudam(self):
        before = C.parse(C.read_files(self.root))
        self.applied_copy()
        after = C.parse(C.read_files(self.root))
        nd = {k for k in before.nodes if before.nodes[k] != after.nodes[k]}
        ed = {k for k in before.edges if before.edges[k] != after.edges[k]}
        self.assertEqual(nd, set(CRUZAMENTOS + PA17 + PA_NO))
        self.assertEqual(len(ed), 65)
        for k in nd:
            self.assertEqual({c for c in C.NOS_COLS if before.nodes[k][c] != after.nodes[k][c]}, {'y'})
        for k in ed:
            self.assertEqual({c for c in C.ARESTAS_COLS if before.edges[k][c] != after.edges[k][c]}, {'peso'})
        for pid in RETIDOS + OUTROS_PROTEGIDOS:
            self.assertEqual(before.nodes[pid], after.nodes[pid], pid)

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
        self.assertEqual(C.residues(self.root), [])

    def test_estado_parcial_recusado(self):
        # Só o nos.csv da saída: nós "depois", arestas e traçado "antes".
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

    def test_campo_nao_autorizado_de_no_alvo_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0207', 'lado', 'Sul (voltado para a Rua 7)')
        with self.assertRaisesRegex(C.CampaignError, 'identidade estrutural'):
            C.prepare(self.man, self.root, 'apply')

    def test_identidade_de_aresta_diferente_recusada(self):
        edit_csv_field(self.root, C.ARESTAS, 'E0156', 'via', 'Avenida G')
        with self.assertRaisesRegex(C.CampaignError, 'identidade estrutural'):
            C.prepare(self.man, self.root, 'apply')

    def test_protegido_alterado_recusado(self):
        edit_csv_field(self.root, C.NOS, 'P|PA0391', 'y', '1934')
        with self.assertRaisesRegex(C.CampaignError, 'protegido'):
            C.prepare(self.man, self.root, 'apply')

    def test_revert_de_estado_adulterado_recusado(self):
        self.applied_copy()
        edit_csv_field(self.root, C.ARESTAS, 'E0156', 'peso', '218')
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'revert')
        self.setUp_applied_then('E0001')

    def setUp_applied_then(self, eid):
        # Adulteração fora do delta num estado aplicado também impede o revert.
        root = baseline_copy()
        self.addCleanup(shutil.rmtree, root, True)
        C.commit(C.prepare(self.man, root, 'apply'))
        edit_csv_field(root, C.ARESTAS, eid, 'peso', '175')
        with self.assertRaisesRegex(C.CampaignError, 'hash inesperado'):
            C.prepare(self.man, root, 'revert')

    def test_geometria_editada_a_mao_recusada(self):
        self.applied_copy()
        with open(fpath(self.root, C.GEOMETRIA), 'ab') as f:
            f.write(b'E0001,1,1,1\r\n')
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'revert')

    def test_xlsx_nunca_e_tocado(self):
        before = sha(fpath(self.root, XLSX))
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, XLSX)), before)


# ---------------------------------------------------------------------------
class Transacao(Base):
    def tearDown(self):
        C.CRASH_AT = None

    def crash(self, point):
        plan = C.prepare(self.man, self.root, 'apply')
        C.CRASH_AT = point
        with self.assertRaises(C.SimulatedCrash):
            C.commit(plan)
        C.CRASH_AT = None
        return plan

    def test_crash_em_cada_ponto_e_recuperavel(self):
        for point, esperado in (('prepared', 'baseline'), ('troca_0', 'baseline'), ('troca_1', 'baseline'),
                                ('troca_2', 'baseline'), ('committed', 'saida')):
            with self.subTest(point=point):
                root = baseline_copy()
                self.addCleanup(shutil.rmtree, root, True)
                self.root = root
                self.crash(point)
                with self.assertRaisesRegex(C.CampaignError, 'recover'):
                    C.prepare(self.man, root, 'apply')
                C.recover(root)
                self.assertEqual(hashes(root), self.man[esperado]['sha256'])
                self.assertEqual(C.residues(root), [])

    def test_excecao_no_meio_faz_rollback(self):
        plan = C.prepare(self.man, self.root, 'apply')
        real = os.replace
        calls = []

        def flaky(a, b):
            # Falha na troca do arestas.csv, depois de o nos.csv já ter sido trocado.
            calls.append(b)
            if b.endswith('arestas.csv'):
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

    def test_base_alterada_depois_da_validacao(self):
        plan = C.prepare(self.man, self.root, 'apply')
        edit_csv_field(self.root, C.ARESTAS, 'E0001', 'peso', '175')
        with self.assertRaisesRegex(C.CampaignError, 'mudou depois da validação'):
            C.commit(plan)
        self.assertEqual(C.residues(self.root), [])

    def test_lock_existente_impede(self):
        open(fpath(self.root, C.LOCK), 'w').close()
        with self.assertRaisesRegex(C.CampaignError, 'resíduo'):
            C.prepare(self.man, self.root, 'apply')

    def test_residuo_do_m2_impede(self):
        open(fpath(self.root, 'assets/base_espacial/nos.csv.m2bak'), 'w').close()
        with self.assertRaisesRegex(C.CampaignError, 'M2'):
            C.prepare(self.man, self.root, 'apply')
        with self.assertRaisesRegex(C.CampaignError, 'apply_m2'):
            C.recover(self.root)

    def test_rollback_recusa_backup_adulterado(self):
        self.crash('troca_1')
        with open(fpath(self.root, C.NOS) + C.BAK_SUFFIX, 'ab') as f:
            f.write(b'x')
        with self.assertRaisesRegex(C.CampaignError, 'adulterado'):
            C.recover(self.root)

    def test_conflito_em_rollback_preserva_journal(self):
        self.crash('troca_1')
        with open(fpath(self.root, C.NOS), 'ab') as f:
            f.write(b'x')
        with self.assertRaisesRegex(C.CampaignError, 'conflito'):
            C.recover(self.root)
        self.assertTrue(os.path.exists(fpath(self.root, C.JOURNAL)))


# ---------------------------------------------------------------------------
class Cli(Base):
    def run_cli(self, *args):
        p = subprocess.run([sys.executable, SCRIPT, *args, '--raiz', self.root], capture_output=True,
                           text=True, encoding='utf-8', errors='replace')
        return p.returncode, p.stdout + p.stderr

    def test_dry_run_nao_escreve(self):
        before = hashes(self.root)
        rc, out = self.run_cli('apply', MANIFEST)
        self.assertEqual(rc, 0, out)
        self.assertIn('dry-run', out)
        self.assertEqual(hashes(self.root), before)

    def test_write_e_status(self):
        rc, out = self.run_cli('apply', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.run_cli('status', MANIFEST)[1].strip(), 'M3.2.3B: APLICADO')
        rc, out = self.run_cli('apply', MANIFEST, '--write')
        self.assertEqual(rc, 3, out)
        rc, out = self.run_cli('revert', MANIFEST, '--write')
        self.assertEqual(rc, 0, out)
        self.assertEqual(hashes(self.root), self.man['baseline']['sha256'])

    def test_argumentos_invalidos(self):
        self.assertEqual(self.run_cli('recover', MANIFEST)[0], 2)
        self.assertEqual(self.run_cli('apply')[0], 2)
        self.assertEqual(self.run_cli('status', MANIFEST, '--write')[0], 2)


# ---------------------------------------------------------------------------
F51A = os.path.join(HERE, 'lote_f51a.json')
F51B = os.path.join(HERE, 'lote_f51b.json')
F51B1 = os.path.join(HERE, 'lote_f51b1.json')
F51C1 = os.path.join(HERE, 'lote_f51c1.json')
F51C2 = os.path.join(HERE, 'lote_f51c2.json')


def operacional_ate_m323b() -> str:
    """Cópia da base operacional (working tree) com as campanhas seguintes
    revertidas, do topo para baixo (F5.1C.2, F5.1C.1, F5.1B.1, F5.1B, F5.1A): é a base operacional
    no fim da M3.2.3B. A working tree só é lida."""
    op = POS.make_copy()
    for rel in C.ALL_FILES:
        shutil.copyfile(fpath(C.PROJECT_ROOT, rel), fpath(op, rel))
    for manifesto in (F51C2, F51C1, F51B1, F51B, F51A):
        C.commit(C.prepare(C.load_manifest(manifesto), op, 'revert'))
    return op


class BaseOperacional(Base):
    """Integridade da base operacional: pós-M2 + M3.2.3B (+ F5.1A + F5.1B +
    F5.1B.1 + F5.1C.1 + F5.1C.2, as campanhas seguintes, encadeadas — ver
    test_campaign_f51a.py, test_campaign_f51b.py, test_campaign_f51b1.py,
    test_campaign_f51c1.py e test_campaign_f51c2.py). Só leitura da working tree; a reconstrução
    acontece em cópias."""

    def test_working_tree_e_pos_m2_mais_m323b(self):
        self.applied_copy()
        op = operacional_ate_m323b()
        self.addCleanup(shutil.rmtree, op, True)
        for rel in C.FILES:
            with self.subTest(rel=rel):
                self.assertEqual(sha(fpath(self.root, rel)), sha(fpath(op, rel)))
        self.assertEqual(C.status(self.man, op), C.APLICADO)

    def test_revert_da_operacional_e_o_pos_m2(self):
        op = operacional_ate_m323b()
        self.addCleanup(shutil.rmtree, op, True)
        C.commit(C.prepare(self.man, op, 'revert'))
        self.assertEqual(sha(fpath(op, C.NOS)), POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(sha(fpath(op, C.ARESTAS)), POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(open(fpath(op, C.GEOMETRIA), 'rb').read(), HEADER_ONLY)

    def test_xlsx_da_working_tree_continua_o_pos_m2(self):
        # ExpoGo_Grafo.xlsx é referência histórica pós-M2; o M3 não o altera.
        self.assertEqual(sha(fpath(C.PROJECT_ROOT, XLSX)), POS.POS_M2_SHA256[XLSX])

    def test_working_tree_sem_residuo(self):
        self.assertEqual(C.residues(C.PROJECT_ROOT), [])

    def test_validate_da_working_tree(self):
        op = operacional_ate_m323b()
        self.addCleanup(shutil.rmtree, op, True)
        r = C.validate(self.man, op)
        self.assertEqual(r['estado'], C.APLICADO)
        self.assertEqual(r['contagens'], self.man['contagens'])


if __name__ == '__main__':
    unittest.main()
