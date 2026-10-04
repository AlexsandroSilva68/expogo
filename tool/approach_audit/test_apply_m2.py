"""Testes do aplicador dos M2 (apply_m2.py).

Toda escrita acontece em CÓPIAS temporárias fora do projeto. A base oficial é
conferida por hash no início e no fim: nenhum teste pode alterá-la.

Dois estados, nunca confundidos:
- transformação (aplicar L0, rollback, recovery, conflito, precondições...): parte
  SEMPRE da fixture PRE-L0 materializada do commit auditado (pre_l0_fixture.py),
  independente do estado da working tree;
- estado oficial vigente (classe EstadoOficialVigente): lê a base do projeto, que
  muda a cada lote aplicado.

    python -m unittest discover -s tool/approach_audit -p "test_*.py" -v
"""
from __future__ import annotations

import copy
import csv
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import apply_m2 as A  # noqa: E402
import audit  # noqa: E402
import pos_m2_fixture as POS  # noqa: E402
import pre_l0_fixture as PRE  # noqa: E402
import sources  # noqa: E402

OFFICIAL = A.Paths(sources.PROJECT_ROOT)
SCRIPT = os.path.join(HERE, 'apply_m2.py')
GS = 'P|PA0302'
T_REAIS = ['P|PA0725', 'P|PA0726', 'P|PA0244', 'P|PA0381', 'P|PA0538', 'P|PA0206', 'P|PA0779']
L0 = sorted(A.GABARITOS_L0)


def sha(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def official_hashes():
    return {p: sha(p) for p in OFFICIAL.official()}


def content_hashes(paths) -> dict:
    """SHA-256 dos três oficiais com chave LÓGICA (nome do arquivo), para comparar
    conteúdo entre raízes diferentes sem que o caminho absoluto pese na comparação."""
    return {os.path.basename(p): sha(p) for p in paths.official()}


# Metadados ZIP que fazem parte do contrato do XLSX: o aplicador copia o ZipInfo
# original (nome, data, atributos, método) e o conteúdo; CRC e tamanho
# descompactado decorrem do conteúdo. NÃO entram: tamanho comprimido e bytes do
# stream comprimido (dependem da versão do zlib/runtime — divergência observada
# entre Python 3.14 local e 3.12/zlib 1.3.2 na revisão), offsets e cabeçalhos.
ZIP_META = ('filename', 'date_time', 'compress_type', 'external_attr', 'CRC', 'file_size')


def xlsx_differences(a: bytes, b: bytes) -> list:
    """Contrato estrutural de dois XLSX (pacotes ZIP): mesmas entradas, na mesma
    ordem, com conteúdo DESCOMPACTADO byte a byte igual e metadados de ZIP_META
    iguais. Devolve a lista de diferenças (vazia = equivalentes)."""
    za, zb = zipfile.ZipFile(io.BytesIO(a)), zipfile.ZipFile(io.BytesIO(b))
    na, nb = [i.filename for i in za.infolist()], [i.filename for i in zb.infolist()]
    out = []
    if set(na) - set(nb):
        out.append('membro ausente: %s' % sorted(set(na) - set(nb)))
    if set(nb) - set(na):
        out.append('membro extra: %s' % sorted(set(nb) - set(na)))
    if not out and na != nb:
        out.append('ordem das entradas difere')
    for name in [n for n in na if n in nb]:
        ia, ib = za.getinfo(name), zb.getinfo(name)
        if za.read(name) != zb.read(name):
            out.append('conteúdo descompactado difere: %s' % name)
        for m in ZIP_META:
            if getattr(ia, m) != getattr(ib, m):
                out.append('metadado %s difere em %s' % (m, name))
    return out


def make_copy() -> str:
    """Cópia PRE-L0 (fixture central materializada do commit auditado, hashes conferidos)."""
    return PRE.make_copy()


def write(path, data):
    with open(path, 'wb') as f:
        f.write(data)


def clone_src(src, nodes=None, edges=None):
    return sources.Sources(src.expositores, src.pontos, src.ordem, src.barreiras,
                           nodes if nodes is not None else copy.deepcopy(src.nodes),
                           edges if edges is not None else copy.deepcopy(src.edges))


def run_cli(*args):
    p = subprocess.run([sys.executable, SCRIPT, *args], capture_output=True, text=True,
                       encoding='utf-8', errors='replace')
    return p.returncode, p.stdout + p.stderr


class Base(unittest.TestCase):
    """Testes do aplicador sobre a fixture PRE-L0 (todos os lotes pendentes)."""

    @classmethod
    def setUpClass(cls):
        cls.hashes = official_hashes()
        cls.pre_root = make_copy()
        cls.ld = A.load(cls.pre_root)
        cls.man = A.load_manifest()
        cls.src = cls.ld.src

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.pre_root, ignore_errors=True)
        assert official_hashes() == cls.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def row(self, pid):
        return self.ld.rows[pid]


# ---------------------------------------------------------------------------
class ManifestoELotes(Base):
    def test_04_l0_contem_exatamente_os_11(self):
        self.assertEqual(sorted(self.man['lotes']['L0_CANARIO']['ids']), L0)
        self.assertEqual(len(L0), 11)
        for pid in L0:
            self.assertEqual(self.row(pid)['classificacao'], 'M2_ALTA_CONFIANCA')
            self.assertEqual(self.row(pid)['acao'], audit.ACTION_MOVE_SEGMENT)

    def test_05_retidos_nunca_em_lote_aplicavel(self):
        self.assertEqual(set(self.man['retidos']), set(A.RETIDOS))
        for name in A.LOT_ORDER:
            self.assertFalse(set(self.man['lotes'][name]['ids']) & set(A.RETIDOS), name)
        self.assertFalse(set(self.man['pontos']) & set(A.RETIDOS))

    def test_06_particao_exata_dos_244(self):
        cands = {p for p, r in self.ld.rows.items() if r['acao'] == audit.ACTION_MOVE_SEGMENT}
        groups = [p for n in A.LOT_ORDER for p in self.man['lotes'][n]['ids']] + list(self.man['retidos'])
        self.assertEqual(len(cands), 244)
        self.assertEqual(len(groups), len(set(groups)))
        self.assertEqual(set(groups), cands)
        counts = {n: len(self.man['lotes'][n]['ids']) for n in A.LOT_ORDER}
        self.assertEqual(counts, {'L0_CANARIO': 11, 'L1_RUAS': 98, 'L2_AVENIDAS_C_M': 85, 'L3_AVENIDAS_N_R': 46})
        for n in A.LOT_ORDER:
            self.assertEqual(self.man['lotes'][n]['quantidade'], counts[n])

    def test_particao_segue_o_criterio(self):
        for n in A.LOT_ORDER:
            for pid in self.man['lotes'][n]['ids']:
                self.assertEqual(A.lot_of(pid, self.row(pid)['via']), n)
        for pid in self.man['retidos']:
            self.assertEqual(A.lot_of(pid, self.row(pid)['via']), A.RETIDOS_KEY)

    def test_manifesto_nao_foi_editado_a_mao(self):
        # O manifesto é recalculável a partir do estado PRE-L0 (fixture), onde todos os
        # lotes estão pendentes — não depende mais do estado da base oficial.
        states = A.lot_states(self.src, self.man)
        self.assertEqual(set(states.values()), {'PENDENTE'})
        self.assertEqual(A.build_manifest(self.ld), self.man)

    def test_pa0208_e_pa0006_estao_no_l2(self):
        self.assertIn('P|PA0208', self.man['lotes']['L2_AVENIDAS_C_M']['ids'])
        self.assertIn('P|PA0006', self.man['lotes']['L2_AVENIDAS_C_M']['ids'])

    def _tampered(self, fn):
        man = copy.deepcopy(self.man)
        fn(man)
        with self.assertRaises(A.AbortLote):
            A.validate_manifest(man)

    def test_manifesto_com_retido_em_lote_aborta(self):
        def f(m):
            m['lotes']['L1_RUAS']['ids'].append('P|PA0029')
            del m['retidos']['P|PA0029']
        self._tampered(f)

    def test_manifesto_com_id_repetido_aborta(self):
        self._tampered(lambda m: m['lotes']['L1_RUAS']['ids'].append(m['lotes']['L3_AVENIDAS_N_R']['ids'][0]))

    def test_manifesto_com_candidato_faltando_aborta(self):
        self._tampered(lambda m: m['lotes']['L3_AVENIDAS_N_R']['ids'].pop())

    def test_manifesto_com_l0_alterado_aborta(self):
        def f(m):
            m['lotes']['L0_CANARIO']['ids'].remove('P|PA0001')
            m['lotes']['L1_RUAS']['ids'].append('P|PA0001')
        self._tampered(f)

    def test_manifesto_com_lote_extra_aborta(self):
        self._tampered(lambda m: m['lotes'].update(TODOS={'ids': []}))


# ---------------------------------------------------------------------------
class Precondicoes(Base):
    def plan(self, pid, src=None, row=None):
        return A.plan_pa(src or self.src, row or self.row(pid))

    def test_07_somente_m2_alta_confianca(self):
        coerente = next(p for p, r in self.ld.rows.items() if r['classificacao'] == 'COERENTE')
        for pid in (coerente, next(p for p, r in self.ld.rows.items() if r['classificacao'] == 'M2_VALIDAR')):
            with self.assertRaisesRegex(A.AbortLote, 'classe'):
                self.plan(pid)
        with self.assertRaisesRegex(A.AbortLote, 'classe'):
            self.plan('P|PA0001', row=dict(self.row('P|PA0001'), classificacao='AMBIGUO'))

    def test_08_somente_move_segment_candidate(self):
        with self.assertRaisesRegex(A.AbortLote, 'ação'):
            self.plan('P|PA0001', row=dict(self.row('P|PA0001'), acao=audit.ACTION_REVIEW))

    def test_retido_pedido_diretamente_aborta(self):
        for pid in A.RETIDOS:
            with self.assertRaisesRegex(A.AbortLote, 'RETIDO'):
                self.plan(pid)
        for lote in ('RETIDOS', 'PA0029', 'P|PA0790'):
            with self.assertRaises(A.AbortLote):
                A.prepare(self.ld, lote, self.man)

    def test_09_uma_aresta_rejeitada(self):
        edges = [e for e in copy.deepcopy(self.src.edges) if e['id'] != 'E0294']
        with self.assertRaisesRegex(A.AbortLote, '1 arestas'):
            self.plan('P|PA0001', src=clone_src(self.src, edges=edges))

    def test_10_tres_arestas_rejeitada(self):
        edges = copy.deepcopy(self.src.edges)
        edges.append(dict(id='E9999', origem='P|PA0001', destino='X|Rua 11|Avenida Q', peso='10.0',
                          tipo='ACESSO', via='Rua 11', sentido='bidirecional'))
        with self.assertRaisesRegex(A.AbortLote, '3 arestas'):
            self.plan('P|PA0001', src=clone_src(self.src, edges=edges))

    def _edit_edge(self, eid, **kw):
        edges = copy.deepcopy(self.src.edges)
        next(e for e in edges if e['id'] == eid).update(kw)
        return clone_src(self.src, edges=edges)

    def test_11_trecho_nao_adjacente_rejeitado(self):
        order = [cid for _c, _n, cid in self.src.crossings_on('Rua 11')]
        # trecho atual deslocado para longe do proposto (P–Q): nenhum cruzamento em comum
        src = clone_src(self.src)
        for e in src.edges:
            if e['id'] == 'E0294':
                e['destino'] = order[0]
            if e['id'] == 'E0295':
                e['destino'] = order[1]
        src = clone_src(src, nodes=src.nodes, edges=src.edges)
        with self.assertRaisesRegex(A.AbortLote, 'não é adjacente'):
            self.plan('P|PA0001', src=src)
        # trecho atual que não é trecho (cruzamentos não consecutivos)
        with self.assertRaisesRegex(A.AbortLote, 'trecho atual não é um trecho'):
            self.plan('P|PA0001', src=self._edit_edge('E0294', destino='X|Rua 11|Avenida R'))

    def test_12_soma_diferente_do_corredor_rejeitada(self):
        with self.assertRaisesRegex(A.AbortLote, 'soma das ACESSO'):
            self.plan('P|PA0001', src=self._edit_edge('E0295', peso='78.9'))

    def test_13_endpoint_inexistente_rejeitado(self):
        with self.assertRaisesRegex(A.AbortLote, 'endpoint inexistente'):
            self.plan('P|PA0001', src=self._edit_edge('E0294', destino='X|Rua 99|Avenida Z'))
        nodes = copy.deepcopy(self.src.nodes)
        edges = copy.deepcopy(self.src.edges)
        edges[0]['destino'] = 'X|inexistente'
        with self.assertRaisesRegex(A.AbortLote, 'endpoint inexistente'):
            A.check_global(self.src.nodes, self.src.edges, nodes, edges)

    def test_14_peso_nao_positivo_rejeitado(self):
        edges = copy.deepcopy(self.src.edges)
        next(e for e in edges if e['id'] == 'E0294')['peso'] = '0.0'
        with self.assertRaisesRegex(A.AbortLote, 'peso <= 0'):
            A.check_global(self.src.nodes, self.src.edges, self.src.nodes, edges)

    def test_15_self_loop_rejeitado(self):
        edges = copy.deepcopy(self.src.edges)
        next(e for e in edges if e['id'] == 'E0294')['destino'] = 'P|PA0001'
        with self.assertRaisesRegex(A.AbortLote, 'self-loop'):
            A.check_global(self.src.nodes, self.src.edges, self.src.nodes, edges)
        with self.assertRaisesRegex(A.AbortLote, 'não termina em cruzamento'):
            self.plan('P|PA0001', src=self._edit_edge('E0294', destino='P|PA0002'))

    def test_16_duplicata_exata_rejeitada(self):
        edges = copy.deepcopy(self.src.edges)
        dup = dict(next(e for e in edges if e['id'] == 'E0294'), id='E9999')
        edges.append(dup)
        with self.assertRaisesRegex(A.AbortLote, 'duplicata exata'):
            A.check_global(self.src.nodes, self.src.edges, self.src.nodes, edges)

    def test_17_pa_coincidente_com_cruzamento_rejeitado(self):
        nodes = copy.deepcopy(self.src.nodes)
        c = self.src.nodes['X|Rua 11|Avenida P']
        nodes['P|PA0001'].update(x=c['x'], y=c['y'])
        with self.assertRaisesRegex(A.AbortLote, 'estrutura global'):
            A.check_global(self.src.nodes, self.src.edges, nodes, self.src.edges)

    def test_contagem_alterada_rejeitada(self):
        edges = copy.deepcopy(self.src.edges)
        edges.append(dict(id='E9999', origem='P|PA0001', destino='X|Rua 11|Avenida Q', peso='10.0',
                          tipo='ACESSO', via='Rua 11', sentido='bidirecional'))
        with self.assertRaises(A.AbortLote):
            A.check_global(self.src.nodes, self.src.edges, self.src.nodes, edges)

    def test_18_campos_nao_autorizados(self):
        allowed_n, allowed_e = {('P|PA0001', 'x')}, {('E0294', 'destino'), ('E0294', 'peso'), ('E0295', 'peso')}
        for campo in ('rua', 'avenida', 'rotulo', 'tipo', 'id_expositor', 'y', 'lado'):
            nodes = copy.deepcopy(self.src.nodes)
            nodes['P|PA0001'][campo] = 'LIXO'
            with self.assertRaisesRegex(A.AbortLote, 'não autorizado'):
                A.check_authorized(self.src.nodes, self.src.edges, nodes, self.src.edges, allowed_n, allowed_e)
        for eid, campo in (('E0294', 'via'), ('E0294', 'origem'), ('E0294', 'sentido'), ('E0294', 'tipo'),
                           ('E0295', 'destino'), ('E0001', 'peso')):
            edges = copy.deepcopy(self.src.edges)
            next(e for e in edges if e['id'] == eid)[campo] = 'LIXO'
            with self.assertRaisesRegex(A.AbortLote, 'não autorizado'):
                A.check_authorized(self.src.nodes, self.src.edges, self.src.nodes, edges, allowed_n, allowed_e)
        nodes = copy.deepcopy(self.src.nodes)
        nodes['X|Rua 11|Avenida P']['x'] = '0'
        with self.assertRaisesRegex(A.AbortLote, 'não autorizado'):
            A.check_authorized(self.src.nodes, self.src.edges, nodes, self.src.edges, allowed_n, allowed_e)

    def test_ponto_fora_do_eixo_ou_do_trecho_rejeitado(self):
        nodes = copy.deepcopy(self.src.nodes)
        nodes['P|PA0001']['y'] = '931'
        with self.assertRaisesRegex(A.AbortLote, 'fora do eixo'):
            self.plan('P|PA0001', src=clone_src(self.src, nodes=nodes))
        nodes = copy.deepcopy(self.src.nodes)
        nodes['P|PA0001']['x'] = '2500.0'
        with self.assertRaisesRegex(A.AbortLote, 'fora do trecho atual'):
            self.plan('P|PA0001', src=clone_src(self.src, nodes=nodes))

    def test_posicao_que_nao_reproduz_a_fracao_rejeitada(self):
        nodes = copy.deepcopy(self.src.nodes)
        nodes['P|PA0001']['x'] = '2302.3'
        edges = copy.deepcopy(self.src.edges)
        next(e for e in edges if e['id'] == 'E0294')['peso'] = '26.3'
        next(e for e in edges if e['id'] == 'E0295')['peso'] = '78.7'
        with self.assertRaisesRegex(A.AbortLote, 'fração histórica'):
            self.plan('P|PA0001', src=clone_src(self.src, nodes=nodes, edges=edges))

    def test_todos_os_240_passam_nas_precondicoes(self):
        for pid in self.man['pontos']:
            t = self.plan(pid)
            self.assertEqual(t.as_manifest()['depois'], self.man['pontos'][pid]['depois'])

    def test_retidos_falhariam_tambem_pela_estrutura(self):
        for pid in ('P|PA0029', 'P|PA0790'):
            with mock.patch.dict(A.RETIDOS, {}, clear=True):
                with self.assertRaisesRegex(A.AbortLote, '1 arestas'):
                    self.plan(pid)


# ---------------------------------------------------------------------------
class Calculo(Base):
    def test_21_arredondamento_historico(self):
        self.assertEqual(A.hround(2276 + (2381 - 2276) * 0.25), 2302.2)     # falso alarme da C.0
        self.assertEqual(A.hround(2302.25), 2302.2)
        self.assertEqual(A.hround(2381 + (2594 - 2381) * 0.25), 2434.2)     # 2434.25
        self.assertEqual(A.hround(1063.5), 1063.5)
        self.assertEqual(A.hround(0.25), 0.2)
        self.assertEqual(A.hround(0.35), 0.3)                                  # binário 0.34999...
        self.assertEqual(A.csv_num(2434.2), '2434.2')
        self.assertEqual(A.csv_num(369), '369.0')
        self.assertEqual(A.xlsx_num('369.0'), '369')
        self.assertEqual(A.xlsx_num('159.8'), '159.8')

    def test_arredondamento_reproduz_todas_as_posicoes_atuais_dos_alvos(self):
        # A política é a do gerador: a posição ATUAL de cada alvo sai dela.
        for pid, rec in self.man['pontos'].items():
            k = 0 if rec['eixo'] == 'x' else 1
            ends = [self.src.nodes[d] for d, _w in rec['antes']['arestas'].values()]
            lo, hi = sorted(float(n['xy'[k]]) for n in ends)
            self.assertEqual(A.csv_num(A.hround(lo + (hi - lo) * rec['fracao'])), rec['antes']['coord'], pid)

    def test_20_fracao_preservada(self):
        for pid, rec in self.man['pontos'].items():
            f = audit.historical_fraction(self.src, self.src.pontos[pid], rec['via'])
            self.assertEqual(f, rec['fracao'])
            k = 'xy'.index(rec['eixo'])
            ends = [self.src.nodes[d] for d, _w in rec['depois']['arestas'].values()]
            lo, hi = sorted(float(n['xy'[k]]) for n in ends)
            self.assertEqual(A.csv_num(A.hround(lo + (hi - lo) * f)), rec['depois']['coord'], pid)

    def test_22_pa0001_transformacao_exata(self):
        t = A.plan_pa(self.src, self.row('P|PA0001'))
        self.assertEqual((t.eixo, t.coord_antes, t.coord_depois), ('x', '2302.2', '2434.2'))
        self.assertEqual(t.trecho_atual, ('Avenida O', 'Avenida P'))
        self.assertEqual(t.trecho_proposto, ('Avenida P', 'Avenida Q'))
        self.assertEqual(t.compartilhada, dict(id='E0295', destino='X|Rua 11|Avenida P', peso_antes='78.8', peso_depois='53.2'))
        self.assertEqual(t.movida, dict(id='E0294', destino_antes='X|Rua 11|Avenida O', destino_depois='X|Rua 11|Avenida Q',
                                        peso_antes='26.2', peso_depois='159.8'))
        self.assertEqual(t.fracao, 0.25)

    def test_23_pa0501_transformacao_exata(self):
        t = A.plan_pa(self.src, self.row('P|PA0501'))
        self.assertEqual((t.eixo, t.coord_antes, t.coord_depois), ('y', '863.5', '1063.5'))
        self.assertEqual(t.xy_depois, (1514.0, 1063.5))
        self.assertEqual(t.compartilhada, dict(id='E1292', destino='X|Rua 11|Avenida J', peso_antes='66.5', peso_depois='133.5'))
        self.assertEqual(t.movida, dict(id='E1291', destino_antes='X|Rua 12|Avenida J', destino_depois='X|Rua 10|Avenida J',
                                        peso_antes='66.5', peso_depois='133.5'))
        self.assertEqual(t.fracao, 0.5)

    def test_l0_segue_os_gabaritos(self):
        for pid, conf in A.GABARITOS_L0.items():
            t = A.plan_pa(self.src, self.row(pid))
            self.assertEqual(set(t.trecho_proposto), set(conf), pid)

    def test_19_pos_fileira_nao_e_escrito(self):
        # O aplicador não tem caminho de escrita para as planilhas-fonte.
        plan = A.prepare(self.ld, 'L0_CANARIO', self.man)
        self.assertEqual(set(plan.new_bytes), set(self.ld.paths.official()))
        self.assertNotIn('VALIDADA', ' '.join(plan.new_bytes))


# ---------------------------------------------------------------------------
class PreviewECli(Base):
    def test_01_dry_run_nao_escreve(self):
        before, fixture = official_hashes(), {p: sha(p) for p in self.ld.paths.official()}
        rc, out = run_cli('--raiz', self.pre_root, '--lote', 'L0_CANARIO')
        self.assertEqual(rc, 0, out)
        self.assertIn('DRY-RUN', out)
        self.assertEqual({p: sha(p) for p in self.ld.paths.official()}, fixture)
        self.assertEqual(official_hashes(), before)
        self.assertEqual(self.ld.paths.residues(), [])
        self.assertEqual(OFFICIAL.residues(), [])

    def test_02_apply_sem_lote_falha(self):
        rc, out = run_cli('--apply')
        self.assertEqual(rc, 2)
        self.assertIn('exige --lote', out)

    def test_03_lote_desconhecido_falha(self):
        for lote in ('XYZ', 'TODOS', 'all', 'L4'):
            rc, out = run_cli('--lote', lote)
            self.assertEqual(rc, 3, lote)
            self.assertIn('lote desconhecido', out)

    def test_sem_opcao_all(self):
        rc, out = run_cli('--all')
        self.assertEqual(rc, 2)

    def test_retidos_pela_cli_falham(self):
        rc, out = run_cli('--lote', 'RETIDOS')
        self.assertEqual(rc, 3)
        self.assertIn('RETIDOS', out)

    def test_lote_fora_de_ordem_recusado(self):
        rc, out = run_cli('--raiz', self.pre_root, '--lote', 'L1_RUAS')
        self.assertEqual(rc, 3)
        self.assertIn('L0_CANARIO ainda pendente', out)

    def test_25_preview_corresponde_a_transformacao(self):
        plan = A.prepare(self.ld, 'L0_CANARIO', self.man)
        text = A.render_preview(plan, apply=False)
        for t in plan.transforms:
            c, m = t.compartilhada, t.movida
            self.assertIn('compartilhada %s -> %s: peso %s -> %s' % (c['id'], c['destino'], c['peso_antes'], c['peso_depois']), text)
            self.assertIn('movida        %s: %s -> %s, peso %s -> %s' % (
                m['id'], m['destino_antes'], m['destino_depois'], m['peso_antes'], m['peso_depois']), text)
            self.assertIn('atual %s–%s | proposto %s–%s' % (*t.trecho_atual, *t.trecho_proposto), text)
        self.assertIn('Pontos: 11 (Ruas 7, Avenidas 4)', text)
        self.assertIn('M2_ALTA_CONFIANCA restantes depois do lote: 233', text)


# ---------------------------------------------------------------------------
class AplicacaoEmCopia(unittest.TestCase):
    """Aplica o L0 numa cópia e confere o resultado. A base oficial nunca é tocada."""

    @classmethod
    def setUpClass(cls):
        cls.hashes = official_hashes()
        cls.root = make_copy()
        cls.paths = A.Paths(cls.root)
        cls.before = {p: A._read(p) for p in cls.paths.official()}
        cls.ld0 = A.load(cls.root)
        cls.man = A.load_manifest()
        rc, cls.out = run_cli('--raiz', cls.root, '--lote', 'L0_CANARIO', '--apply')
        assert rc == 0, cls.out
        cls.after = {p: A._read(p) for p in cls.paths.official()}
        cls.ld1 = A.load(cls.root)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.root, ignore_errors=True)
        assert official_hashes() == cls.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def test_l0_aplicado_e_233_restantes(self):
        self.assertIn('GRAVADO', self.out)
        states = A.lot_states(self.ld1.src, self.man)
        self.assertEqual(states['L0_CANARIO'], 'APLICADO')
        rows = self.ld1.rows
        self.assertEqual(sum(r['classificacao'] == 'M2_ALTA_CONFIANCA' for r in rows.values()), 233)
        for pid in L0:
            self.assertEqual(rows[pid]['classificacao'], 'COERENTE', pid)
            self.assertEqual(set(rows[pid]['trecho_atual'].split(' -> ')), set(A.GABARITOS_L0[pid]))

    def test_outras_classes_inalteradas(self):
        for pid, r in self.ld0.rows.items():
            if pid not in A.GABARITOS_L0:
                self.assertEqual(self.ld1.rows[pid]['classificacao'], r['classificacao'], pid)

    def test_contagens(self):
        a, b = self.ld0.src, self.ld1.src
        self.assertEqual(A._counts(a.nodes, a.edges), A._counts(b.nodes, b.edges))
        self.assertEqual(len(b.nodes), 1099)
        self.assertEqual(len(b.edges), 2127)

    def test_31_32_gs_e_t_reais_intactos(self):
        a, b = self.ld0.src, self.ld1.src
        for pid in [GS] + T_REAIS:
            self.assertEqual(a.nodes[pid], b.nodes[pid], pid)
            ea = sorted(tuple(e.items()) for e in a.edges if pid in (e['origem'], e['destino']))
            eb = sorted(tuple(e.items()) for e in b.edges if pid in (e['origem'], e['destino']))
            self.assertEqual(ea, eb, pid)
            self.assertEqual(self.ld1.rows[pid]['classificacao'], 'COERENTE_CRUZAMENTO')

    def test_sem_atalho(self):
        # Cada ponto do L0: 2 ACESSO na própria via, pontas do CORREDOR do trecho, soma == corredor.
        src = self.ld1.src
        for pid in L0:
            es = [e for e in src.edges if pid in (e['origem'], e['destino'])]
            self.assertEqual(len(es), 2)
            a, b = (e['destino'] for e in es)
            via = es[0]['via']
            cw = A._corridor(src, a, b, via)
            self.assertEqual(len(cw), 1)
            self.assertEqual(sum(float(e['peso']) for e in es), float(cw[0]['peso']))
            self.assertTrue(all(e['via'] == via for e in es))

    def test_27_csv_sem_diff_fora_das_linhas_alvo(self):
        target_nodes = set(L0)
        target_edges = {eid for pid in L0 for eid in self.man['pontos'][pid]['antes']['arestas']}
        for path, targets in ((self.paths.nos, target_nodes), (self.paths.arestas, target_edges)):
            a, b = self.before[path].split(b'\r\n'), self.after[path].split(b'\r\n')
            self.assertEqual(len(a), len(b))
            changed = {b[i].split(b',', 1)[0].decode() for i in range(len(a)) if a[i] != b[i]}
            self.assertEqual(changed, targets)

    def test_24_pa0468_preserva_aspas(self):
        lines = self.after[self.paths.nos].split(b'\r\n')
        line = next(l for l in lines if l.startswith(b'P|PA0468,'))
        self.assertEqual(line.decode('utf-8'),
                         'P|PA0468,APROXIMACAO,"B-MAX, B-TOP",686.8,2160,Rua 5,,EXP199,Norte (voltado para a Rua 5),,FEIRA')

    def test_28_xlsx_so_celulas_alvo(self):
        za = zipfile.ZipFile(io.BytesIO(self.before[self.paths.xlsx]))
        zb = zipfile.ZipFile(io.BytesIO(self.after[self.paths.xlsx]))
        self.assertEqual([i.filename for i in za.infolist()], [i.filename for i in zb.infolist()])
        sheets = A._sheet_paths(za)
        changed = [i.filename for i in za.infolist() if za.read(i.filename) != zb.read(i.filename)]
        self.assertEqual(sorted(changed), sorted([sheets['NOS'], sheets['ARESTAS']]))
        xa, xb = A.xlsx_tables(self.before[self.paths.xlsx]), A.xlsx_tables(self.after[self.paths.xlsx])
        cells = set()
        cols = {'NOS': A.NOS_COLS, 'ARESTAS': A.ARESTAS_COLS}
        for sheet in ('NOS', 'ARESTAS'):
            for key, (_r, vals) in xa[sheet].items():
                for i, c in enumerate(cols[sheet]):
                    if vals[i] != xb[sheet][key][1][i]:
                        cells.add((sheet, key, c))
        expected = {('NOS', pid, self.man['pontos'][pid]['eixo']) for pid in L0}
        for pid in L0:
            rec = self.man['pontos'][pid]
            for eid, (dest, w) in rec['antes']['arestas'].items():
                expected.add(('ARESTAS', eid, 'peso'))
                if rec['depois']['arestas'][eid][0] != dest:
                    expected.add(('ARESTAS', eid, 'destino'))
        self.assertEqual(cells, expected)
        self.assertEqual(len(expected), 11 + 22 + 11)

    def test_csv_e_xlsx_sincronizados_nos_campos_alvo(self):
        xb = A.xlsx_tables(self.after[self.paths.xlsx])
        src = self.ld1.src
        for pid in L0:
            eixo = self.man['pontos'][pid]['eixo']
            self.assertEqual(float(xb['NOS'][pid][1]['xy'.index(eixo) + 3]), float(src.nodes[pid][eixo]))
            for eid in self.man['pontos'][pid]['antes']['arestas']:
                e = next(x for x in src.edges if x['id'] == eid)
                vals = xb['ARESTAS'][eid][1]
                self.assertEqual((vals[2], float(vals[3])), (e['destino'], float(e['peso'])))

    def test_29_divergencias_preexistentes_preservadas(self):
        def div(raw):
            return A.divergences(A._parse_csv_bytes(raw[self.paths.nos]), A._parse_csv_bytes(raw[self.paths.arestas]),
                                 A.xlsx_tables(raw[self.paths.xlsx]))
        before, after = div(self.before), div(self.after)
        self.assertEqual(before, after)
        self.assertEqual(A.divergence_digest(after), self.man['divergencias_csv_xlsx']['sha256'])
        self.assertEqual(len(after), self.man['divergencias_csv_xlsx']['quantidade'])

    def test_campos_imutaveis_inalterados(self):
        self.assertEqual(A.immutable_fingerprint(self.ld1.src, self.man), self.man['fingerprint_campos_imutaveis'])

    def test_nenhuma_transacao_pendente(self):
        self.assertEqual(self.paths.residues(), [])
        self.assertEqual(A.recover(self.root), 'nada a recuperar')

    def test_30_segunda_aplicacao_recusada(self):
        rc, out = run_cli('--raiz', self.root, '--lote', 'L0_CANARIO', '--apply')
        self.assertEqual(rc, 3)
        self.assertIn('já aplicado', out)
        self.assertEqual({p: A._read(p) for p in self.paths.official()}, self.after)

    def test_proximo_lote_passa_a_ser_l1(self):
        plan = A.prepare(self.ld1, 'L1_RUAS', self.man)
        self.assertEqual(len(plan.transforms), 98)
        self.assertEqual(plan.m2_restantes, 233 - 98)
        with self.assertRaises(A.AbortLote):
            A.prepare(self.ld1, 'L2_AVENIDAS_C_M', self.man)


# ---------------------------------------------------------------------------
# Utilitários de adulteração em CÓPIA (CSV e XLSX consistentes)
# ---------------------------------------------------------------------------
COLS = {'NOS': A.NOS_COLS, 'ARESTAS': A.ARESTAS_COLS}
FILES = {'NOS': 'nos', 'ARESTAS': 'arestas'}


def csv_set(path, key, field, value, cols):
    lines = A._read(path).split(b'\r\n')
    hit = 0
    for i, l in enumerate(lines):
        if l.startswith(key.encode('utf-8') + b','):
            fields = next(csv.reader([l.decode('utf-8')]))
            fields[cols.index(field)] = value
            lines[i] = A._ser(fields).encode('utf-8')
            hit += 1
    assert hit == 1, (key, hit)
    write(path, b'\r\n'.join(lines))


def xlsx_set(path, sheet, key, field, value):
    import re
    data = A._read(path)
    row = A.xlsx_tables(data)[sheet][key][0]
    ref = 'ABCDEFGHIJK'[COLS[sheet].index(field)] + str(row)
    zin = zipfile.ZipFile(io.BytesIO(data))
    target = A._sheet_paths(zin)[sheet]
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w') as z:
        for info in zin.infolist():
            payload = zin.read(info.filename)
            if info.filename == target:
                xml = payload.decode('utf-8')
                pat = re.compile(r'<c r="%s" s="(\d+)" t="\w+">.*?</c>' % ref)
                assert len(pat.findall(xml)) == 1, ref
                if isinstance(value, (int, float)):
                    new = lambda m: '<c r="%s" s="%s" t="n"><v>%s</v></c>' % (ref, m.group(1), value)
                else:
                    new = lambda m: '<c r="%s" s="%s" t="inlineStr"><is><t>%s</t></is></c>' % (ref, m.group(1), value)
                payload = pat.sub(new, xml, count=1).encode('utf-8')
            z.writestr(info, payload, compress_type=info.compress_type)
    write(path, out.getvalue())


def tamper(paths, sheet, key, field, value, xlsx_value=None):
    """Adulteração CONSISTENTE: mesmo valor no CSV e na célula equivalente do XLSX."""
    csv_set(getattr(paths, FILES[sheet]), key, field, value, COLS[sheet])
    xlsx_set(paths.xlsx, sheet, key, field, value if xlsx_value is None else xlsx_value)


class CopyCase(unittest.TestCase):
    """Uma cópia nova por teste; a base oficial é conferida por hash no fim."""

    def setUp(self):
        self.hashes = official_hashes()
        self.root = make_copy()
        self.paths = A.Paths(self.root)
        self.before = self.current()
        self.before_sha = {p: sha(p) for p in self.paths.official()}

    def tearDown(self):
        A.CRASH_AT = None
        shutil.rmtree(self.root, ignore_errors=True)
        assert official_hashes() == self.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def current(self):
        return {p: A._read(p) for p in self.paths.official()}

    def current_sha(self):
        return {p: sha(p) for p in self.paths.official()}

    def plan_l0(self):
        return A.prepare(A.load(self.root), 'L0_CANARIO')


# ---------------------------------------------------------------------------
# FINDING 1 — campos imutáveis dos registros-alvo
# ---------------------------------------------------------------------------
class Finding1CamposImutaveis(CopyCase):
    def assertRefused(self):
        with self.assertRaisesRegex(A.AbortLote, 'campos imutáveis|arestas-alvo'):
            A.prepare(A.load(self.root), 'L0_CANARIO')

    def test_ataque_codex_e0294_sentido_unidirecional(self):
        # Reprodução exata: CSV, XLSX e dados carregados consistentes.
        tamper(self.paths, 'ARESTAS', 'E0294', 'sentido', 'unidirecional')
        ld = A.load(self.root)
        self.assertEqual(next(e for e in ld.src.edges if e['id'] == 'E0294')['sentido'], 'unidirecional')
        self.assertEqual(A.xlsx_tables(A._read(self.paths.xlsx))['ARESTAS']['E0294'][1][6], 'unidirecional')
        with self.assertRaisesRegex(A.AbortLote, 'campos imutáveis'):
            A.prepare(ld, 'L0_CANARIO')

    def test_origem_de_acesso(self):
        tamper(self.paths, 'ARESTAS', 'E0295', 'origem', 'P|PA0002')
        with self.assertRaises(A.AbortLote):
            A.prepare(A.load(self.root), 'L0_CANARIO')

    def test_via_de_acesso(self):
        tamper(self.paths, 'ARESTAS', 'E0294', 'via', 'Rua 12')
        self.assertRefused()

    def test_tipo_de_acesso(self):
        tamper(self.paths, 'ARESTAS', 'E1291', 'tipo', 'CORREDOR')
        self.assertRefused()

    def test_id_de_acesso(self):
        tamper(self.paths, 'ARESTAS', 'E0294', 'id', 'E9294')
        self.assertRefused()

    def test_tipo_do_pa(self):
        tamper(self.paths, 'NOS', 'P|PA0280', 'tipo', 'POI')
        self.assertRefused()

    def test_via_do_pa(self):
        # XLSX guarda a via da Rua na coluna Avenida (divergência histórica): adultera as duas posições.
        csv_set(self.paths.nos, 'P|PA0001', 'rua', 'Rua 12', A.NOS_COLS)
        xlsx_set(self.paths.xlsx, 'NOS', 'P|PA0001', 'avenida', 'Rua 12')
        self.assertRefused()

    def test_metadados_do_pa(self):
        for field, value in (('rotulo', '3UD PLASTIC X'), ('lado', 'Norte (voltado para a Rua 11)'),
                             ('zona', 'OUTRA'), ('id_expositor', 'EXP999')):
            with self.subTest(field=field):
                root = make_copy()
                try:
                    paths = A.Paths(root)
                    tamper(paths, 'NOS', 'P|PA0001', field, value)
                    with self.assertRaisesRegex(A.AbortLote, 'campos imutáveis'):
                        A.prepare(A.load(root), 'L0_CANARIO')
                finally:
                    shutil.rmtree(root, ignore_errors=True)

    def test_eixo_fixo_do_pa(self):
        # y de um PA de Rua não é mutável (só x é)
        tamper(self.paths, 'NOS', 'P|PA0001', 'y', '931', xlsx_value=931)
        self.assertRefused()

    def test_imutavel_de_ponto_de_outro_lote(self):
        tamper(self.paths, 'ARESTAS', 'E0350', 'sentido', 'unidirecional')    # PA0029, retido
        self.assertRefused()

    def test_mascara_cobre_so_os_campos_mutaveis(self):
        man = A.load_manifest()
        ld = A.load(self.root)
        fp = A.immutable_fingerprint(ld.src, man)
        # mudar um campo mutável não altera a impressão digital...
        src = clone_src(ld.src)
        next(e for e in src.edges if e['id'] == 'E0294')['peso'] = '1.0'
        src.nodes['P|PA0001']['x'] = '1.0'
        self.assertEqual(A.immutable_fingerprint(src, man), fp)
        # ...mas qualquer outro campo, sim
        for mutate in (lambda s: s.nodes['P|PA0001'].update(y='1'),
                       lambda s: next(e for e in s.edges if e['id'] == 'E0294').update(sentido='x'),
                       lambda s: next(e for e in s.edges if e['id'] == 'E0294').update(origem='P|PA0002')):
            s2 = clone_src(ld.src)
            try:
                mutate(s2)
                self.assertNotEqual(A.immutable_fingerprint(s2, man), fp)
            except A.AbortLote:
                pass


# ---------------------------------------------------------------------------
# FINDING 2 — pertencimento ao lote recalculado da base
# ---------------------------------------------------------------------------
class Finding2Pertencimento(unittest.TestCase):
    """Estado pós-L0 numa cópia; o manifesto é adulterado só em memória."""

    @classmethod
    def setUpClass(cls):
        cls.hashes = official_hashes()
        cls.root = make_copy()
        A.commit_plan(A.prepare(A.load(cls.root), 'L0_CANARIO'))
        cls.ld = A.load(cls.root)
        cls.man = A.load_manifest()

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.root, ignore_errors=True)
        assert official_hashes() == cls.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def move(self, man, pid, src_lot, dst_lot, via):
        man['lotes'][src_lot]['ids'].remove(pid)
        man['lotes'][dst_lot]['ids'].append(pid)
        man['pontos'][pid]['lote'] = dst_lot
        man['pontos'][pid]['via'] = via

    def refused(self, man, lote='L1_RUAS', pattern='pertence estruturalmente|manifesto'):
        with self.assertRaisesRegex(A.AbortLote, pattern):
            A.prepare(self.ld, lote, man)

    def test_ataque_codex_troca_pa0012_pa0013(self):
        man = copy.deepcopy(self.man)
        self.assertIn('P|PA0012', man['lotes']['L1_RUAS']['ids'])
        self.assertIn('P|PA0013', man['lotes']['L3_AVENIDAS_N_R']['ids'])
        v12, v13 = man['pontos']['P|PA0012']['via'], man['pontos']['P|PA0013']['via']
        self.assertEqual((v12, v13), ('Rua 8', 'Avenida Q'))
        self.move(man, 'P|PA0012', 'L1_RUAS', 'L3_AVENIDAS_N_R', v13)
        self.move(man, 'P|PA0013', 'L3_AVENIDAS_N_R', 'L1_RUAS', v12)
        # as transformações reais continuam no manifesto; a validação declarativa passa
        A.validate_manifest(man)
        with self.assertRaisesRegex(A.AbortLote, r'P\|PA001[23]: pertence estruturalmente'):
            A.prepare(self.ld, 'L1_RUAS', man)

    def test_l1_para_l2(self):
        man = copy.deepcopy(self.man)
        self.move(man, 'P|PA0012', 'L1_RUAS', 'L2_AVENIDAS_C_M', 'Avenida D')
        self.refused(man)

    def test_l2_para_l3(self):
        man = copy.deepcopy(self.man)
        self.move(man, 'P|PA0011', 'L2_AVENIDAS_C_M', 'L3_AVENIDAS_N_R', 'Avenida P')
        self.refused(man)

    def test_l3_para_l1(self):
        man = copy.deepcopy(self.man)
        self.move(man, 'P|PA0013', 'L3_AVENIDAS_N_R', 'L1_RUAS', 'Rua 8')
        self.refused(man)

    def test_so_via_adulterada(self):
        man = copy.deepcopy(self.man)
        man['pontos']['P|PA0012']['via'] = 'Rua 9'          # continua Rua/L1, mas não é a via real
        self.refused(man, pattern='manifesto declara')

    def test_so_lote_adulterado(self):
        man = copy.deepcopy(self.man)
        man['pontos']['P|PA0012']['lote'] = 'L3_AVENIDAS_N_R'
        self.refused(man)

    def test_so_eixo_adulterado(self):
        man = copy.deepcopy(self.man)
        man['pontos']['P|PA0012']['eixo'] = 'y'
        with self.assertRaises(A.AbortLote):
            A.prepare(self.ld, 'L1_RUAS', man)

    def test_membership_independe_de_validate_manifest(self):
        # check_membership sozinho detecta a troca, mesmo sem validate_manifest
        man = copy.deepcopy(self.man)
        self.move(man, 'P|PA0013', 'L3_AVENIDAS_N_R', 'L1_RUAS', 'Rua 8')
        states = A.lot_states(self.ld.src, man)
        with self.assertRaisesRegex(A.AbortLote, 'pertence estruturalmente'):
            A.check_membership(self.ld, man, states)

    def test_aplicado_com_lote_adulterado(self):
        man = copy.deepcopy(self.man)
        man['pontos']['P|PA0001']['lote'] = 'L1_RUAS'        # PA0001 já APLICADO (L0)
        with self.assertRaises(A.AbortLote):
            A.check_membership(self.ld, man, A.lot_states(self.ld.src, man))
        man = copy.deepcopy(self.man)
        man['pontos']['P|PA0001']['via'] = 'Rua 12'
        with self.assertRaisesRegex(A.AbortLote, 'manifesto declara'):
            A.check_membership(self.ld, man, A.lot_states(self.ld.src, man))

    def test_aplicado_conferido_pela_estrutura_real(self):
        states = A.lot_states(self.ld.src, self.man)
        self.assertEqual(states['L0_CANARIO'], 'APLICADO')
        A.check_membership(self.ld, self.man, states)          # estado legítimo passa
        # adultera o estado real de um aplicado (peso fora da representação histórica)
        src = clone_src(self.ld.src)
        e = next(e for e in src.edges if e['id'] == 'E0294')
        e['peso'] = '159.9'
        ld = A.Loaded(self.ld.paths, self.ld.raw, src, self.ld.human, self.ld.rows)
        with self.assertRaisesRegex(A.AbortLote, 'representação histórica'):
            A.verify_applied_pa(src, self.ld.rows['P|PA0001'], A._incident(src))
        with self.assertRaises(A.AbortLote):
            A.check_membership(ld, self.man, states)

    def test_estado_legitimo_pos_l0_aceita_l1(self):
        plan = A.prepare(self.ld, 'L1_RUAS', self.man)
        self.assertEqual(len(plan.transforms), 98)


# ---------------------------------------------------------------------------
# FINDING 3 — transação recuperável (crash × exceção)
# ---------------------------------------------------------------------------
class Finding3Transacao(CopyCase):
    def crash(self, point, exc=A.SimulatedCrash):
        plan = self.plan_l0()
        A.CRASH_AT = (point, exc)
        with self.assertRaises(exc):
            A.commit_plan(plan)
        A.CRASH_AT = None
        return plan

    def assertBefore(self):
        self.assertEqual(self.current_sha(), self.before_sha)

    def assertNoResidue(self):
        self.assertEqual(self.paths.residues(), [])

    def assertPendingBlocksNormalRun(self):
        with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):
            A.load(self.root)
        rc, out = run_cli('--raiz', self.root, '--lote', 'L0_CANARIO', '--apply')
        self.assertEqual(rc, 3, out)
        self.assertIn('--recover', out)

    def recover_cli(self):
        return run_cli('--raiz', self.root, '--recover')

    # A) falha antes de qualquer replace (exceção tratada)
    def test_A_falha_antes_de_qualquer_replace(self):
        self.crash('preparado', RuntimeError)
        self.assertBefore()
        self.assertNoResidue()

    def test_A2_falha_ao_gravar_backup(self):
        plan = self.plan_l0()
        real = A._write_durable

        def flaky(path, data):
            if path.endswith(A.BAK_SUFFIX):
                raise OSError('disco cheio')
            return real(path, data)

        with mock.patch.object(A, '_write_durable', flaky):
            with self.assertRaises(OSError):
                A.commit_plan(plan)
        self.assertBefore()
        self.assertNoResidue()

    def _crash_and_recover_to_before(self, point):
        plan = self.crash(point)
        cur = self.current_sha()
        self.assertNotEqual(cur, self.before_sha)                 # estado misto/novo no disco
        self.assertPendingBlocksNormalRun()
        content = A.read_journal(self.paths)
        self.assertEqual(content['fase'], 'PREPARED')
        rc, out = self.recover_cli()
        self.assertEqual(rc, 0, out)
        self.assertIn('revertida', out)
        self.assertBefore()
        self.assertNoResidue()
        return plan, cur

    # B/C/D) crash depois do 1º, 2º e 3º replace, antes de COMMITTED
    def test_B_crash_apos_primeiro_replace(self):
        plan, cur = self._crash_and_recover_to_before('replace_1')
        p = self.paths.official()
        self.assertEqual([cur[x] for x in p], [plan.after_hashes[p[0]], plan.before_hashes[p[1]], plan.before_hashes[p[2]]])

    def test_C_crash_apos_segundo_replace(self):
        plan, cur = self._crash_and_recover_to_before('replace_2')
        p = self.paths.official()
        self.assertEqual([cur[x] for x in p], [plan.after_hashes[p[0]], plan.after_hashes[p[1]], plan.before_hashes[p[2]]])

    def test_D_crash_apos_terceiro_replace_antes_de_committed(self):
        plan, cur = self._crash_and_recover_to_before('replace_3')
        self.assertEqual(cur, plan.after_hashes)

    def test_rollback_de_excecao_tratada_no_meio(self):
        self.crash('replace_2', RuntimeError)
        self.assertBefore()
        self.assertNoResidue()

    # E) crash depois de COMMITTED, antes da limpeza
    def test_E_crash_apos_committed(self):
        plan = self.crash('committed')
        self.assertEqual(self.current_sha(), plan.after_hashes)
        self.assertEqual(A.read_journal(self.paths)['fase'], 'COMMITTED')
        self.assertPendingBlocksNormalRun()
        rc, out = self.recover_cli()
        self.assertEqual(rc, 0, out)
        self.assertIn('COMMITTED', out)
        self.assertEqual(self.current_sha(), plan.after_hashes)    # não volta parcialmente
        self.assertNoResidue()
        states = A.lot_states(A.load(self.root).src, A.load_manifest())
        self.assertEqual(states['L0_CANARIO'], 'APLICADO')

    def test_E2_committed_com_oficial_fora_do_after_recusa(self):
        self.crash('committed')
        write(self.paths.nos, self.before[self.paths.nos])
        rc, out = self.recover_cli()
        self.assertEqual(rc, 4, out)
        self.assertTrue(os.path.exists(self.paths.journal))

    # F) journal sem backup
    def test_F_journal_sem_backup(self):
        self.crash('replace_1')
        cur = self.current()
        os.remove(self.paths.arestas + A.BAK_SUFFIX)
        rc, out = self.recover_cli()
        self.assertEqual(rc, 4, out)
        self.assertIn('backup ausente', out)
        self.assertEqual(self.current(), cur)

    # G) backup adulterado
    def test_G_backup_adulterado(self):
        self.crash('replace_1')
        cur = self.current()
        write(self.paths.xlsx + A.BAK_SUFFIX, b'lixo')
        rc, out = self.recover_cli()
        self.assertEqual(rc, 4, out)
        self.assertIn('backup adulterado', out)
        self.assertEqual(self.current(), cur)

    # H) temporário adulterado
    def test_H_temporario_adulterado_apos_crash(self):
        self.crash('preparado')
        write(self.paths.arestas + A.TMP_SUFFIX, b'lixo')
        rc, out = self.recover_cli()
        self.assertEqual(rc, 0, out)                   # temporários nunca são fonte da recuperação
        self.assertBefore()
        self.assertNoResidue()

    def test_H2_temporario_adulterado_antes_da_troca(self):
        plan = self.plan_l0()
        real = A._crashpoint

        def sabotage(name):
            if name == 'preparado':
                write(self.paths.arestas + A.TMP_SUFFIX, b'lixo')
            return real(name)

        with mock.patch.object(A, '_crashpoint', sabotage):
            with self.assertRaisesRegex(A.AbortLote, 'adulterado'):
                A.commit_plan(plan)
        self.assertBefore()
        self.assertNoResidue()

    # I) oficial adulterado durante a recuperação
    def test_I_oficial_adulterado(self):
        self.crash('replace_1')
        write(self.paths.arestas, b'id,origem\r\nlixo\r\n')
        cur = self.current()
        rc, out = self.recover_cli()
        self.assertEqual(rc, 4, out)
        self.assertIn('estado desconhecido', out)
        self.assertEqual(self.current(), cur)
        self.assertTrue(os.path.exists(self.paths.journal))

    # J) journal corrompido
    def test_J_journal_corrompido(self):
        self.crash('replace_1')
        cur = self.current()
        obj = json.loads(A._read(self.paths.journal).decode('utf-8'))
        obj['conteudo']['arquivos'][0]['antes'] = obj['conteudo']['arquivos'][0]['depois']
        write(self.paths.journal, json.dumps(obj).encode('utf-8'))
        rc, out = self.recover_cli()
        self.assertEqual(rc, 4, out)
        self.assertIn('checksum', out)
        write(self.paths.journal, b'{nao e json')
        rc, out = self.recover_cli()
        self.assertEqual(rc, 4, out)
        self.assertIn('corrompido', out)
        self.assertEqual(self.current(), cur)

    # K) resíduos sem journal
    def test_K_residuos_sem_journal(self):
        # lock com conteúdo 'x' é lock INVÁLIDO (C.1.4): recusado antes de olhar o journal
        for residue, msg in ((self.paths.nos + A.BAK_SUFFIX, 'sem journal'), (self.paths.lock, 'lock inválido'),
                             (self.paths.xlsx + A.TMP_SUFFIX, 'sem journal')):
            with self.subTest(residue=os.path.basename(residue)):
                write(residue, b'x')
                try:
                    with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):
                        A.load(self.root)
                    rc, out = self.recover_cli()
                    self.assertEqual(rc, 4, out)
                    self.assertIn(msg, out)
                    self.assertEqual(self.current(), self.before)
                    self.assertEqual(A._read(residue), b'x')
                finally:
                    os.remove(residue)

    # L) segundo --recover depois de recuperação concluída
    def test_L_segundo_recover(self):
        self.crash('replace_2')
        self.assertEqual(self.recover_cli()[0], 0)
        rc, out = self.recover_cli()
        self.assertEqual(rc, 0, out)
        self.assertIn('nada a recuperar', out)
        self.assertBefore()

    def test_recover_nao_combina_com_outras_opcoes(self):
        rc, out = run_cli('--raiz', self.root, '--recover', '--lote', 'L0_CANARIO')
        self.assertEqual(rc, 2)

    def test_aplicacao_normal_deixa_zero_residuos(self):
        plan = self.plan_l0()
        A.commit_plan(plan)
        self.assertEqual(self.current_sha(), plan.after_hashes)
        self.assertNoResidue()

    # Concorrência: lock exclusivo
    def test_lock_invalido_impede_aplicacao(self):
        # lock existente fora do schema (C.1.4): nunca é assumido nem alterado
        plan = self.plan_l0()
        write(self.paths.lock, b'{"pid": 1}')
        with self.assertRaisesRegex(A.AbortLote, 'lock inválido'):
            A.commit_plan(plan)
        self.assertBefore()
        self.assertEqual(A._read(self.paths.lock), b'{"pid": 1}')   # lock alheio preservado intacto

    def test_lock_orfao_valido_impede_aplicacao(self):
        # dono registrado válido + lock do SO livre = operação interrompida -> --recover
        plan = self.plan_l0()
        lock = json.dumps({'pid': 1, 'token': 'b' * 32, 'operacao': 'apply', 'criado': '2026-09-29T10:00:00'}).encode()
        write(self.paths.lock, lock)
        with self.assertRaisesRegex(A.AbortLote, 'lock órfão'):
            A.commit_plan(plan)
        self.assertBefore()
        self.assertEqual(A._read(self.paths.lock), lock)

    def test_residuo_alheio_nao_e_apagado_pelo_commit(self):
        plan = self.plan_l0()
        write(self.paths.nos + A.BAK_SUFFIX, b'de outra transacao')
        with self.assertRaisesRegex(A.AbortLote, 'resíduos de transação'):
            A.commit_plan(plan)
        self.assertEqual(A._read(self.paths.nos + A.BAK_SUFFIX), b'de outra transacao')
        self.assertFalse(os.path.exists(self.paths.lock))
        self.assertBefore()

    def test_duas_aplicacoes_concorrentes(self):
        # duas preparações sobre o mesmo BEFORE: só a primeira grava; a segunda é recusada
        p1, p2 = self.plan_l0(), self.plan_l0()
        A.commit_plan(p1)
        with self.assertRaisesRegex(A.AbortLote, 'mudou depois do prepare'):
            A.commit_plan(p2)
        self.assertEqual(self.current_sha(), p1.after_hashes)
        self.assertNoResidue()


# ---------------------------------------------------------------------------
# FINDING 4 — TOCTOU entre prepare e escrita
# ---------------------------------------------------------------------------
class Finding4Toctou(CopyCase):
    def _tamper_then_write(self, path):
        plan = self.plan_l0()
        data = self.before[path]
        write(path, data + b' ' if path.endswith('.csv') else data[:-1] + bytes([data[-1] ^ 1]))
        changed = self.current()
        with self.assertRaisesRegex(A.AbortLote, 'mudou depois do prepare'):
            A.commit_plan(plan)
        self.assertEqual(self.current(), changed)                   # zero substituições
        self.assertEqual(self.paths.residues(), [])

    def test_ataque_codex_nos_csv(self):
        self._tamper_then_write(self.paths.nos)

    def test_arestas_csv(self):
        self._tamper_then_write(self.paths.arestas)

    def test_xlsx(self):
        self._tamper_then_write(self.paths.xlsx)

    def test_alterado_e_restaurado_prossegue(self):
        plan = self.plan_l0()
        write(self.paths.nos, self.before[self.paths.nos] + b'x')
        write(self.paths.nos, self.before[self.paths.nos])          # bytes idênticos (mtime diferente)
        A.commit_plan(plan)
        self.assertEqual(self.current_sha(), plan.after_hashes)

    def test_alteracao_depois_do_journal_antes_do_replace(self):
        plan = self.plan_l0()
        real = A._crashpoint

        def sabotage(name):
            if name == 'preparado':
                write(self.paths.xlsx, self.before[self.paths.xlsx] + b'\0')
            return real(name)

        with mock.patch.object(A, '_crashpoint', sabotage):
            with self.assertRaises(A.ConflictAbort):
                A.commit_plan(plan)
        # C.1.4: journal PREPARED já existia (0 trocas) e um oficial é UNKNOWN ->
        # CONFLICT, nada sobrescrito, nada limpo, nunca ROLLED_BACK.
        self.assertEqual(sha(self.paths.nos), self.before_sha[self.paths.nos])
        self.assertEqual(sha(self.paths.arestas), self.before_sha[self.paths.arestas])
        self.assertEqual(A._read(self.paths.xlsx), self.before[self.paths.xlsx] + b'\0')
        c = A.read_journal(self.paths)
        self.assertEqual(c['fase'], 'CONFLICT')
        self.assertEqual(c['conflito']['arquivo'], self.paths.rel(self.paths.xlsx))
        self.assertEqual(c['substituidos'], [])
        self.assertTrue(all(os.path.exists(p + A.BAK_SUFFIX) for p in self.paths.official()))


# ---------------------------------------------------------------------------
# Fotografia CSV × XLSX (posição e valor)
# ---------------------------------------------------------------------------
class FotografiaDivergencias(CopyCase):
    def test_valor_de_divergencia_muda_na_mesma_posicao(self):
        man = A.load_manifest()
        ld = A.load(self.root)
        div = A.divergences(A._parse_csv_bytes(ld.raw[self.paths.nos]), A._parse_csv_bytes(ld.raw[self.paths.arestas]),
                            A.xlsx_tables(ld.raw[self.paths.xlsx]))
        # divergência antiga de um registro FORA dos alvos, em célula de texto do XLSX
        sheet, key, field, csv_v, xlsx_v = next(d for d in div if d[0] == 'NOS' and d[1] not in man['pontos']
                                                 and d[2] == 'avenida' and d[4])
        xlsx_set(self.paths.xlsx, sheet, key, field, xlsx_v + ' ALTERADO')
        ld2 = A.load(self.root)
        div2 = A.divergences(A._parse_csv_bytes(ld2.raw[self.paths.nos]),
                             A._parse_csv_bytes(ld2.raw[self.paths.arestas]), A.xlsx_tables(ld2.raw[self.paths.xlsx]))
        # a POSIÇÃO é a mesma (o mecanismo antigo não veria nada)...
        self.assertEqual([d[:3] for d in div2], [d[:3] for d in div])
        # ...mas o VALOR mudou, e o novo mecanismo recusa
        self.assertNotEqual(A.divergence_digest(div2), man['divergencias_csv_xlsx']['sha256'])
        with self.assertRaisesRegex(A.AbortLote, 'divergências CSV × XLSX'):
            A.prepare(ld2, 'L0_CANARIO')

    def test_fotografia_registra_valores(self):
        ld = A.load(self.root)
        div = A.divergences(A._parse_csv_bytes(ld.raw[self.paths.nos]), A._parse_csv_bytes(ld.raw[self.paths.arestas]),
                            A.xlsx_tables(ld.raw[self.paths.xlsx]))
        self.assertEqual(len(div), 2017)
        self.assertTrue(all(len(d) == 5 for d in div))
        self.assertIn(('NOS', 'P|PA0001', 'avenida', '', 'Rua 11'), div)

    def test_campo_alvo_divergente_e_recusado(self):
        xlsx_set(self.paths.xlsx, 'ARESTAS', 'E0294', 'peso', 26.3)
        with self.assertRaisesRegex(A.AbortLote, 'divergências CSV × XLSX'):
            A.prepare(A.load(self.root), 'L0_CANARIO')

    def test_falha_em_um_pa_aborta_o_lote_inteiro(self):
        # último PA do L0 com peso adulterado de forma consistente: nenhum dos 11 é escrito
        tamper(self.paths, 'ARESTAS', 'E1994', 'peso', '66.6', xlsx_value=66.6)
        tampered = self.current()
        rc, out = run_cli('--raiz', self.root, '--lote', 'L0_CANARIO', '--apply')
        self.assertEqual(rc, 3, out)
        self.assertIn('ABORTADO', out)
        self.assertEqual(self.current(), tampered)
        self.assertEqual(self.paths.residues(), [])

    def test_mudanca_fora_do_alvo_aborta(self):
        tamper(self.paths, 'NOS', 'X|Rua 10|Avenida G', 'x', '1031', xlsx_value=1031)
        with self.assertRaisesRegex(A.AbortLote, 'campos imutáveis'):
            A.prepare(A.load(self.root), 'L0_CANARIO')


# ---------------------------------------------------------------------------
# Regressão: L0 → L3 em cópia
# ---------------------------------------------------------------------------
class QuatroLotesEmCopia(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.hashes = official_hashes()
        cls.root = make_copy()
        cls.paths = A.Paths(cls.root)
        cls.ld0 = A.load(cls.root)
        cls.plans = {}
        for lote in A.LOT_ORDER:
            plan = A.prepare(A.load(cls.root), lote)
            A.commit_plan(plan)
            cls.plans[lote] = plan
        cls.ld = A.load(cls.root)
        cls.man = A.load_manifest()

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.root, ignore_errors=True)
        assert official_hashes() == cls.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def test_240_aplicados_e_4_retidos(self):
        self.assertEqual({k: len(p.transforms) for k, p in self.plans.items()},
                         {'L0_CANARIO': 11, 'L1_RUAS': 98, 'L2_AVENIDAS_C_M': 85, 'L3_AVENIDAS_N_R': 46})
        states = A.lot_states(self.ld.src, self.man)
        self.assertEqual(set(states.values()), {'APLICADO'})
        A.check_membership(self.ld, self.man, states)
        m2 = {p for p, r in self.ld.rows.items() if r['classificacao'] == 'M2_ALTA_CONFIANCA'}
        self.assertEqual(m2, set(A.RETIDOS))
        for pid in A.RETIDOS:
            self.assertEqual(self.ld.src.nodes[pid], self.ld0.src.nodes[pid])
            self.assertEqual(sorted(tuple(e.items()) for e in self.ld.src.edges if pid in (e['origem'], e['destino'])),
                             sorted(tuple(e.items()) for e in self.ld0.src.edges if pid in (e['origem'], e['destino'])))

    def test_estrutura_e_campos_autorizados(self):
        a, b = self.ld0.src, self.ld.src
        A.check_global(a.nodes, a.edges, b.nodes, b.edges)
        allowed_n = {(p, r['eixo']) for p, r in self.man['pontos'].items()}
        allowed_e = set()
        for r in self.man['pontos'].values():
            for eid, (dest, _w) in r['antes']['arestas'].items():
                allowed_e.add((eid, 'peso'))
                if r['depois']['arestas'][eid][0] != dest:
                    allowed_e.add((eid, 'destino'))
        A.check_authorized(a.nodes, a.edges, b.nodes, b.edges, allowed_n, allowed_e)
        self.assertEqual(A.immutable_fingerprint(b, self.man), self.man['fingerprint_campos_imutaveis'])
        classes = {p: r['classificacao'] for p, r in self.ld.rows.items()}
        self.assertEqual(sum(c == 'COERENTE' for c in classes.values()), 570 + 240)
        self.assertEqual(sum(c == 'COERENTE_CRUZAMENTO' for c in classes.values()), 8)

    def test_sem_transacao_pendente(self):
        self.assertEqual(self.paths.residues(), [])
        self.assertEqual(A.recover(self.root), 'nada a recuperar')

    def test_divergencias_preservadas(self):
        ld = self.ld
        div = A.divergences(A._parse_csv_bytes(ld.raw[self.paths.nos]), A._parse_csv_bytes(ld.raw[self.paths.arestas]),
                            A.xlsx_tables(ld.raw[self.paths.xlsx]))
        self.assertEqual(A.divergence_digest(div), self.man['divergencias_csv_xlsx']['sha256'])


# ===========================================================================
# C.1.3 — segunda revisão Codex
# ===========================================================================
CHILD = r'''
import os, sys
sys.path.insert(0, %r)
import apply_m2 as A
root, mode, point, op = sys.argv[1:5]
A.CRASH_AT = (point, {'pause': 'PAUSE', 'exit': 'EXIT'}[mode]) if mode != 'none' else None
if op == 'apply':
    A.commit_plan(A.prepare(A.load(root), 'L0_CANARIO'))
    print('APLICADO')
elif op == 'recover':
    print(A.recover(root))
elif op == 'hold':
    h = A.acquire_lock(A.Paths(root), 'apply')
    A._crashpoint(point)
    A.release_lock(h)
    print('LIBERADO')
''' % HERE


class Proc:
    """Processo real (apply/recover/hold) que pausa ou morre num ponto do protocolo."""

    def __init__(self, root, op, mode='none', point='-'):
        self.dir = tempfile.mkdtemp(prefix='expogo_m2_pause_')
        env = dict(os.environ, M2_PAUSE_DIR=self.dir, PYTHONIOENCODING='utf-8')
        self.p = subprocess.Popen([sys.executable, '-c', CHILD, root, mode, point, op], env=env,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding='utf-8')

    def wait_paused(self, timeout=180):
        import time
        end = time.time() + timeout
        while not os.path.exists(os.path.join(self.dir, 'pausado')):
            if self.p.poll() is not None:
                raise AssertionError('processo terminou antes de pausar: %s' % (self.p.communicate(),))
            if time.time() > end:
                self.p.kill()
                raise AssertionError('timeout esperando pausa')
            time.sleep(0.05)

    def resume(self):
        write(os.path.join(self.dir, 'continuar'), b'')

    def finish(self, timeout=300):
        out, err = self.p.communicate(timeout=timeout)
        shutil.rmtree(self.dir, ignore_errors=True)
        return self.p.returncode, out + err


def snapshot(paths):
    """Bytes de TUDO que a transação usa: oficiais, journal, temporários, backups e lock."""
    files = list(paths.official()) + [paths.journal, paths.journal + '.tmp', paths.lock]
    files += [p + s for p in paths.official() for s in (A.TMP_SUFFIX, A.BAK_SUFFIX, A.RESTORE_SUFFIX)]
    return {f: (A._read(f) if os.path.exists(f) else None) for f in files}


def hook(**actions):
    """_crashpoint substituto: {ponto: callable ou classe de exceção}."""
    def cp(name):
        a = actions.get(name)
        if a is None:
            return
        if isinstance(a, type) and issubclass(a, BaseException):
            raise a('falha simulada em %s' % name)
        a()
    return cp


# ---------------------------------------------------------------------------
# ALTO 1 — alteração externa entre substituições
# ---------------------------------------------------------------------------
class Alto1ConflitoEntreTrocas(CopyCase):
    EXTERNO = b'id,origem,destino,peso,tipo,via,sentido\r\nEXTERNO,a,b,1,X,Y,Z\r\n'

    def conflict_run(self, **actions):
        plan = self.plan_l0()
        with mock.patch.object(A, '_crashpoint', hook(**actions)):
            with self.assertRaises(A.ConflictAbort) as cm:
                A.commit_plan(plan)
        return plan, cm.exception

    def assertConflictPreserved(self, plan, conflict_path, external, momento):
        c = A.read_journal(self.paths)
        self.assertEqual(c['fase'], 'CONFLICT')
        self.assertEqual(c['conflito']['arquivo'], self.paths.rel(conflict_path))
        self.assertEqual(c['conflito']['observado'], A._sha(external))
        self.assertEqual(c['conflito']['momento'], momento)
        self.assertEqual(A._read(conflict_path), external)                       # bytes externos intactos
        for p in self.paths.official():
            self.assertTrue(os.path.exists(p + A.BAK_SUFFIX), p)                  # backups mantidos
        with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):          # execução normal recusa
            A.load(self.root)
        snap = snapshot(self.paths)
        with self.assertRaisesRegex(A.AbortLote, 'estado desconhecido'):         # recover não apaga o conflito
            A.recover(self.root)
        after_snap = snapshot(self.paths)
        self.assertEqual({k: v for k, v in after_snap.items() if k != self.paths.journal},
                         {k: v for k, v in snap.items() if k != self.paths.journal})
        self.assertEqual(A._read(conflict_path), external)

    def test_A_arestas_alterado_entre_troca_nos_e_troca_arestas(self):
        ext = self.EXTERNO
        plan, exc = self.conflict_run(replace_1=lambda: write(self.paths.arestas, ext))
        self.assertEqual(sha(self.paths.nos), plan.after_hashes[self.paths.nos])       # nos pode estar AFTER
        self.assertEqual(sha(self.paths.xlsx), plan.before_hashes[self.paths.xlsx])    # XLSX não substituído
        self.assertTrue(os.path.exists(self.paths.xlsx + A.TMP_SUFFIX))
        self.assertEqual(A.read_journal(self.paths)['substituidos'], [self.paths.rel(self.paths.nos)])
        self.assertConflictPreserved(plan, self.paths.arestas, ext, 'antes_da_troca')
        rc, out = run_cli('--raiz', self.root, '--lote', 'L0_CANARIO', '--apply')
        self.assertEqual(rc, 3, out)
        # resolução manual (arestas volta ao BEFORE) -> --recover consegue reverter tudo
        write(self.paths.arestas, self.before[self.paths.arestas])
        self.assertIn('revertida', A.recover(self.root))
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertEqual(self.paths.residues(), [])

    def test_B_xlsx_alterado_entre_troca_arestas_e_troca_xlsx(self):
        ext = self.before[self.paths.xlsx] + b'EXTERNO'
        plan, _ = self.conflict_run(replace_2=lambda: write(self.paths.xlsx, ext))
        self.assertEqual(sha(self.paths.nos), plan.after_hashes[self.paths.nos])
        self.assertEqual(sha(self.paths.arestas), plan.after_hashes[self.paths.arestas])
        self.assertConflictPreserved(plan, self.paths.xlsx, ext, 'antes_da_troca')

    def test_C_alterado_e_restaurado_antes_da_conferencia_prossegue(self):
        plan = self.plan_l0()

        def touch_and_restore():
            write(self.paths.arestas, self.EXTERNO)
            write(self.paths.arestas, self.before[self.paths.arestas])

        with mock.patch.object(A, '_crashpoint', hook(replace_1=touch_and_restore)):
            A.commit_plan(plan)
        self.assertEqual(self.current_sha(), plan.after_hashes)
        self.assertEqual(self.paths.residues(), [])

    def test_D_arquivo_ja_substituido_alterado_antes_do_commit(self):
        ext = b'nos externo\r\n'
        plan, _ = self.conflict_run(pre_commit=lambda: write(self.paths.nos, ext))
        c = A.read_journal(self.paths)
        self.assertNotEqual(c['fase'], 'COMMITTED')
        self.assertEqual(sha(self.paths.arestas), plan.after_hashes[self.paths.arestas])
        self.assertEqual(sha(self.paths.xlsx), plan.after_hashes[self.paths.xlsx])
        self.assertConflictPreserved(plan, self.paths.nos, ext, 'antes_do_commit')

    def test_D2_arquivo_ja_substituido_alterado_entre_trocas(self):
        ext = b'nos externo\r\n'
        plan, _ = self.conflict_run(replace_2=lambda: write(self.paths.nos, ext))
        self.assertConflictPreserved(plan, self.paths.nos, ext, 'antes_do_commit')

    def test_cli_conflito_retorna_codigo_proprio(self):
        # processo real: pausa depois da 1ª troca, altera arestas, continua
        proc = Proc(self.root, 'apply', 'pause', 'replace_1')
        proc.wait_paused()
        write(self.paths.arestas, self.EXTERNO)
        proc.resume()
        rc, out = proc.finish()
        self.assertNotEqual(rc, 0)
        self.assertIn('CONFLITO', out)
        self.assertEqual(A._read(self.paths.arestas), self.EXTERNO)
        self.assertEqual(A.read_journal(self.paths)['fase'], 'CONFLICT')


# ---------------------------------------------------------------------------
# ALTO 2 — recovery × processo vivo (processos reais)
# ---------------------------------------------------------------------------
class Alto2LockEProcessoVivo(CopyCase):
    def test_A_recover_recusa_com_aplicacao_viva_em_prepared(self):
        plan = self.plan_l0()
        proc = Proc(self.root, 'apply', 'pause', 'preparado')
        proc.wait_paused()
        self.assertEqual(A.read_journal(self.paths)['fase'], 'PREPARED')
        snap = snapshot(self.paths)
        with self.assertRaisesRegex(A.AbortLote, 'processo vivo'):
            A.recover(self.root)
        rc, out = run_cli('--raiz', self.root, '--recover')
        self.assertEqual(rc, 4, out)
        self.assertEqual(snapshot(self.paths), snap)          # journal, temp, backup e lock intocados
        proc.resume()
        rc, out = proc.finish()
        self.assertEqual(rc, 0, out)                          # a aplicação original conclui
        self.assertIn('APLICADO', out)
        self.assertEqual(self.current_sha(), plan.after_hashes)
        self.assertEqual(self.paths.residues(), [])

    def test_B_duas_aplicacoes_simultaneas_so_uma_escreve(self):
        plan2 = self.plan_l0()
        proc = Proc(self.root, 'apply', 'pause', 'preparado')
        proc.wait_paused()
        with self.assertRaisesRegex(A.AbortLote, 'processo vivo'):
            A.commit_plan(plan2)
        rc, out = run_cli('--raiz', self.root, '--lote', 'L0_CANARIO', '--apply')
        self.assertEqual(rc, 3, out)
        proc.resume()
        rc, out = proc.finish()
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.current_sha(), plan2.after_hashes)
        self.assertEqual(self.paths.residues(), [])
        with self.assertRaisesRegex(A.AbortLote, 'mudou depois do prepare'):
            A.commit_plan(plan2)                              # o plano perdedor nunca escreve depois

    def test_C_dois_recoveries_sobre_transacao_orfa(self):
        crash = Proc(self.root, 'apply', 'exit', 'replace_2')
        rc, _ = crash.finish()
        self.assertEqual(rc, 97)                              # morte real do processo
        self.assertEqual(A.read_journal(self.paths)['fase'], 'PREPARED')
        rec1 = Proc(self.root, 'recover', 'pause', 'recover_lock')
        rec1.wait_paused()
        snap = snapshot(self.paths)
        with self.assertRaisesRegex(A.AbortLote, 'processo vivo'):
            A.recover(self.root)
        self.assertEqual(snapshot(self.paths), snap)
        rec1.resume()
        rc, out = rec1.finish()
        self.assertEqual(rc, 0, out)
        self.assertIn('revertida', out)
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertEqual(self.paths.residues(), [])

    def test_D_lock_orfao_com_journal_valido_e_assumido(self):
        crash = Proc(self.root, 'apply', 'exit', 'replace_1')
        self.assertEqual(crash.finish()[0], 97)
        meta = A.read_lock_meta(self.paths)
        self.assertIsInstance(meta, dict)                     # dono registrado, processo morto
        self.assertIn('revertida', A.recover(self.root))
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertFalse(os.path.exists(self.paths.lock))
        self.assertEqual(self.paths.residues(), [])

    def test_E_lock_vivo_sem_journal_nao_e_removido(self):
        holder = Proc(self.root, 'hold', 'pause', 'segurando')
        holder.wait_paused()
        lock = A._read(self.paths.lock)
        with self.assertRaisesRegex(A.AbortLote, 'processo vivo'):
            A.recover(self.root)
        with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):
            A.load(self.root)
        self.assertEqual(A._read(self.paths.lock), lock)
        holder.resume()
        rc, out = holder.finish()
        self.assertEqual(rc, 0, out)
        self.assertFalse(os.path.exists(self.paths.lock))     # o próprio dono removeu

    def test_F_lock_orfao_sem_journal_e_reportado_nao_removido(self):
        holder = Proc(self.root, 'hold', 'exit', 'segurando')
        self.assertEqual(holder.finish()[0], 97)
        lock = A._read(self.paths.lock)
        with self.assertRaisesRegex(A.AbortLote, 'inconsistente'):
            A.recover(self.root)
        self.assertEqual(A._read(self.paths.lock), lock)      # evidência preservada
        with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):
            A.load(self.root)
        with self.assertRaisesRegex(A.AbortLote, 'lock órfão'):
            A.commit_plan(self.plan_l0_ignoring_lock())
        self.assertEqual(A._read(self.paths.lock), lock)
        self.assertEqual(self.current_sha(), self.before_sha)

    def plan_l0_ignoring_lock(self):
        with mock.patch.object(A.Paths, 'residues', lambda self: []):
            return A.prepare(A.load(self.root), 'L0_CANARIO')

    def test_G_token_diferente_nao_remove_lock(self):
        h = A.acquire_lock(self.paths, 'apply')
        try:
            lock = A._read(self.paths.lock)
            # handle sem descritor
            A.release_lock(A.LockHandle(self.paths, None, 'f' * 32, 'intruso'))
            self.assertEqual(A._read(self.paths.lock), lock)
            # handle COM descritor real no mesmo arquivo, mas token de outro dono
            fd = os.open(self.paths.lock, os.O_RDWR | getattr(os, 'O_BINARY', 0))
            A.release_lock(A.LockHandle(self.paths, fd, 'f' * 32, 'intruso'))
            self.assertEqual(A._read(self.paths.lock), lock)
            self.assertTrue(os.path.exists(self.paths.lock))
            A._cleanup_files(self.paths)                      # limpeza nunca apaga o lock
            self.assertEqual(A._read(self.paths.lock), lock)
            with self.assertRaisesRegex(A.AbortLote, 'processo vivo'):
                A.acquire_lock(self.paths, 'recover')         # outro descritor, mesmo processo
        finally:
            A.release_lock(h)
        self.assertFalse(os.path.exists(self.paths.lock))

    def test_pid_vivo_registrado_sem_lock_do_so_e_orfao(self):
        # o critério é o lock do SO, não o PID: nem o PID deste próprio processo prende o lock
        write(self.paths.lock, json.dumps({'pid': os.getpid(), 'token': 'a' * 32, 'operacao': 'apply',
                                           'criado': '2026-09-29T10:00:00'}).encode())
        with self.assertRaisesRegex(A.AbortLote, 'inconsistente'):
            A.recover(self.root)


# ---------------------------------------------------------------------------
# MÉDIO 3 — limpeza retomável (ROLLED_BACK / COMMITTED)
# ---------------------------------------------------------------------------
class Medio3LimpezaRetomavel(unittest.TestCase):
    def setUp(self):
        self.hashes = official_hashes()

    def tearDown(self):
        A.CRASH_AT = None
        assert official_hashes() == self.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def fresh(self):
        root = make_copy()
        paths = A.Paths(root)
        return root, paths, {p: sha(p) for p in paths.official()}

    def crash(self, fn, point):
        A.CRASH_AT = (point, A.SimulatedCrash)
        try:
            with self.assertRaises(A.SimulatedCrash):
                fn()
        finally:
            A.CRASH_AT = None

    def test_rollback_com_crash_na_limpeza_e_retomavel(self):
        for point in ('restore_1', 'restore_2', 'rolled_back', 'limpeza_tmp', 'limpeza_bak_1', 'limpeza_bak_2',
                      'limpeza_bak_3', 'limpeza_journal'):
            with self.subTest(point=point):
                root, paths, before = self.fresh()
                try:
                    self.crash(lambda: A.commit_plan(A.prepare(A.load(root), 'L0_CANARIO')), 'replace_2')
                    self.crash(lambda: A.recover(root), point)            # crash DENTRO da recuperação
                    if point.startswith('limpeza') or point == 'rolled_back':
                        self.assertEqual(A.read_journal(paths)['fase'], 'ROLLED_BACK')
                        self.assertEqual({p: sha(p) for p in paths.official()}, before)
                    if point.startswith('limpeza_bak_'):
                        n = int(point[-1])
                        self.assertFalse(any(os.path.exists(p + A.BAK_SUFFIX) for p in paths.official()[:n]))
                    msg = A.recover(root)                                  # retomada
                    self.assertTrue('revertida' in msg or 'ROLLED_BACK' in msg, msg)
                    self.assertEqual({p: sha(p) for p in paths.official()}, before)
                    self.assertEqual(paths.residues(), [])
                    self.assertFalse(os.path.exists(paths.lock))
                finally:
                    shutil.rmtree(root, ignore_errors=True)

    def test_committed_com_crash_na_limpeza_e_retomavel(self):
        for point in ('committed', 'limpeza_bak_1', 'limpeza_bak_2', 'limpeza_bak_3', 'limpeza_journal'):
            with self.subTest(point=point):
                root, paths, before = self.fresh()
                try:
                    plan = A.prepare(A.load(root), 'L0_CANARIO')
                    self.crash(lambda: A.commit_plan(plan), point)
                    self.assertEqual(A.read_journal(paths)['fase'], 'COMMITTED')
                    self.assertEqual({p: sha(p) for p in paths.official()}, plan.after_hashes)
                    # crash também durante a limpeza feita pelo --recover
                    if point in ('committed', 'limpeza_bak_1'):
                        self.crash(lambda: A.recover(root), 'limpeza_bak_2')
                    msg = A.recover(root)
                    self.assertIn('COMMITTED', msg)
                    self.assertEqual({p: sha(p) for p in paths.official()}, plan.after_hashes)   # nunca volta
                    self.assertEqual(paths.residues(), [])
                finally:
                    shutil.rmtree(root, ignore_errors=True)

    def test_rollback_de_excecao_com_crash_na_limpeza(self):
        root, paths, before = self.fresh()
        try:
            plan = A.prepare(A.load(root), 'L0_CANARIO')
            with mock.patch.object(A, '_crashpoint', hook(replace_2=RuntimeError, limpeza_bak_1=A.SimulatedCrash)):
                with self.assertRaises(A.SimulatedCrash):
                    A.commit_plan(plan)
            self.assertEqual(A.read_journal(paths)['fase'], 'ROLLED_BACK')
            self.assertFalse(os.path.exists(paths.nos + A.BAK_SUFFIX))
            self.assertIn('ROLLED_BACK', A.recover(root))
            self.assertEqual({p: sha(p) for p in paths.official()}, before)
            self.assertEqual(paths.residues(), [])
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_backup_ausente_em_prepared_continua_recusado(self):
        # sem ROLLED_BACK gravado, backup faltando NÃO é aceito como limpeza parcial
        root, paths, before = self.fresh()
        try:
            self.crash(lambda: A.commit_plan(A.prepare(A.load(root), 'L0_CANARIO')), 'replace_2')
            os.remove(paths.nos + A.BAK_SUFFIX)
            with self.assertRaisesRegex(A.AbortLote, 'backup ausente'):
                A.recover(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_rolled_back_com_oficial_fora_do_before_recusa(self):
        root, paths, before = self.fresh()
        try:
            self.crash(lambda: A.commit_plan(A.prepare(A.load(root), 'L0_CANARIO')), 'replace_2')
            self.crash(lambda: A.recover(root), 'rolled_back')
            write(paths.nos, b'externo')
            with self.assertRaisesRegex(A.AbortLote, 'ROLLED_BACK mas'):
                A.recover(root)
            self.assertEqual(A._read(paths.nos), b'externo')
        finally:
            shutil.rmtree(root, ignore_errors=True)


# ---------------------------------------------------------------------------
# MÉDIO 4 — schema estrito do journal
# ---------------------------------------------------------------------------
class Medio4SchemaJournal(CopyCase):
    def setUp(self):
        super().setUp()
        A.CRASH_AT = ('replace_1', A.SimulatedCrash)
        with self.assertRaises(A.SimulatedCrash):
            A.commit_plan(self.plan_l0())
        A.CRASH_AT = None
        self.valid = A._read(self.paths.journal)
        self.content = json.loads(self.valid.decode('utf-8'))['conteudo']

    def check_refused(self, raw, pattern='journal'):
        write(self.paths.journal, raw)
        snap = snapshot(self.paths)
        with self.assertRaisesRegex(A.AbortLote, pattern):
            A.recover(self.root)
        self.assertEqual(snapshot(self.paths), snap)            # nada escrito, nada removido
        write(self.paths.journal, self.valid)

    def mutated(self, fn):
        c = copy.deepcopy(self.content)
        fn(c)
        return A._journal_payload(c)                             # checksum recalculado (válido)

    def test_journal_valido_e_aceito(self):
        self.assertEqual(A.read_journal(self.paths)['fase'], 'PREPARED')

    def test_mutacoes_semanticas_recusadas(self):
        rel0 = self.content['arquivos'][0]['arquivo']
        cases = {
            'lote RETIDOS': lambda c: c.update(lote='RETIDOS'),
            'lote inexistente': lambda c: c.update(lote='L9_TODOS'),
            'fase inexistente': lambda c: c.update(fase='FEITO'),
            'versao inexistente': lambda c: c.update(versao=99),
            'versao com tipo errado': lambda c: c.update(versao='2'),
            'hash 64 nao-hex': lambda c: c['arquivos'][0].update(antes='g' * 64),
            'hash curto': lambda c: c['arquivos'][1].update(depois='ab' * 10),
            'hash maiusculo': lambda c: c['arquivos'][2].update(antes=c['arquivos'][2]['antes'].upper()),
            'arquivo faltando': lambda c: c['arquivos'].pop(),
            'arquivo extra': lambda c: c['arquivos'].append(dict(c['arquivos'][0], arquivo='assets/base_espacial/x.csv')),
            'arquivo duplicado': lambda c: c['arquivos'].__setitem__(1, copy.deepcopy(c['arquivos'][0])),
            'backup fora do caminho': lambda c: c['arquivos'][0].update(backup='../../outside'),
            'temporario fora do caminho': lambda c: c['arquivos'][1].update(temporario='../../outside'),
            'nome oficial adulterado': lambda c: c['arquivos'][0].update(arquivo=rel0.replace('nos', 'NOS')),
            'campo obrigatorio ausente': lambda c: c.pop('lote'),
            'campo de arquivo ausente': lambda c: c['arquivos'][0].pop('backup'),
            'tipo errado': lambda c: c.update(substituidos='assets/base_espacial/nos.csv'),
            'arquivos com tipo errado': lambda c: c.update(arquivos={'a': 1}),
            'campo extra': lambda c: c.update(extra=1),
            'campo extra no arquivo': lambda c: c['arquivos'][0].update(caminho='x'),
            'transacao invalida': lambda c: c.update(transacao='../x'),
            'substituidos fora de ordem': lambda c: c.update(substituidos=[c['arquivos'][1]['arquivo']]),
            'conflito fora da fase': lambda c: c.update(conflito={'arquivo': rel0, 'esperado': 'a' * 64,
                                                                  'observado': 'b' * 64, 'momento': 'rollback'}),
            'CONFLICT sem conflito': lambda c: c.update(fase='CONFLICT'),
        }
        for label, fn in cases.items():
            with self.subTest(label):
                self.check_refused(self.mutated(fn), 'journal inválido')

    def test_envelope_e_checksum(self):
        obj = json.loads(self.valid.decode('utf-8'))
        with self.subTest('checksum errado'):
            bad = dict(obj, sha256='0' * 64)
            self.check_refused(json.dumps(bad).encode(), 'checksum')
        with self.subTest('conteudo alterado sem recalcular checksum'):
            bad = copy.deepcopy(obj)
            bad['conteudo']['lote'] = 'L1_RUAS'
            self.check_refused(json.dumps(bad).encode(), 'checksum')
        with self.subTest('JSON invalido'):
            self.check_refused(b'{nao e json', 'corrompido')
        with self.subTest('envelope com campo extra'):
            self.check_refused(json.dumps(dict(obj, extra=1)).encode(), 'envelope')
        with self.subTest('envelope nao-objeto'):
            self.check_refused(b'[1, 2]', 'envelope')

    def test_caminhos_do_journal_nunca_sao_usados(self):
        # mesmo que um journal adulterado passasse, as operações usam caminhos derivados
        import inspect
        src = inspect.getsource(A._rollback) + inspect.getsource(A._cleanup_files) + inspect.getsource(A._recover_locked)
        self.assertNotIn("['backup']", src)
        self.assertNotIn("['temporario']", src)
        self.assertNotIn("['arquivo']", src)

    def test_journal_legitimo_ainda_recupera(self):
        self.assertIn('revertida', A.recover(self.root))
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertEqual(self.paths.residues(), [])


# ===========================================================================
# C.1.4 — terceira revisão Codex
# ===========================================================================
class C14RollbackUnknown(CopyCase):
    """Nenhum rollback/recovery pode sobrescrever conteúdo externo (UNKNOWN)."""

    EXT = b'id,origem,destino,peso,tipo,via,sentido\r\nEXTERNO,a,b,1,X,Y,Z\r\n'

    def crash_apply(self, point):
        plan = self.plan_l0()
        A.CRASH_AT = (point, A.SimulatedCrash)
        with self.assertRaises(A.SimulatedCrash):
            A.commit_plan(plan)
        A.CRASH_AT = None
        return plan

    def recover_with(self, **actions):
        with mock.patch.object(A, '_crashpoint', hook(**actions)):
            return A.recover(self.root)

    def assertConflictKept(self, path, external, restaurados, plan):
        self.assertEqual(A._read(path), external)                               # bytes externos intactos
        self.assertFalse(os.path.exists(path + A.RESTORE_SUFFIX))              # nem tentou restaurar
        c = A.read_journal(self.paths)                                          # journal permanece
        self.assertEqual(c['fase'], 'CONFLICT')
        self.assertEqual(c['conflito']['arquivo'], self.paths.rel(path))
        self.assertEqual(c['conflito']['observado'], A._sha(external))
        self.assertEqual(c['conflito']['restaurados'], restaurados)
        i = list(self.paths.official()).index(path)
        self.assertEqual(c['arquivos'][i]['antes'], plan.before_hashes[path])  # BEFORE e AFTER registrados
        self.assertEqual(c['arquivos'][i]['depois'], plan.after_hashes[path])
        for p in self.paths.official():
            self.assertTrue(os.path.exists(p + A.BAK_SUFFIX), p)               # backups permanecem
        with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):
            A.load(self.root)                                                   # execução normal recusa
        snap = snapshot(self.paths)
        with self.assertRaisesRegex(A.ConflictAbort, 'estado desconhecido'):
            A.recover(self.root)                                                # novo recover continua recusando
        self.assertEqual({k: v for k, v in snapshot(self.paths).items() if k != self.paths.journal},
                         {k: v for k, v in snap.items() if k != self.paths.journal})

    def test_ataque_codex_arestas_alterado_entre_restore_1_e_restore_2(self):
        plan = self.crash_apply('replace_3')
        self.assertEqual(self.current_sha(), plan.after_hashes)
        with self.assertRaises(A.ConflictAbort):
            self.recover_with(restore_1=lambda: write(self.paths.arestas, self.EXT))
        self.assertEqual(sha(self.paths.nos), plan.before_hashes[self.paths.nos])      # restore_1 feito
        self.assertEqual(sha(self.paths.xlsx), plan.after_hashes[self.paths.xlsx])     # restore_3 não aconteceu
        self.assertConflictKept(self.paths.arestas, self.EXT, [self.paths.rel(self.paths.nos)], plan)

    def test_xlsx_alterado_entre_restore_2_e_restore_3(self):
        plan = self.crash_apply('replace_3')
        ext = self.before[self.paths.xlsx] + b'EXTERNO'
        with self.assertRaises(A.ConflictAbort):
            self.recover_with(restore_2=lambda: write(self.paths.xlsx, ext))
        self.assertEqual(sha(self.paths.nos), plan.before_hashes[self.paths.nos])
        self.assertEqual(sha(self.paths.arestas), plan.before_hashes[self.paths.arestas])
        self.assertConflictKept(self.paths.xlsx, ext,
                                [self.paths.rel(self.paths.nos), self.paths.rel(self.paths.arestas)], plan)

    def test_rollback_de_excecao_tambem_protegido(self):
        # mesmo caminho de restauração no rollback de exceção tratada (não só no --recover)
        plan = self.plan_l0()
        with mock.patch.object(A, '_crashpoint', hook(replace_2=RuntimeError,
                                                      restore_1=lambda: write(self.paths.arestas, self.EXT))):
            with self.assertRaises(A.ConflictAbort):
                A.commit_plan(plan)
        self.assertConflictKept(self.paths.arestas, self.EXT, [self.paths.rel(self.paths.nos)], plan)

    def test_A_before_nao_e_reescrito_B_after_e_restaurado(self):
        plan = self.crash_apply('replace_1')                   # nos AFTER; arestas e XLSX BEFORE
        real = os.replace
        targets = []

        def spy(a, b):
            targets.append(os.path.abspath(b))
            return real(a, b)

        with mock.patch.object(A.os, 'replace', spy):
            self.assertIn('revertida', A.recover(self.root))
        officials = [t for t in targets if t in map(os.path.abspath, self.paths.official())]
        self.assertEqual(officials, [os.path.abspath(self.paths.nos)])   # só o AFTER foi restaurado
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertEqual(self.paths.residues(), [])

    def test_D_unknown_antes_do_recovery_recusa_sem_restaurar_nada(self):
        plan = self.crash_apply('replace_2')
        write(self.paths.arestas, self.EXT)
        with self.assertRaises(A.ConflictAbort):
            A.recover(self.root)
        self.assertEqual(sha(self.paths.nos), plan.after_hashes[self.paths.nos])   # nada restaurado
        self.assertConflictKept(self.paths.arestas, self.EXT, [], plan)

    def test_E_alterado_e_devolvido_ao_after_antes_da_conferencia(self):
        self.crash_apply('replace_3')
        after_bytes = A._read(self.paths.arestas)

        def touch_and_restore():
            write(self.paths.arestas, self.EXT)
            write(self.paths.arestas, after_bytes)

        self.assertIn('revertida', self.recover_with(restore_1=touch_and_restore))
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertEqual(self.paths.residues(), [])

    def test_F_crash_apos_restore_1_e_unknown_no_seguinte(self):
        plan = self.crash_apply('replace_3')
        A.CRASH_AT = ('restore_1', A.SimulatedCrash)
        with self.assertRaises(A.SimulatedCrash):
            A.recover(self.root)
        A.CRASH_AT = None
        self.assertEqual(A.read_journal(self.paths)['fase'], 'PREPARED')
        write(self.paths.arestas, self.EXT)
        with self.assertRaises(A.ConflictAbort):
            A.recover(self.root)
        self.assertConflictKept(self.paths.arestas, self.EXT, [], plan)


class C14ZeroTrocas(unittest.TestCase):
    """PREPARED + 0 trocas: ROLLED_BACK durável antes de qualquer limpeza."""

    def setUp(self):
        self.hashes = official_hashes()

    def tearDown(self):
        A.CRASH_AT = None
        assert official_hashes() == self.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def test_excecao_antes_da_primeira_troca_com_crash_na_limpeza(self):
        for point in ('rolled_back', 'limpeza_bak_1', 'limpeza_bak_2', 'limpeza_bak_3', 'limpeza_tmp',
                      'limpeza_journal'):
            with self.subTest(point=point):
                root = make_copy()
                paths = A.Paths(root)
                before = {p: sha(p) for p in paths.official()}
                try:
                    plan = A.prepare(A.load(root), 'L0_CANARIO')
                    with mock.patch.object(A, '_crashpoint', hook(preparado=RuntimeError,
                                                                  **{point: A.SimulatedCrash})):
                        with self.assertRaises(A.SimulatedCrash):
                            A.commit_plan(plan)
                    self.assertEqual(A.read_journal(paths)['fase'], 'ROLLED_BACK')   # durável antes de limpar
                    self.assertEqual({p: sha(p) for p in paths.official()}, before)
                    if point.startswith('limpeza_bak_'):
                        n = int(point[-1])
                        self.assertFalse(any(os.path.exists(p + A.BAK_SUFFIX) for p in paths.official()[:n]))
                    msg = A.recover(root)                                           # não exige backup removido
                    self.assertIn('ROLLED_BACK', msg)
                    self.assertEqual({p: sha(p) for p in paths.official()}, before)
                    self.assertEqual(paths.residues(), [])
                finally:
                    shutil.rmtree(root, ignore_errors=True)

    def test_excecao_antes_da_primeira_troca_sem_crash(self):
        root = make_copy()
        paths = A.Paths(root)
        try:
            before = {p: sha(p) for p in paths.official()}
            plan = A.prepare(A.load(root), 'L0_CANARIO')
            seen = []
            real_mark = A._mark

            def spy(p, content, fase, **kw):
                seen.append((fase, all(os.path.exists(x + A.BAK_SUFFIX) for x in paths.official())))
                return real_mark(p, content, fase, **kw)

            with mock.patch.object(A, '_mark', spy), mock.patch.object(A, '_crashpoint', hook(preparado=RuntimeError)):
                with self.assertRaises(RuntimeError):
                    A.commit_plan(plan)
            self.assertIn(('ROLLED_BACK', True), seen)          # gravado com todos os backups ainda presentes
            self.assertEqual({p: sha(p) for p in paths.official()}, before)
            self.assertEqual(paths.residues(), [])
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_zero_trocas_com_unknown_e_conflito_preservado(self):
        root = make_copy()
        paths = A.Paths(root)
        try:
            before = {p: A._read(p) for p in paths.official()}
            plan = A.prepare(A.load(root), 'L0_CANARIO')
            ext = b'arestas externo\r\n'

            def sabotage():
                write(paths.arestas, ext)
                raise RuntimeError('falha antes da primeira troca')

            with mock.patch.object(A, '_crashpoint', hook(preparado=sabotage)):
                with self.assertRaises(A.ConflictAbort):
                    A.commit_plan(plan)
            c = A.read_journal(paths)
            self.assertEqual(c['fase'], 'CONFLICT')                       # nunca ROLLED_BACK
            self.assertEqual(c['substituidos'], [])
            self.assertEqual(A._read(paths.arestas), ext)                 # UNKNOWN não sobrescrito
            self.assertEqual(A._read(paths.nos), before[paths.nos])
            for p in paths.official():
                self.assertTrue(os.path.exists(p + A.BAK_SUFFIX))         # nada limpo
                self.assertTrue(os.path.exists(p + A.TMP_SUFFIX))
            with self.assertRaises(A.ConflictAbort):
                A.recover(root)
            self.assertEqual(A._read(paths.arestas), ext)
        finally:
            shutil.rmtree(root, ignore_errors=True)


class C14LockInvalido(CopyCase):
    VALID = {'pid': 1, 'token': 'c' * 32, 'operacao': 'apply', 'criado': '2026-09-29T10:00:00'}

    def refused(self, raw, with_journal=False):
        if with_journal:
            A.CRASH_AT = ('replace_1', A.SimulatedCrash)
            with self.assertRaises(A.SimulatedCrash):
                A.commit_plan(self.plan_l0())
            A.CRASH_AT = None
        write(self.paths.lock, raw)
        snap = snapshot(self.paths)
        with self.assertRaisesRegex(A.AbortLote, 'lock inválido'):
            A.recover(self.root)
        rc, out = run_cli('--raiz', self.root, '--recover')
        self.assertEqual(rc, 4, out)
        self.assertEqual(snapshot(self.paths), snap)              # nenhuma escrita, lock preservado
        with self.assertRaisesRegex(A.AbortLote, 'transação pendente'):
            A.load(self.root)
        return snap

    def test_01_lock_vazio_sem_journal(self):
        self.refused(b'')
        self.assertEqual(self.current_sha(), self.before_sha)

    def test_02_lock_vazio_com_journal_valido(self):
        self.refused(b'', with_journal=True)

    def test_03_lock_json_invalido(self):
        self.refused(b'{INVALID')
        os.remove(self.paths.lock)
        self.refused(b'{INVALID', with_journal=True)

    def test_04_json_valido_schema_invalido(self):
        for label, meta in (('sem criado', {k: v for k, v in self.VALID.items() if k != 'criado'}),
                            ('campo extra', dict(self.VALID, extra=1)),
                            ('pid texto', dict(self.VALID, pid='1')),
                            ('pid zero', dict(self.VALID, pid=0)),
                            ('pid booleano', dict(self.VALID, pid=True)),
                            ('criado invalido', dict(self.VALID, criado='ontem')),
                            ('lista', [1, 2])):
            with self.subTest(label):
                self.refused(json.dumps(meta).encode())

    def test_05_token_invalido(self):
        for token in ('xyz', 'C' * 32, 'c' * 31, 1234):
            with self.subTest(token=token):
                self.refused(json.dumps(dict(self.VALID, token=token)).encode())

    def test_06_operacao_invalida(self):
        for op in ('hack', 'teste', '', None):
            with self.subTest(op=op):
                self.refused(json.dumps(dict(self.VALID, operacao=op)).encode())

    def test_07_lock_valido_com_so_ocupado_e_processo_vivo(self):
        h = A.acquire_lock(self.paths, 'apply')
        try:
            snap = snapshot(self.paths)
            with self.assertRaisesRegex(A.AbortLote, 'processo vivo'):
                A.recover(self.root)
            self.assertEqual(snapshot(self.paths), snap)
        finally:
            A.release_lock(h)

    def test_08_lock_valido_orfao_com_journal_e_assumido(self):
        A.CRASH_AT = ('replace_1', A.SimulatedCrash)
        with self.assertRaises(A.SimulatedCrash):
            A.commit_plan(self.plan_l0())
        A.CRASH_AT = None
        self.assertIsInstance(A.read_lock_meta(self.paths), dict)
        self.assertIn('revertida', A.recover(self.root))
        self.assertEqual(self.current_sha(), self.before_sha)
        self.assertEqual(self.paths.residues(), [])

    def test_09_lock_valido_orfao_sem_journal_nao_e_apagado(self):
        raw = json.dumps(self.VALID).encode()
        write(self.paths.lock, raw)
        with self.assertRaisesRegex(A.AbortLote, 'inconsistente'):
            A.recover(self.root)
        self.assertEqual(A._read(self.paths.lock), raw)

    def test_10_sem_lock_a_aplicacao_normal_funciona(self):
        self.assertFalse(os.path.exists(self.paths.lock))
        plan = self.plan_l0()
        A.commit_plan(plan)
        self.assertEqual(self.current_sha(), plan.after_hashes)
        self.assertFalse(os.path.exists(self.paths.lock))
        self.assertEqual(self.paths.residues(), [])

    def test_aquisicao_por_aplicacao_tambem_recusa_lock_invalido(self):
        plan = self.plan_l0()
        for raw in (b'', b'{INVALID'):
            with self.subTest(raw=raw):
                write(self.paths.lock, raw)
                with self.assertRaisesRegex(A.AbortLote, 'lock inválido'):
                    A.commit_plan(plan)
                self.assertEqual(A._read(self.paths.lock), raw)
                self.assertEqual(self.current_sha(), self.before_sha)
        os.remove(self.paths.lock)


# ===========================================================================
# C.2.1 — fixture PRE-L0 × estado oficial vigente
# ===========================================================================
class FixturePreL0(unittest.TestCase):
    """A fixture de transformação é PRE-L0 e não é contaminada pela working tree."""

    def test_fixture_tem_os_hashes_pre_l0(self):
        root = make_copy()
        try:
            for rel, expected in PRE.PRE_L0_SHA256.items():
                self.assertEqual(sha(os.path.join(root, *rel.split('/'))), expected, rel)
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_fixture_adulterada_e_recusada(self):
        root = make_copy()
        try:
            write(os.path.join(root, 'assets', 'base_espacial', 'nos.csv'), b'adulterado')
            with self.assertRaisesRegex(AssertionError, 'fixture PRE-L0'):
                PRE.verify(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_working_tree_nao_contamina_a_fixture(self):
        # A base oficial pode estar em qualquer estado pós-lote; a fixture continua PRE-L0.
        official = official_hashes()
        root = make_copy()
        try:
            ld = A.load(root)
            man = A.load_manifest()
            self.assertEqual(set(A.lot_states(ld.src, man).values()), {'PENDENTE'})
            self.assertEqual(sum(r['acao'] == audit.ACTION_MOVE_SEGMENT for r in ld.rows.values()), 244)
            for pid, conf in A.GABARITOS_L0.items():
                self.assertEqual(ld.rows[pid]['classificacao'], 'M2_ALTA_CONFIANCA', pid)
            # Conteúdo, não caminho: com lote aplicado (e, desde o M3.2.3B, com a
            # base operacional pós-M2 + campanhas), os TRÊS oficiais diferem da
            # fixture. O estado dos lotes da working tree não é mais consultado:
            # ela deixou de ser um estado do M2 (lot_states recusaria).
            pre = {os.path.basename(k): v for k, v in PRE.PRE_L0_SHA256.items()}
            if content_hashes(OFFICIAL) != pre:
                off, fix = content_hashes(OFFICIAL), content_hashes(ld.paths)
                self.assertEqual(set(off), set(fix))
                self.assertEqual({k for k in off if off[k] != fix[k]},
                                 {'nos.csv', 'arestas.csv', 'ExpoGo_Grafo.xlsx'})
                self.assertEqual(fix, {os.path.basename(k): v for k, v in PRE.PRE_L0_SHA256.items()})
        finally:
            shutil.rmtree(root, ignore_errors=True)
        self.assertEqual(official_hashes(), official)

    def test_pre_l0_mais_l0_da_os_11_gabaritos(self):
        root = make_copy()
        try:
            plan = A.prepare(A.load(root), 'L0_CANARIO')
            A.commit_plan(plan)
            ld = A.load(root)
            before = A.load(PRE.template())
            changed_nodes = [p for p in ld.src.nodes if ld.src.nodes[p] != before.src.nodes[p]]
            e0 = {e['id']: e for e in before.src.edges}
            changed_edges = [e['id'] for e in ld.src.edges if e != e0[e['id']]]
            self.assertEqual(sorted(changed_nodes), sorted(A.GABARITOS_L0))
            self.assertEqual(len(changed_edges), 22)
            for pid, conf in A.GABARITOS_L0.items():
                self.assertEqual(ld.rows[pid]['classificacao'], 'COERENTE', pid)
                self.assertEqual(tuple(ld.rows[pid]['trecho_atual'].split(' -> ')), conf, pid)
        finally:
            shutil.rmtree(root, ignore_errors=True)


class EstadoOficialVigente(unittest.TestCase):
    """CHECKPOINT HISTÓRICO PÓS-M2 — a campanha M2 encerrou no L3.
    Estado: L0, L1, L2 e L3 aplicados; restam só os 4 retidos (4 M2).

    Desde o M3.2.3B a base OPERACIONAL (working tree) é pós-M2 + campanhas
    geométricas (tool/geometry_campaign), então esta classe não lê mais a
    working tree: prova o estado pós-M2 sobre a fixture materializada do commit
    pós-L3 (pos_m2_fixture), independente do working tree e sem depender de
    nenhum revert do M3. A integridade operacional atual (pós-M2 + M3 =
    working tree) é provada na suíte da campanha."""

    APLICADOS = ('L0_CANARIO', 'L1_RUAS', 'L2_AVENIDAS_C_M', 'L3_AVENIDAS_N_R')
    # SHA-256 dos artefatos do M2 no estado pós-L3 (checkpoint histórico).
    SHA256_OFICIAL = {
        'nos.csv': '8fe5da2284fde3ee09eeeae68f5de6e5252e22fd7f3579b98079f613c7951135',
        'arestas.csv': '10096e7c746a22fd983cd82d7675641a585795c1e65798fd8a27ef6588f22739',
        'ExpoGo_Grafo.xlsx': 'ccf696fdd4f7ffb41db051d179ab736325000fd9dbed56be431105894d36e3f2',
    }

    @classmethod
    def setUpClass(cls):
        cls.hashes = official_hashes()
        cls.root = POS.make_copy()
        cls.paths = A.Paths(cls.root)
        cls.ld = A.load(cls.root)
        cls.man = A.load_manifest()

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.root, ignore_errors=True)
        assert official_hashes() == cls.hashes, 'BASE OFICIAL ALTERADA POR TESTE'

    def test_fixture_pos_m2_e_independente_da_working_tree(self):
        self.assertEqual({k.rsplit('/', 1)[1]: v for k, v in POS.POS_M2_SHA256.items()}, self.SHA256_OFICIAL)
        self.assertNotEqual(os.path.abspath(self.root), os.path.abspath(sources.PROJECT_ROOT))

    def test_working_tree_sem_residuo_de_transacao_m2(self):
        # Integridade operacional mínima que continua sendo do M2: nenhuma
        # transação do apply_m2 pendente na base que o app consome.
        self.assertEqual(OFFICIAL.residues(), [])

    def test_lotes_e_contagens_vigentes(self):
        states = A.lot_states(self.ld.src, self.man)
        self.assertEqual(states, {n: ('APLICADO' if n in self.APLICADOS else 'PENDENTE') for n in A.LOT_ORDER})
        A.check_membership(self.ld, self.man, states)        # aplicados conferidos pela estrutura real
        from collections import Counter
        c = Counter(r['classificacao'] for r in self.ld.rows.values())
        a = Counter(r['acao'] for r in self.ld.rows.values())
        self.assertEqual((c['M2_ALTA_CONFIANCA'], a['MOVE_SEGMENT_CANDIDATE'], c['COERENTE'],
                          c['COERENTE_CRUZAMENTO']), (4, 4, 810, 8))
        self.assertEqual(self.ld.paths.residues(), [])

    def test_gabaritos_l0_no_trecho_confirmado(self):
        for pid, conf in A.GABARITOS_L0.items():
            r = self.ld.rows[pid]
            with self.subTest(pid=pid):
                self.assertEqual(r['classificacao'], 'COERENTE')
                self.assertEqual(r['acao'], audit.ACTION_NONE)
                self.assertEqual(tuple(r['trecho_atual'].split(' -> ')), conf)
                self.assertEqual(tuple(r['trecho_proposto'].split(' -> ')), conf)

    def test_invariantes_campos_imutaveis_e_fotografia(self):
        src = self.ld.src
        self.assertEqual((len(src.nodes), len(src.edges)), (1099, 2127))
        self.assertEqual(A.immutable_fingerprint(src, self.man), self.man['fingerprint_campos_imutaveis'])
        div = A.divergences(A._parse_csv_bytes(self.ld.raw[self.ld.paths.nos]),
                            A._parse_csv_bytes(self.ld.raw[self.ld.paths.arestas]),
                            A.xlsx_tables(self.ld.raw[self.ld.paths.xlsx]))
        self.assertEqual(A.divergence_digest(div), self.man['divergencias_csv_xlsx']['sha256'])

    def test_artefatos_oficiais_tem_o_sha_do_checkpoint(self):
        self.assertEqual(content_hashes(self.paths), self.SHA256_OFICIAL)

    def test_base_oficial_e_fixture_pre_l0_mais_os_lotes_aplicados(self):
        # O pós-M2 é o PRE-L0 auditado + os lotes aplicados: CSVs byte a byte;
        # XLSX pelo contrato estrutural (entradas, ordem, conteúdo descompactado,
        # metadados) — o container ZIP recomprimido pode variar com o zlib do runtime.
        root = make_copy()
        try:
            for lote in self.APLICADOS:
                A.commit_plan(A.prepare(A.load(root), lote))
            fix = A.Paths(root)
            self.assertEqual(sha(fix.nos), sha(self.paths.nos))
            self.assertEqual(sha(fix.arestas), sha(self.paths.arestas))
            self.assertEqual(xlsx_differences(A._read(self.paths.xlsx), A._read(fix.xlsx)), [])
        finally:
            shutil.rmtree(root, ignore_errors=True)

    def test_reaplicar_lote_aplicado_e_recusado_sem_escrita(self):
        before, fixture = official_hashes(), {p: sha(p) for p in self.paths.official()}
        for lote in self.APLICADOS:
            rc, out = run_cli('--lote', lote, '--raiz', self.root)  # dry-run: nunca --apply aqui
            self.assertEqual(rc, 3, out)
            self.assertIn('já aplicado', out)
        self.assertEqual({p: sha(p) for p in self.paths.official()}, fixture)
        self.assertEqual(official_hashes(), before)



# ===========================================================================
# C.2.2 — contrato do XLSX, comparação por conteúdo, fixture independente do checkout
# ===========================================================================
def _rezip(data: bytes, transform=None, order=None, extra=None, drop=None, level=None) -> bytes:
    """Reempacota um XLSX em memória com a variação pedida (nada é gravado em disco)."""
    zin = zipfile.ZipFile(io.BytesIO(data))
    infos = zin.infolist()
    if order:
        infos = order(infos)
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w') as z:
        for info in infos:
            if drop and info.filename == drop:
                continue
            payload = zin.read(info.filename)
            if transform:
                payload = transform(info.filename, payload)
            kw = {'compress_type': info.compress_type}
            if level is not None:
                kw['compresslevel'] = level
            z.writestr(info, payload, **kw)
        if extra:
            z.writestr(extra, b'<extra/>')
    return out.getvalue()


class ContratoXlsx(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = A._read(os.path.join(PRE.template(), 'docs', 'base_espacial', 'ExpoGo_Grafo.xlsx'))
        cls.sheet = A._sheet_paths(zipfile.ZipFile(io.BytesIO(cls.data)))['NOS']

    def test_A_mesmo_conteudo_com_compressao_diferente_passa(self):
        for level in (1, 9):
            other = _rezip(self.data, level=level)
            self.assertNotEqual(hashlib.sha256(other).hexdigest(), hashlib.sha256(self.data).hexdigest())
            self.assertEqual(xlsx_differences(self.data, other), [], level)

    def test_B_xml_interno_alterado_falha(self):
        other = _rezip(self.data, transform=lambda n, b: b.replace(b'930', b'931', 1) if n == self.sheet else b)
        self.assertEqual(xlsx_differences(self.data, other), ['conteúdo descompactado difere: %s' % self.sheet]
                         + ['metadado %s difere em %s' % (m, self.sheet) for m in ('CRC',)])

    def test_C_entrada_extra_falha(self):
        diffs = xlsx_differences(self.data, _rezip(self.data, extra='xl/extra.xml'))
        self.assertTrue(any(d.startswith('membro extra') for d in diffs), diffs)

    def test_D_entrada_ausente_falha(self):
        diffs = xlsx_differences(self.data, _rezip(self.data, drop='docProps/app.xml'))
        self.assertTrue(any(d.startswith('membro ausente') for d in diffs), diffs)

    def test_E_ordem_diferente_falha(self):
        diffs = xlsx_differences(self.data, _rezip(self.data, order=lambda i: list(reversed(i))))
        self.assertEqual(diffs, ['ordem das entradas difere'])

    def test_metadado_relevante_alterado_falha(self):
        def older(infos):
            for i in infos:
                if i.filename == self.sheet:
                    i.date_time = (2000, 1, 1, 0, 0, 0)
            return infos
        diffs = xlsx_differences(self.data, _rezip(self.data, order=older))
        self.assertEqual(diffs, ['metadado date_time difere em %s' % self.sheet])


class ComparacaoPorConteudo(unittest.TestCase):
    def test_raizes_diferentes_com_mesmo_conteudo_sao_iguais(self):
        a, b = make_copy(), make_copy()
        try:
            self.assertNotEqual(a, b)
            pa, pb = A.Paths(a), A.Paths(b)
            # o assert antigo (chaves absolutas) veria diferença onde não há
            self.assertNotEqual({p: sha(p) for p in pa.official()}, {p: sha(p) for p in pb.official()})
            self.assertEqual(content_hashes(pa), content_hashes(pb))
        finally:
            shutil.rmtree(a, ignore_errors=True)
            shutil.rmtree(b, ignore_errors=True)

    def test_conteudo_diferente_e_detectado_pelo_arquivo(self):
        a, b = make_copy(), make_copy()
        try:
            write(A.Paths(b).arestas, A._read(A.Paths(b).arestas) + b'x')
            ca, cb = content_hashes(A.Paths(a)), content_hashes(A.Paths(b))
            self.assertEqual({k for k in ca if ca[k] != cb[k]}, {'arestas.csv'})
        finally:
            shutil.rmtree(a, ignore_errors=True)
            shutil.rmtree(b, ignore_errors=True)


class FixtureIndependenteDoCheckout(unittest.TestCase):
    def test_autocrlf_externo_true_false_input(self):
        for value in ('true', 'false', 'input'):
            with self.subTest(core_autocrlf=value):
                env = dict(os.environ, GIT_CONFIG_COUNT='1', GIT_CONFIG_KEY_0='core.autocrlf',
                           GIT_CONFIG_VALUE_0=value)
                seen = subprocess.run(['git', 'config', 'core.autocrlf'], capture_output=True, text=True,
                                      env=env).stdout.strip()
                self.assertEqual(seen, value)                     # o ambiente simulado vale
                root = tempfile.mkdtemp(prefix='expogo_pre_l0_cfg_')
                try:
                    shutil.rmtree(root)
                    os.makedirs(root)
                    PRE.materialize(root, env=env)                # verify() interno: hashes PRE-L0
                    self.assertEqual(content_hashes(A.Paths(root)),
                                     {os.path.basename(k): v for k, v in PRE.PRE_L0_SHA256.items()})
                finally:
                    shutil.rmtree(root, ignore_errors=True)

    def test_commit_indisponivel_falha_fechado(self):
        root = tempfile.mkdtemp(prefix='expogo_pre_l0_missing_')
        try:
            with mock.patch.object(PRE, 'PRE_L0_COMMIT', 'f' * 40):
                with self.assertRaisesRegex(AssertionError, 'indisponível'):
                    PRE.materialize(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)


if __name__ == '__main__':
    unittest.main()
