"""Aplicador controlado dos M2_ALTA_CONFIANCA — dry-run por padrão.

Uso (a partir da raiz do projeto):

    python tool/approach_audit/apply_m2.py --estado                 # estado dos lotes
    python tool/approach_audit/apply_m2.py --lote L0_CANARIO        # preview (não escreve)
    python tool/approach_audit/apply_m2.py --lote L0_CANARIO --apply   # escreve (só com autorização)
    python tool/approach_audit/apply_m2.py --recover                # recupera transação interrompida

Separação deliberada (ver README.md):
- ``rule.decide`` continua sendo a ÚNICA decisão de trecho. Este módulo não tem
  regra geométrica própria: recebe o trecho proposto e só muda a REPRESENTAÇÃO
  do ponto (uma coordenada e as duas arestas ACESSO), reproduzindo o gerador
  histórico (mesma fração ``pos_fileira``/0,5, mesmo arredondamento).
- ``audit.py`` continua somente leitura; aqui ele só é consultado.

Fail-closed: qualquer divergência aborta o lote inteiro antes de qualquer
escrita. Os lotes e os valores antes/depois de cada ponto ficam versionados em
``lotes_m2.json`` (manifesto revisável); a ferramenta recalcula tudo e exige
igualdade com o manifesto. O pertencimento de cada ponto ao lote é recalculado
a partir da base (nunca lido do manifesto). Não existe opção para aplicar todos
os lotes de uma vez.

Escrita TRANSACIONAL, não atômica: os três arquivos são trocados um a um. Um
journal durável (``.m2transaction.json``) registra os hashes antes/depois e a
fase (PREPARED/COMMITTED). Exceção tratada -> rollback imediato ao estado
anterior. Interrupção do processo (crash) -> a próxima execução recusa e
``--recover`` restaura deterministicamente o estado anterior (PREPARED) ou
conclui a limpeza (COMMITTED). Estado misto nunca é aceito como base.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import os
import re
import sys
import time
import uuid
import zipfile
from dataclasses import dataclass, field
from datetime import datetime
from decimal import Decimal
from xml.sax.saxutils import escape

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl  # noqa: E402

import audit  # noqa: E402
import rule  # noqa: E402
import sources  # noqa: E402

TOOL_DIR = os.path.dirname(os.path.abspath(__file__))
MANIFEST_FILE = os.path.join(TOOL_DIR, 'lotes_m2.json')

LOT_ORDER = ('L0_CANARIO', 'L1_RUAS', 'L2_AVENIDAS_C_M', 'L3_AVENIDAS_N_R')
RETIDOS_KEY = 'RETIDOS'
TOTAL_CANDIDATOS = 244

# Gabaritos humanos M2 (conferidos na planta pelo responsável): trecho confirmado.
GABARITOS_L0 = {
    'P|PA0001': ('Avenida P', 'Avenida Q'), 'P|PA0003': ('Avenida Q', 'Avenida R'),
    'P|PA0280': ('Avenida H', 'Avenida I'), 'P|PA0394': ('Rua 10', 'Rua 9'),
    'P|PA0445': ('Avenida E', 'Avenida F'), 'P|PA0468': ('Avenida E', 'Avenida F'),
    'P|PA0501': ('Rua 11', 'Rua 10'), 'P|PA0517': ('Avenida P', 'Avenida Q'),
    'P|PA0591': ('Rua 9', 'Rua 8'), 'P|PA0621': ('Avenida P', 'Avenida Q'),
    'P|PA0854': ('Rua 11', 'Rua 10'),
}

# Nunca aplicáveis automaticamente (Etapa C.0). Decisão humana pendente.
RETIDOS = {
    'P|PA0029': 'topologia atual com uma aresta; a correção exigiria criar aresta',
    'P|PA0790': 'topologia atual com uma aresta; a correção exigiria criar aresta',
    'P|PA0391': 'quarteirão cobre dois trechos; trecho interno sem confirmação suficiente',
    'P|PA0309': 'dados cadastrais incompletos; evidência insuficiente para aplicação automática',
}

NOS_COLS = ['id', 'tipo', 'rotulo', 'x', 'y', 'rua', 'avenida', 'id_expositor', 'lado', 'modelo_wc', 'zona']
ARESTAS_COLS = ['id', 'origem', 'destino', 'peso', 'tipo', 'via', 'sentido']
XLSX_NOS_HEADER = ('ID', 'Tipo', 'Rótulo', 'X', 'Y', 'Rua', 'Avenida', 'ID Expositor', 'Lado', 'Modelo WC', 'Zona')
XLSX_ARESTAS_HEADER = ('ID', 'Origem', 'Destino', 'Peso', 'Tipo', 'Via', 'Sentido')
XLSX_COL = {('NOS', 'x'): 'D', ('NOS', 'y'): 'E', ('ARESTAS', 'destino'): 'C', ('ARESTAS', 'peso'): 'D'}
NUMERIC = {('NOS', 'x'), ('NOS', 'y'), ('ARESTAS', 'peso')}

TMP_SUFFIX = '.m2tmp'
BAK_SUFFIX = '.m2bak'
RESTORE_SUFFIX = '.m2restore'
JOURNAL_NAME = '.m2transaction.json'
LOCK_NAME = '.m2lock'
JOURNAL_VERSION = 2
MASK = '<mutavel>'


class AbortLote(Exception):
    """Qualquer precondição violada: o lote inteiro é abortado, nada é escrito."""


def _abort(msg: str):
    raise AbortLote(msg)


class SimulatedCrash(BaseException):
    """Só para testes: simula a morte do processo (não é capturada pelo rollback)."""


# Ponto de falha injetável nos testes: (nome_do_ponto, ação). Ação: classe de
# exceção (lançada), 'EXIT' (morte real do processo, os._exit) ou 'PAUSE' (espera
# o arquivo "continuar" em $M2_PAUSE_DIR — usado nos testes de concorrência).
CRASH_AT = None


def _crashpoint(name: str) -> None:
    if not CRASH_AT or CRASH_AT[0] != name:
        return
    action = CRASH_AT[1]
    if action == 'EXIT':
        os._exit(97)
    if action == 'PAUSE':
        d = os.environ['M2_PAUSE_DIR']
        with open(os.path.join(d, 'pausado'), 'w') as f:
            f.write(name)
        deadline = time.time() + 300
        while not os.path.exists(os.path.join(d, 'continuar')):
            if time.time() > deadline:
                os._exit(98)
            time.sleep(0.05)
        return
    raise action('falha simulada em %s' % name)


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------------------
# Política numérica histórica (reproduzida, não melhorada)
# ---------------------------------------------------------------------------
def hround(v: float) -> float:
    """Arredondamento do gerador original: ``round(v, 1)`` do Python sobre o
    float binário (metade para o par quando o valor é exato: 2302.25 -> 2302.2)."""
    return round(v, 1)


def csv_num(v) -> str:
    """Formato da base para coordenada ao longo da via e peso ACESSO: '2434.2', '369.0'."""
    return str(float(v))


def xlsx_num(v) -> str:
    """Formato numérico do XLSX: inteiro sem ponto ('369'), senão forma curta ('26.2')."""
    f = float(v)
    return str(int(f)) if f.is_integer() else repr(f)


# ---------------------------------------------------------------------------
# Lotes
# ---------------------------------------------------------------------------
def lot_of(pid: str, via: str) -> str:
    """Critério de partição aprovado na C.0 (explícito e reproduzível)."""
    if pid in GABARITOS_L0:
        return 'L0_CANARIO'
    if pid in RETIDOS:
        return RETIDOS_KEY
    if via.startswith('Rua'):
        return 'L1_RUAS'
    return 'L2_AVENIDAS_C_M' if via.split()[1] <= 'M' else 'L3_AVENIDAS_N_R'


def load_manifest(path: str = MANIFEST_FILE) -> dict:
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def validate_manifest(man: dict) -> None:
    """Partição exata dos 244, L0 = gabaritos, retidos fora de qualquer lote."""
    lots = man.get('lotes', {})
    if tuple(man.get('ordem_lotes', ())) != LOT_ORDER or set(lots) != set(LOT_ORDER):
        _abort('manifesto: lotes/ordem diferentes de %s' % (LOT_ORDER,))
    ids = [p for name in LOT_ORDER for p in lots[name]['ids']]
    retidos = list(man.get('retidos', {}))
    everything = ids + retidos
    if len(everything) != len(set(everything)):
        dup = sorted({p for p in everything if everything.count(p) > 1})
        _abort('manifesto: ID repetido entre grupos: %s' % dup)
    if len(everything) != TOTAL_CANDIDATOS or man.get('total_candidatos') != TOTAL_CANDIDATOS:
        _abort('manifesto: %d candidatos, esperado %d' % (len(everything), TOTAL_CANDIDATOS))
    if set(retidos) != set(RETIDOS):
        _abort('manifesto: retidos %s != %s' % (sorted(retidos), sorted(RETIDOS)))
    leaked = set(ids) & set(RETIDOS)
    if leaked:
        _abort('manifesto: retido em lote aplicável: %s' % sorted(leaked))
    if set(lots['L0_CANARIO']['ids']) != set(GABARITOS_L0):
        _abort('manifesto: L0_CANARIO != 11 gabaritos humanos')
    pontos = man.get('pontos', {})
    if set(pontos) != set(ids):
        _abort('manifesto: registros antes/depois não cobrem exatamente os lotes aplicáveis')
    for name in LOT_ORDER:
        for pid in lots[name]['ids']:
            if lot_of(pid, pontos[pid]['via']) != name or pontos[pid]['lote'] != name:
                _abort('manifesto: %s não pertence ao %s pelo critério' % (pid, name))


# ---------------------------------------------------------------------------
# Carga
# ---------------------------------------------------------------------------
@dataclass
class Paths:
    raiz: str

    @property
    def assets(self):
        return os.path.join(self.raiz, 'assets', 'base_espacial')

    @property
    def docs(self):
        return os.path.join(self.raiz, 'docs', 'base_espacial')

    @property
    def nos(self):
        return os.path.join(self.assets, 'nos.csv')

    @property
    def arestas(self):
        return os.path.join(self.assets, 'arestas.csv')

    @property
    def xlsx(self):
        return os.path.join(self.docs, 'ExpoGo_Grafo.xlsx')

    def official(self):
        return (self.nos, self.arestas, self.xlsx)

    @property
    def journal(self):
        return os.path.join(self.assets, JOURNAL_NAME)

    @property
    def lock(self):
        return os.path.join(self.assets, LOCK_NAME)

    def rel(self, path: str) -> str:
        return os.path.relpath(path, self.raiz).replace(os.sep, '/')

    def residues(self) -> list:
        """Qualquer rastro de transação: journal, temporários, backups e o lock quando
        há dono registrado (vivo ou órfão). Lock vazio (liberado) não é resíduo."""
        cands = [self.journal, self.journal + '.tmp']
        cands += [p + s for p in self.official() for s in (TMP_SUFFIX, BAK_SUFFIX, RESTORE_SUFFIX)]
        out = [p for p in cands if os.path.exists(p)]
        if read_lock_meta(self) is not None:
            out.append(self.lock)
        return out


@dataclass
class Loaded:
    paths: Paths
    raw: dict                      # caminho -> bytes originais
    src: sources.Sources
    human: dict
    rows: dict                     # pa -> linha do audit


def _read(path):
    with open(path, 'rb') as f:
        return f.read()


def load(raiz: str = sources.PROJECT_ROOT) -> Loaded:
    paths = Paths(os.path.abspath(raiz))
    res = paths.residues()
    if res:
        _abort('transação pendente ou resíduo de escrita (%s) — execute --recover antes de qualquer lote'
               % ', '.join(paths.rel(p) for p in res))
    raw = {p: _read(p) for p in paths.official()}
    src = sources.load(paths.assets, paths.docs)
    human = audit.load_human()
    rows = {r['pa']: r for r in audit.run(src, human)}
    return Loaded(paths, raw, src, human, rows)


# ---------------------------------------------------------------------------
# Transformação de um ponto
# ---------------------------------------------------------------------------
@dataclass
class Transform:
    pid: str
    via: str
    eixo: str                      # 'x' (Rua) ou 'y' (Avenida)
    trecho_atual: tuple
    trecho_proposto: tuple
    fracao: float
    coord_antes: str
    coord_depois: str
    xy_antes: tuple
    xy_depois: tuple
    compartilhada: dict            # id, destino, peso_antes, peso_depois
    movida: dict                   # id, destino_antes, destino_depois, peso_antes, peso_depois

    def as_manifest(self) -> dict:
        c, m = self.compartilhada, self.movida
        return {
            'antes': {'coord': self.coord_antes,
                      'arestas': {c['id']: [c['destino'], c['peso_antes']], m['id']: [m['destino_antes'], m['peso_antes']]}},
            'depois': {'coord': self.coord_depois,
                       'arestas': {c['id']: [c['destino'], c['peso_depois']], m['id']: [m['destino_depois'], m['peso_depois']]}},
        }


def _incident(src: sources.Sources) -> dict:
    inc = {}
    for e in src.edges:
        inc.setdefault(e['origem'], []).append(e)
        if e['destino'] != e['origem']:
            inc.setdefault(e['destino'], []).append(e)
    return inc


def _corridor(src, a, b, via):
    return [e for e in src.edges if e['tipo'] == 'CORREDOR' and e['via'] == via and {e['origem'], e['destino']} == {a, b}]


def _representation(src, xy: tuple, axis: int, p0: str, p1: str, f: float):
    """Representação histórica do ponto no trecho p0–p1: coordenada ao longo da
    via ``hround(lo + (hi - lo) * f)`` (eixo fixo mantido) e pesos L1 com hround."""
    n0, n1 = src.xy(p0), src.xy(p1)
    along = hround(n0[axis] + (n1[axis] - n0[axis]) * f)
    new_xy = list(xy)
    new_xy[axis] = along
    new_xy = tuple(new_xy)
    w = {}
    for end in (p0, p1):
        ex, ey = src.xy(end)
        w[end] = hround(abs(ex - new_xy[0]) + abs(ey - new_xy[1]))
    return along, new_xy, w


def verify_applied_pa(src: sources.Sources, row: dict, inc: dict) -> None:
    """Confirma, SEM usar o manifesto, que um ponto de lote APLICADO está no
    trecho da regra com a representação histórica exata."""
    pid = row['pa']

    def fail(msg):
        _abort('%s (lote aplicado): %s' % (pid, msg))

    if row.get('classificacao') != 'COERENTE':
        fail('classe %s (esperado COERENTE)' % row.get('classificacao'))
    d = rule.decide(src, pid)
    via = d.via
    if d.structural_class != rule.S_LADO or len(d.proposed_crossing_ids) != 2:
        fail('regra não produziu trecho LADO')
    node = src.nodes.get(pid)
    if not node or node['tipo'] != 'APROXIMACAO' or (node['rua'] or node['avenida']) != via:
        fail('nó ausente ou via divergente')
    axis = 0 if via.startswith('Rua') else 1
    es = inc.get(pid, [])
    if len(es) != 2 or any(e['tipo'] != 'ACESSO' or e['origem'] != pid or e['via'] != via for e in es):
        fail('arestas fora do padrão')
    lo, hi = d.proposed_crossing_ids
    if {e['destino'] for e in es} != {lo, hi}:
        fail('arestas não ligam o trecho da regra')
    f = audit.historical_fraction(src, src.pontos[pid], via)
    _along, new_xy, w = _representation(src, src.xy(pid), axis, lo, hi, f)
    if node['xy'[axis]] != csv_num(new_xy[axis]):
        fail('coordenada %s != representação histórica %s' % (node['xy'[axis]], csv_num(new_xy[axis])))
    for e in es:
        if e['peso'] != csv_num(w[e['destino']]):
            fail('peso de %s != representação histórica' % e['id'])


def plan_pa(src: sources.Sources, row: dict, inc: dict | None = None) -> Transform:
    """Valida TODAS as precondições do ponto e calcula a nova representação.
    Qualquer falha levanta AbortLote (o chamador aborta o lote inteiro)."""
    pid = row['pa']

    def fail(msg):
        _abort('%s: %s' % (pid, msg))

    if pid in RETIDOS:
        fail('RETIDO — aplicação automática proibida (%s)' % RETIDOS[pid])
    if row.get('classificacao') != 'M2_ALTA_CONFIANCA':
        fail('classe %s (só M2_ALTA_CONFIANCA)' % row.get('classificacao'))
    if row.get('acao') != audit.ACTION_MOVE_SEGMENT:
        fail('ação %s (só %s)' % (row.get('acao'), audit.ACTION_MOVE_SEGMENT))
    inc = inc if inc is not None else _incident(src)
    node = src.nodes.get(pid)
    if not node or node['tipo'] != 'APROXIMACAO':
        fail('nó inexistente ou não APROXIMACAO')

    d = rule.decide(src, pid)          # a única decisão de trecho
    via = d.via
    if d.structural_class != rule.S_LADO or len(d.proposed_crossing_ids) != 2 or not d.anchor:
        fail('regra não produziu trecho LADO (%s)' % d.structural_class)
    if (node['rua'] or node['avenida']) != via or (node['rua'] and node['avenida']):
        fail('via do nó (%s/%s) diverge da via da regra %s' % (node['rua'], node['avenida'], via))
    axis = 0 if via.startswith('Rua') else 1
    eixo = 'xy'[axis]

    es = inc.get(pid, [])
    if len(es) != 2:
        fail('%d arestas (exigido: exatamente 2 ACESSO)' % len(es))
    for e in es:
        if e['tipo'] != 'ACESSO' or e['origem'] != pid or e['via'] != via:
            fail('aresta %s fora do padrão (tipo=%s origem=%s via=%s)' % (e['id'], e['tipo'], e['origem'], e['via']))
        end = src.nodes.get(e['destino'])
        if not end:
            fail('aresta %s aponta para endpoint inexistente %s' % (e['id'], e['destino']))
        if end['tipo'] != 'CRUZAMENTO':
            fail('aresta %s não termina em cruzamento' % e['id'])
    ends = [e['destino'] for e in es]
    if ends[0] == ends[1]:
        fail('as duas arestas vão ao mesmo cruzamento (padrão de cruzamento, não M2)')

    order = [cid for _c, _n, cid in src.crossings_on(via)]
    names = {cid: n for _c, n, cid in src.crossings_on(via)}

    def segment(a, b, label):
        if a not in order or b not in order:
            fail('%s: cruzamento fora da via %s' % (label, via))
        i, j = sorted((order.index(a), order.index(b)))
        if j - i != 1:
            fail('%s não é um trecho (cruzamentos não adjacentes)' % label)
        cw = _corridor(src, a, b, via)
        if len(cw) != 1:
            fail('%s sem CORREDOR único' % label)
        return order[i], order[j], Decimal(cw[0]['peso'])

    c0, c1, cw_cur = segment(ends[0], ends[1], 'trecho atual')
    lo, hi = d.proposed_crossing_ids
    if lo not in src.nodes or hi not in src.nodes:
        fail('trecho proposto com cruzamento inexistente')
    p0, p1, cw_new = segment(lo, hi, 'trecho proposto')
    shared = {c0, c1} & {p0, p1}
    if len(shared) != 1:
        fail('trecho proposto não é adjacente ao atual')
    shared_id = shared.pop()
    if shared_id != d.anchor:
        fail('cruzamento compartilhado %s != âncora %s' % (shared_id, d.anchor))

    x, y = src.xy(pid)
    xy = (x, y)
    (a0x, a0y), (a1x, a1y) = src.xy(c0), src.xy(c1)
    if xy[1 - axis] != (a0x, a0y)[1 - axis] or xy[1 - axis] != (a1x, a1y)[1 - axis]:
        fail('ponto fora do eixo da via')
    if not (a0x, a0y)[axis] < xy[axis] < (a1x, a1y)[axis]:
        fail('ponto fora do trecho atual')
    if sum(Decimal(e['peso']) for e in es) != cw_cur:
        fail('soma das ACESSO (%s) != CORREDOR atual (%s)' % (sum(Decimal(e['peso']) for e in es), cw_cur))

    f = audit.historical_fraction(src, src.pontos[pid], via)
    lo_c, hi_c = src.xy(c0)[axis], src.xy(c1)[axis]
    if hround(lo_c + (hi_c - lo_c) * f) != xy[axis]:
        fail('posição atual não reproduz a fração histórica %.4f' % f)

    n0, n1 = src.xy(p0), src.xy(p1)
    along, new_xy, w = _representation(src, xy, axis, p0, p1, f)
    if not n0[axis] < along < n1[axis]:
        fail('posição proposta fora do trecho proposto')
    crossing_xy = {src.xy(cid) for cid, n in src.nodes.items() if n['tipo'] == 'CRUZAMENTO'}
    if new_xy in crossing_xy:
        fail('posição proposta coincide com cruzamento')
    if min(w.values()) <= 0:
        fail('peso novo <= 0')
    if Decimal(csv_num(w[p0])) + Decimal(csv_num(w[p1])) != cw_new:
        fail('soma das novas ACESSO != CORREDOR proposto (%s)' % cw_new)

    far = ({p0, p1} - {shared_id}).pop()
    keep = [e for e in es if e['destino'] == shared_id]
    move = [e for e in es if e['destino'] != shared_id]
    if len(keep) != 1 or len(move) != 1:
        fail('arestas não se dividem em compartilhada + movida')
    if far in (pid, shared_id) or far == move[0]['destino']:
        fail('novo destino inválido (self-loop ou degenerado)')
    k, m = keep[0], move[0]
    return Transform(
        pid=pid, via=via, eixo=eixo, trecho_atual=(names[c0], names[c1]), trecho_proposto=(names[p0], names[p1]),
        fracao=f, coord_antes=node[eixo], coord_depois=csv_num(along), xy_antes=xy, xy_depois=new_xy,
        compartilhada=dict(id=k['id'], destino=shared_id, peso_antes=k['peso'], peso_depois=csv_num(w[shared_id])),
        movida=dict(id=m['id'], destino_antes=m['destino'], destino_depois=far, peso_antes=m['peso'],
                    peso_depois=csv_num(w[far])))


# ---------------------------------------------------------------------------
# Estado (precondição por lote, sem hash global rígido)
# ---------------------------------------------------------------------------
def _pa_state(src, pid, rec) -> str:
    node = src.nodes.get(pid)
    if not node:
        return 'DESCONHECIDO'
    eixo = rec['eixo']
    actual = {e['id']: [e['destino'], e['peso']] for e in src.edges if pid in (e['origem'], e['destino'])}
    for label in ('antes', 'depois'):
        want = rec[label]
        if node[eixo] == want['coord'] and actual == want['arestas']:
            return label.upper()
    return 'DESCONHECIDO'


def lot_states(src: sources.Sources, man: dict) -> dict:
    """PENDENTE (todos 'antes') / APLICADO (todos 'depois'); qualquer mistura aborta."""
    out = {}
    for name in LOT_ORDER:
        st = {_pa_state(src, pid, man['pontos'][pid]) for pid in man['lotes'][name]['ids']}
        if st == {'ANTES'}:
            out[name] = 'PENDENTE'
        elif st == {'DEPOIS'}:
            out[name] = 'APLICADO'
        else:
            _abort('lote %s em estado misto/desconhecido %s' % (name, sorted(st)))
    seen_pending = False
    for name in LOT_ORDER:
        if out[name] == 'PENDENTE':
            seen_pending = True
        elif seen_pending:
            _abort('lote %s aplicado depois de um lote anterior pendente' % name)
    return out


def target_edge_ids(man: dict) -> set:
    return {eid for rec in man['pontos'].values() for eid in rec['antes']['arestas']}


def real_target_edge_ids(src: sources.Sources, man: dict) -> set:
    """Arestas-alvo derivadas da BASE (incidentes aos pontos-alvo), conferidas
    com as declaradas no manifesto: o manifesto não escolhe o que é mascarado."""
    pts = set(man['pontos'])
    real = {e['id'] for e in src.edges if e['origem'] in pts or e['destino'] in pts}
    if real != target_edge_ids(man):
        _abort('arestas-alvo da base (%d) != declaradas no manifesto (%d)' % (len(real), len(target_edge_ids(man))))
    return real


def immutable_fingerprint(src: sources.Sources, man: dict) -> str:
    """SHA-256 de TODOS os registros da base, com só os campos mutáveis mascarados:
    - nó-alvo: a coordenada do eixo da própria via (x se ``rua``, y se ``avenida``);
    - aresta-alvo: ``destino`` e ``peso``.
    Todo o resto — inclusive ID, tipo, rótulo, rua, avenida, metadados dos nós-alvo
    e origem, tipo, via, sentido das arestas-alvo — entra no hash. O valor dos campos
    mutáveis é conferido à parte, contra antes/depois (manifesto) e a regra."""
    pts, eids = set(man['pontos']), real_target_edge_ids(src, man)
    nodes = []
    for i, n in src.nodes.items():
        vals = [n[c] for c in NOS_COLS]
        if i in pts:
            if bool(n['rua']) == bool(n['avenida']):
                _abort('%s: via do ponto-alvo ambígua (rua=%r, avenida=%r)' % (i, n['rua'], n['avenida']))
            vals[NOS_COLS.index('x' if n['rua'] else 'y')] = MASK
        nodes.append(vals)
    edges = []
    for e in src.edges:
        vals = [e[c] for c in ARESTAS_COLS]
        if e['id'] in eids:
            vals[ARESTAS_COLS.index('destino')] = MASK
            vals[ARESTAS_COLS.index('peso')] = MASK
        edges.append(vals)
    return _sha(json.dumps([sorted(nodes), sorted(edges)], ensure_ascii=False).encode('utf-8'))


def check_membership(ld: 'Loaded', man: dict, states: dict) -> None:
    """Pertencimento recalculado a partir da base: via real (regra/auditoria) ->
    ``lot_of``. O lote, a via e o eixo declarados no manifesto só são aceitos se
    coincidirem. Pontos de lotes APLICADOS são conferidos pela estrutura real."""
    inc = _incident(ld.src)
    for name in LOT_ORDER:
        for pid in man['lotes'][name]['ids']:
            row = ld.rows.get(pid)
            if not row or not row.get('via'):
                _abort('%s: ponto sem via real na base' % pid)
            real_via = row['via']
            real_lot = lot_of(pid, real_via)
            rec = man['pontos'][pid]
            real_eixo = 'x' if real_via.startswith('Rua') else 'y'
            if real_lot != name:
                _abort('%s: pertence estruturalmente a %s, não a %s (via real %s)' % (pid, real_lot, name, real_via))
            if rec['lote'] != real_lot or rec['via'] != real_via or rec['eixo'] != real_eixo:
                _abort('%s: manifesto declara lote/via/eixo %s/%s/%s, base diz %s/%s/%s' % (
                    pid, rec['lote'], rec['via'], rec['eixo'], real_lot, real_via, real_eixo))
            if states[name] == 'APLICADO':
                verify_applied_pa(ld.src, row, inc)
    for pid in man['retidos']:
        row = ld.rows.get(pid)
        if not row or lot_of(pid, row['via']) != RETIDOS_KEY:
            _abort('%s: retido ausente da base' % pid)


# ---------------------------------------------------------------------------
# CSV: edição restrita às linhas-alvo
# ---------------------------------------------------------------------------
def _ser(fields) -> str:
    buf = io.StringIO()
    csv.writer(buf, lineterminator='').writerow(fields)
    return buf.getvalue()


def _parse_csv_bytes(data: bytes) -> list[dict]:
    return list(csv.DictReader(io.StringIO(data.decode('utf-8-sig'), newline='')))


def rewrite_csv(data: bytes, cols: list, changes: dict) -> bytes:
    """changes: id -> {campo: (valor_antes, valor_depois)}. Só as linhas-alvo são
    reescritas; o resto do arquivo é mantido byte a byte."""
    if b'\r\n' not in data or data.count(b'\n') != data.count(b'\r\n') or data.count(b'\r') != data.count(b'\r\n'):
        _abort('CSV com terminador de linha misto')
    if not data.endswith(b'\r\n'):
        _abort('CSV sem CRLF final')
    lines = data[:-2].split(b'\r\n')
    header = next(csv.reader([lines[0].decode('utf-8-sig')]))
    if header != cols:
        _abort('CSV com cabeçalho inesperado: %s' % header)
    seen = set()
    for i in range(1, len(lines)):
        text = lines[i].decode('utf-8')
        key = text.split(',', 1)[0]
        if key not in changes:
            continue
        fields = next(csv.reader([text]))
        if _ser(fields) != text:
            _abort('CSV: linha %s não reproduz os próprios bytes (aspas/formato)' % key)
        if key in seen:
            _abort('CSV: ID repetido %s' % key)
        seen.add(key)
        for campo, (before, after) in changes[key].items():
            j = cols.index(campo)
            if fields[j] != before:
                _abort('CSV: %s.%s = %r, esperado %r' % (key, campo, fields[j], before))
            fields[j] = after
        lines[i] = _ser(fields).encode('utf-8')
    if seen != set(changes):
        _abort('CSV: IDs-alvo ausentes: %s' % sorted(set(changes) - seen))
    return b'\r\n'.join(lines) + b'\r\n'


# ---------------------------------------------------------------------------
# XLSX: edição restrita às células-alvo, por ID
# ---------------------------------------------------------------------------
def _sheet_paths(z: zipfile.ZipFile) -> dict:
    wb = z.read('xl/workbook.xml').decode('utf-8')
    rels = z.read('xl/_rels/workbook.xml.rels').decode('utf-8')
    target = {m.group(2): m.group(1) for m in re.finditer(r'<Relationship [^>]*Target="([^"]+)"[^>]*Id="([^"]+)"', rels)}
    out = {}
    for m in re.finditer(r'<sheet [^>]*name="([^"]+)"[^>]*r:id="([^"]+)"', wb):
        t = target[m.group(2)].lstrip('/')
        out[m.group(1)] = t if t.startswith('xl/') else 'xl/' + t
    return out


def xlsx_tables(data: bytes) -> dict:
    """{'NOS': {id: (linha, valores)}, 'ARESTAS': {...}} — leitura por ID."""
    wb = openpyxl.load_workbook(io.BytesIO(data), read_only=True, data_only=True)
    try:
        out = {}
        for sheet, header in (('NOS', XLSX_NOS_HEADER), ('ARESTAS', XLSX_ARESTAS_HEADER)):
            it = wb[sheet].iter_rows(values_only=True)
            if tuple(next(it)[:len(header)]) != header:
                _abort('XLSX: cabeçalho inesperado em %s' % sheet)
            table = {}
            for r, vals in enumerate(it, start=2):
                if not vals or vals[0] is None:
                    continue
                if vals[0] in table:
                    _abort('XLSX: ID repetido %s em %s' % (vals[0], sheet))
                table[vals[0]] = (r, tuple(vals))
            out[sheet] = table
        return out
    finally:
        wb.close()


def rewrite_xlsx(data: bytes, changes: dict) -> bytes:
    """changes: (aba, id, campo) -> (antes, depois). Substitui só as células-alvo
    no XML da aba; todas as outras entradas do pacote são copiadas byte a byte."""
    tables = xlsx_tables(data)
    zin = zipfile.ZipFile(io.BytesIO(data))
    sheets = _sheet_paths(zin)
    edits = {}
    for (sheet, key, campo), (before, after) in changes.items():
        if (sheet, campo) not in XLSX_COL:
            _abort('XLSX: campo não autorizado %s.%s' % (sheet, campo))
        if key not in tables[sheet]:
            _abort('XLSX: ID %s ausente em %s' % (key, sheet))
        ref = '%s%d' % (XLSX_COL[(sheet, campo)], tables[sheet][key][0])
        edits.setdefault(sheets[sheet], []).append((ref, (sheet, campo) in NUMERIC, before, after))
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w') as zout:
        for info in zin.infolist():
            payload = zin.read(info.filename)
            if info.filename in edits:
                xml = payload.decode('utf-8')
                for ref, numeric, before, after in edits[info.filename]:
                    if numeric:
                        pat = re.compile(r'<c r="%s" s="(\d+)" t="n"><v>([^<]*)</v></c>' % ref)
                    else:
                        pat = re.compile(r'<c r="%s" s="(\d+)" t="inlineStr"><is><t>([^<]*)</t></is></c>' % ref)
                    found = pat.findall(xml)
                    if len(found) != 1:
                        _abort('XLSX: célula %s encontrada %d vezes' % (ref, len(found)))
                    style, old = found[0]
                    same = (float(old) == float(before)) if numeric else (old == escape(before))
                    if not same:
                        _abort('XLSX: %s = %r, esperado %r' % (ref, old, before))
                    new = ('<c r="%s" s="%s" t="n"><v>%s</v></c>' % (ref, style, xlsx_num(after)) if numeric else
                           '<c r="%s" s="%s" t="inlineStr"><is><t>%s</t></is></c>' % (ref, style, escape(after)))
                    xml = pat.sub(lambda _m: new, xml, count=1)
                payload = xml.encode('utf-8')
            zout.writestr(info, payload, compress_type=info.compress_type)
    return out.getvalue()


def _norm(v):
    if v is None or v == '':
        return ''
    if isinstance(v, (int, float)):
        return float(v)
    try:
        return float(v)
    except ValueError:
        return str(v)


def _canon(v) -> str:
    """Representação canônica de um valor (numérico -> repr do float)."""
    n = _norm(v)
    return repr(n) if isinstance(n, float) else n


def divergences(csv_nodes: list, csv_edges: list, xt: dict) -> list:
    """Fotografia CSV × XLSX: [(aba, id, campo, valor_csv, valor_xlsx)] onde os
    valores diferem. Guarda POSIÇÃO e VALOR: uma divergência antiga não pode mudar
    de conteúdo em silêncio."""
    out = []
    for sheet, rows, cols in (('NOS', csv_nodes, NOS_COLS), ('ARESTAS', csv_edges, ARESTAS_COLS)):
        ids = {r['id'] for r in rows}
        if ids != set(xt[sheet]):
            _abort('XLSX × CSV: conjuntos de IDs diferentes em %s' % sheet)
        for r in rows:
            vals = xt[sheet][r['id']][1]
            for i, c in enumerate(cols):
                xv = vals[i] if i < len(vals) else None
                if _norm(r[c]) != _norm(xv):
                    out.append((sheet, r['id'], c, _canon(r[c]), _canon(xv)))
    return sorted(out)


def divergence_digest(div: list) -> str:
    return hashlib.sha256(json.dumps(div, ensure_ascii=False).encode('utf-8')).hexdigest()


# ---------------------------------------------------------------------------
# Plano do lote (tudo em memória)
# ---------------------------------------------------------------------------
@dataclass
class Plan:
    lote: str
    transforms: list
    new_bytes: dict                 # caminho -> bytes
    before_counts: dict
    after_counts: dict
    m2_restantes: int
    paths: Paths = None
    before_hashes: dict = field(default_factory=dict)   # caminho -> sha256 do BEFORE validado
    after_hashes: dict = field(default_factory=dict)    # caminho -> sha256 do AFTER


def _counts(nodes: dict, edges: list) -> dict:
    from collections import Counter
    c = {'nos': len(nodes), 'arestas': len(edges)}
    c.update({'no:' + k: v for k, v in sorted(Counter(n['tipo'] for n in nodes.values()).items())})
    c.update({'aresta:' + k: v for k, v in sorted(Counter(e['tipo'] for e in edges).items())})
    return c


def _structure_checks(nodes: dict, edges: list) -> dict:
    ids = [e['id'] for e in edges]
    if len(ids) != len(set(ids)):
        _abort('ID de aresta repetido')
    for e in edges:
        if e['origem'] == e['destino']:
            _abort('self-loop em %s' % e['id'])
        if e['origem'] not in nodes or e['destino'] not in nodes:
            _abort('endpoint inexistente em %s' % e['id'])
        if float(e['peso']) <= 0:
            _abort('peso <= 0 em %s' % e['id'])
    keys = {}
    pairs = {}
    for e in edges:
        pair = tuple(sorted((e['origem'], e['destino'])))
        k = pair + (e['peso'], e['tipo'], e['via'])
        if k in keys:
            _abort('duplicata exata: %s e %s' % (keys[k], e['id']))
        keys[k] = e['id']
        pairs.setdefault(pair, []).append(e['id'])
    crossing_xy = {(float(n['x']), float(n['y'])) for n in nodes.values() if n['tipo'] == 'CRUZAMENTO'}
    at_crossing = sorted(i for i, n in nodes.items()
                         if n['tipo'] == 'APROXIMACAO' and (float(n['x']), float(n['y'])) in crossing_xy)
    parallel = sorted(p for p, v in pairs.items() if len(v) > 1)
    return {'pa_em_cruzamento': at_crossing, 'pares_paralelos': parallel}


def check_global(old_nodes: dict, old_edges: list, nodes: dict, edges: list) -> tuple:
    """Invariantes globais do resultado: sem self-loop, duplicata exata, peso <= 0
    ou endpoint inexistente; mesmos PAs em cruzamento (só GS e T reais), mesmos
    pares paralelos e mesmas contagens por tipo."""
    if _structure_checks(nodes, edges) != _structure_checks(old_nodes, old_edges):
        _abort('estrutura global mudou (PA em cruzamento / pares paralelos)')
    before, after = _counts(old_nodes, old_edges), _counts(nodes, edges)
    if before != after:
        _abort('contagens de nós/arestas mudariam')
    return before, after


def check_authorized(old_nodes: dict, old_edges: list, nodes: dict, edges: list,
                     allowed_nodes: set, allowed_edges: set) -> None:
    """Só (nó, x|y) e (aresta, destino|peso) autorizados podem mudar; IDs iguais."""
    if set(nodes) != set(old_nodes) or [e['id'] for e in edges] != [e['id'] for e in old_edges]:
        _abort('IDs de nós/arestas mudaram')
    for i, n in nodes.items():
        for c in NOS_COLS:
            if n[c] != old_nodes[i][c] and (i, c) not in allowed_nodes:
                _abort('campo não autorizado mudou: NOS %s.%s' % (i, c))
    old_by_id = {e['id']: e for e in old_edges}
    for e in edges:
        for c in ARESTAS_COLS:
            if e[c] != old_by_id[e['id']][c] and (e['id'], c) not in allowed_edges:
                _abort('campo não autorizado mudou: ARESTAS %s.%s' % (e['id'], c))


def prepare(ld: Loaded, lote: str, man: dict | None = None) -> Plan:
    """Carrega, valida, calcula e valida o resultado — tudo em memória. Não escreve."""
    if lote == RETIDOS_KEY or lote in RETIDOS or ('P|' + str(lote)) in RETIDOS:
        _abort('RETIDOS nunca são aplicáveis automaticamente')
    if lote not in LOT_ORDER:
        _abort('lote desconhecido: %r (válidos: %s)' % (lote, ', '.join(LOT_ORDER)))
    man = man if man is not None else load_manifest()
    validate_manifest(man)
    src = ld.src

    # Estado de entrada: campos imutáveis, divergências CSV×XLSX e lotes anteriores.
    if immutable_fingerprint(src, man) != man['fingerprint_campos_imutaveis']:
        _abort('campos imutáveis da base diferentes do esperado (algo não autorizado mudou)')
    csv_nodes = _parse_csv_bytes(ld.raw[ld.paths.nos])
    csv_edges = _parse_csv_bytes(ld.raw[ld.paths.arestas])
    xt = xlsx_tables(ld.raw[ld.paths.xlsx])
    div_before = divergences(csv_nodes, csv_edges, xt)
    if divergence_digest(div_before) != man['divergencias_csv_xlsx']['sha256'] \
            or len(div_before) != man['divergencias_csv_xlsx']['quantidade']:
        _abort('divergências CSV × XLSX diferentes da fotografia esperada (posição ou valor)')
    states = lot_states(src, man)
    check_membership(ld, man, states)
    if states[lote] == 'APLICADO':
        _abort('lote %s já aplicado — nada a fazer (recusado)' % lote)
    idx = LOT_ORDER.index(lote)
    for prev in LOT_ORDER[:idx]:
        if states[prev] != 'APLICADO':
            _abort('lote anterior %s ainda pendente' % prev)

    # Candidatos esperados: pendentes + retidos; aplicados já coerentes.
    pending = {p for name in LOT_ORDER if states[name] == 'PENDENTE' for p in man['lotes'][name]['ids']}
    applied = {p for name in LOT_ORDER if states[name] == 'APLICADO' for p in man['lotes'][name]['ids']}
    m2 = {p for p, r in ld.rows.items() if r['classificacao'] == 'M2_ALTA_CONFIANCA'}
    move = {p for p, r in ld.rows.items() if r['acao'] == audit.ACTION_MOVE_SEGMENT}
    if m2 != move:
        _abort('MOVE_SEGMENT_CANDIDATE fora de M2_ALTA_CONFIANCA')
    if m2 != pending | set(RETIDOS):
        _abort('candidatos M2 (%d) != pendentes + retidos (%d)' % (len(m2), len(pending | set(RETIDOS))))
    bad = [p for p in applied if ld.rows[p]['classificacao'] != 'COERENTE']
    if bad:
        _abort('pontos de lotes aplicados não coerentes: %s' % sorted(bad)[:10])

    ids = list(man['lotes'][lote]['ids'])
    leaked = set(ids) & set(RETIDOS)
    if leaked:
        _abort('retido no lote %s: %s' % (lote, sorted(leaked)))
    inc = _incident(src)
    transforms = []
    for pid in ids:
        t = plan_pa(src, ld.rows[pid], inc)
        rec = man['pontos'][pid]
        if t.as_manifest() != {'antes': rec['antes'], 'depois': rec['depois']} or t.eixo != rec['eixo']:
            _abort('%s: transformação calculada difere do manifesto' % pid)
        if lote == 'L0_CANARIO' and set(t.trecho_proposto) != set(GABARITOS_L0[pid]):
            _abort('%s: trecho proposto %s diverge do gabarito humano %s' % (pid, t.trecho_proposto, GABARITOS_L0[pid]))
        transforms.append(t)

    # Aplicação em memória.
    nodes = {k: dict(v) for k, v in src.nodes.items()}
    edges = [dict(e) for e in src.edges]
    by_id = {e['id']: e for e in edges}
    node_changes, edge_changes = {}, {}
    for t in transforms:
        node_changes[t.pid] = {t.eixo: (t.coord_antes, t.coord_depois)}
        nodes[t.pid][t.eixo] = t.coord_depois
        c, m = t.compartilhada, t.movida
        edge_changes[c['id']] = {'peso': (c['peso_antes'], c['peso_depois'])}
        edge_changes[m['id']] = {'destino': (m['destino_antes'], m['destino_depois']), 'peso': (m['peso_antes'], m['peso_depois'])}
        by_id[c['id']]['peso'] = c['peso_depois']
        by_id[m['id']].update(destino=m['destino_depois'], peso=m['peso_depois'])

    before_counts, after_counts = check_global(src.nodes, src.edges, nodes, edges)
    allowed_nodes = {(t.pid, t.eixo) for t in transforms}
    allowed_edges = {(t.compartilhada['id'], 'peso') for t in transforms} | \
                    {(t.movida['id'], f) for t in transforms for f in ('destino', 'peso')}
    check_authorized(src.nodes, src.edges, nodes, edges, allowed_nodes, allowed_edges)

    new_src = sources.Sources(src.expositores, src.pontos, src.ordem, src.barreiras, nodes, edges)
    if immutable_fingerprint(new_src, man) != man['fingerprint_campos_imutaveis']:
        _abort('a transformação alteraria campos imutáveis')
    for t in transforms:
        if _pa_state(new_src, t.pid, man['pontos'][t.pid]) != 'DEPOIS':
            _abort('%s: resultado em memória não confere com o manifesto' % t.pid)

    # Reclassificação do resultado: o lote vira COERENTE, o resto não muda.
    new_rows = {r['pa']: r for r in audit.run(new_src, ld.human)}
    for p, r in new_rows.items():
        want = 'COERENTE' if p in ids else ld.rows[p]['classificacao']
        if r['classificacao'] != want:
            _abort('reclassificação inesperada de %s: %s (esperado %s)' % (p, r['classificacao'], want))
    m2_left = sum(1 for r in new_rows.values() if r['classificacao'] == 'M2_ALTA_CONFIANCA')

    # Bytes novos + validação por releitura.
    new_nos = rewrite_csv(ld.raw[ld.paths.nos], NOS_COLS, node_changes)
    new_are = rewrite_csv(ld.raw[ld.paths.arestas], ARESTAS_COLS, edge_changes)
    xchanges = {('NOS', i, c): v for i, ch in node_changes.items() for c, v in ch.items()}
    xchanges.update({('ARESTAS', i, c): v for i, ch in edge_changes.items() for c, v in ch.items()})
    new_x = rewrite_xlsx(ld.raw[ld.paths.xlsx], xchanges)
    authorized_cells = {(s, i, c) for (s, i, c) in xchanges}
    verify_bytes(ld, new_nos, new_are, new_x, nodes, edges, node_changes, edge_changes, div_before, authorized_cells)

    new_bytes = {ld.paths.nos: new_nos, ld.paths.arestas: new_are, ld.paths.xlsx: new_x}
    return Plan(lote, transforms, new_bytes, before_counts, after_counts, m2_left, paths=ld.paths,
                before_hashes={p: _sha(ld.raw[p]) for p in ld.paths.official()},
                after_hashes={p: _sha(b) for p, b in new_bytes.items()})


def verify_bytes(ld, new_nos, new_are, new_x, nodes, edges, node_changes, edge_changes, div_before,
                 authorized_cells):
    """Relê os bytes novos e exige: tabelas = esperado; diff só nas linhas/células-alvo;
    divergências CSV×XLSX idênticas às anteriores (posição e valor). Os campos-alvo
    não podem estar entre as divergências nem antes nem depois: a mudança deles é
    explícita (mesmo valor novo nos dois arquivos), nunca mascarada pela fotografia."""
    for label, div in (('antes', div_before),):
        hit = [d for d in div if d[:3] in authorized_cells]
        if hit:
            _abort('campo-alvo já diverge entre CSV e XLSX (%s): %s' % (label, hit[:3]))
    for data, old, rows_expected, cols, changes in (
            (new_nos, ld.raw[ld.paths.nos], list(nodes.values()), NOS_COLS, node_changes),
            (new_are, ld.raw[ld.paths.arestas], edges, ARESTAS_COLS, edge_changes)):
        got = _parse_csv_bytes(data)
        exp = {r['id']: [r[c] for c in cols] for r in rows_expected}
        if {r['id']: [r[c] for c in cols] for r in got} != exp or len(got) != len(exp):
            _abort('CSV relido difere do esperado')
        a, b = old.split(b'\r\n'), data.split(b'\r\n')
        if len(a) != len(b):
            _abort('CSV: número de linhas mudou')
        changed = {b[i].decode('utf-8').split(',', 1)[0] for i in range(len(a)) if a[i] != b[i]}
        if changed != set(changes):
            _abort('CSV: diff fora das linhas-alvo: %s' % sorted(changed ^ set(changes))[:10])
    old_zip, new_zip = zipfile.ZipFile(io.BytesIO(ld.raw[ld.paths.xlsx])), zipfile.ZipFile(io.BytesIO(new_x))
    sheets = _sheet_paths(old_zip)
    if [i.filename for i in old_zip.infolist()] != [i.filename for i in new_zip.infolist()]:
        _abort('XLSX: entradas do pacote mudaram')
    for info in old_zip.infolist():
        if info.filename not in (sheets['NOS'], sheets['ARESTAS']) and old_zip.read(info.filename) != new_zip.read(info.filename):
            _abort('XLSX: entrada %s alterada' % info.filename)
    xa, xb = xlsx_tables(ld.raw[ld.paths.xlsx]), xlsx_tables(new_x)
    cols = {'NOS': NOS_COLS, 'ARESTAS': ARESTAS_COLS}
    for sheet, changes in (('NOS', node_changes), ('ARESTAS', edge_changes)):
        if set(xa[sheet]) != set(xb[sheet]):
            _abort('XLSX: IDs mudaram em %s' % sheet)
        for key, (row, vals) in xa[sheet].items():
            nrow, nvals = xb[sheet][key]
            if nrow != row:
                _abort('XLSX: linha de %s mudou' % key)
            for i, c in enumerate(cols[sheet]):
                if c in changes.get(key, {}):
                    if _norm(nvals[i]) != _norm(changes[key][c][1]):
                        _abort('XLSX: %s.%s não recebeu o valor do CSV' % (key, c))
                elif nvals[i] != vals[i]:
                    _abort('XLSX: célula fora do alvo mudou: %s.%s' % (key, c))
            if tuple(nvals[len(cols[sheet]):]) != tuple(vals[len(cols[sheet]):]):
                _abort('XLSX: colunas extras mudaram em %s' % key)
    div_after = divergences(_parse_csv_bytes(new_nos), _parse_csv_bytes(new_are), xb)
    if [d for d in div_after if d[:3] in authorized_cells]:
        _abort('campo-alvo ficaria divergente entre CSV e XLSX')
    if div_after != div_before:
        _abort('divergências CSV × XLSX pré-existentes seriam alteradas')


# ---------------------------------------------------------------------------
# Escrita transacional (só com --apply) e recuperação (--recover)
#
# NÃO há atomicidade multi-arquivo: os três oficiais são trocados um a um por
# os.replace. O que existe é um protocolo RECUPERÁVEL e fail-closed:
#
#   lock do SO (dono = token) -> TOCTOU -> temporários (fsync, hash AFTER) ->
#   backups (fsync, hash BEFORE) -> journal PREPARED -> TOCTOU global ->
#   para cada arquivo: destino ainda == BEFORE? (senão CONFLICT) -> troca ->
#   journal registra os substituídos -> todos == AFTER? (senão CONFLICT) ->
#   journal COMMITTED -> limpeza retomável (journal por último) -> libera lock.
#
# Fases do journal: PREPARED, CONFLICT, ROLLED_BACK, COMMITTED.
# - Exceção tratada antes de COMMITTED: rollback ao BEFORE -> ROLLED_BACK -> limpeza.
# - Crash: o journal fica; --recover (com o mesmo lock) restaura o BEFORE
#   (PREPARED/CONFLICT resolvido) ou só conclui a limpeza (ROLLED_BACK/COMMITTED).
# - Conteúdo externo (hash != BEFORE e != AFTER) nunca é sobrescrito nem
#   restaurado automaticamente: a fase vira CONFLICT e tudo é preservado.
# Nenhum oficial é trocado antes do journal PREPARED; nenhum backup é removido
# antes de ROLLED_BACK/COMMITTED estar gravado de forma durável.
# Limitações: fsync de diretório não existe no Windows (ignorado); uma alteração
# externa entre a conferência do destino e o os.replace imediatamente seguinte
# não é detectável (janela de uma chamada de sistema).
# ---------------------------------------------------------------------------
SHA_RE = re.compile(r'^[0-9a-f]{64}$')
TOKEN_RE = re.compile(r'^[0-9a-f]{32}$')
PHASES = ('PREPARED', 'CONFLICT', 'ROLLED_BACK', 'COMMITTED')
CONFLICT_MOMENTS = ('antes_da_troca', 'antes_do_commit', 'rollback', 'recuperacao')
JOURNAL_KEYS = {'versao', 'transacao', 'lote', 'fase', 'substituidos', 'conflito', 'arquivos'}
FILE_KEYS = {'arquivo', 'antes', 'depois', 'temporario', 'backup'}
CONFLICT_KEYS = {'arquivo', 'esperado', 'observado', 'momento', 'restaurados'}
LOCK_KEYS = {'pid', 'token', 'operacao', 'criado'}
LOCK_OPERATIONS = ('apply', 'recover')
LOCK_OFFSET = 1 << 30          # byte travado pelo SO (fora da área dos metadados)


class ConflictAbort(AbortLote):
    """Conteúdo externo detectado: a transação para e PRESERVA tudo (fase CONFLICT)."""


def _is_sha(v) -> bool:
    return isinstance(v, str) and bool(SHA_RE.match(v))


def _fsync_dir(path: str) -> None:
    try:
        fd = os.open(path, os.O_RDONLY)
    except OSError:
        return                                   # Windows: diretório não pode ser aberto
    try:
        os.fsync(fd)
    except OSError:
        pass
    finally:
        os.close(fd)


def _write_durable(path: str, data: bytes) -> None:
    with open(path, 'wb') as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    if _sha(_read(path)) != _sha(data):
        _abort('gravação de %s não confere' % path)


def _remove(path: str) -> None:
    if os.path.exists(path):
        os.remove(path)


# ---------------------------------------------------------------------------
# Lock: exclusão mútua pelo SO, com dono identificado por token
# ---------------------------------------------------------------------------
def _os_trylock(fd: int) -> bool:
    try:
        if os.name == 'nt':
            import msvcrt
            os.lseek(fd, LOCK_OFFSET, os.SEEK_SET)
            msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return True
    except OSError:
        return False


def _os_unlock(fd: int) -> None:
    try:
        if os.name == 'nt':
            import msvcrt
            os.lseek(fd, LOCK_OFFSET, os.SEEK_SET)
            msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
        else:
            import fcntl
            fcntl.flock(fd, fcntl.LOCK_UN)
    except OSError:
        pass


def parse_lock_meta(raw: bytes):
    """Metadados do lock se VÁLIDOS (schema fechado: pid int > 0, token de 32 hex,
    operação conhecida, horário ISO); senão None. Vazio ou corrompido é inválido."""
    try:
        meta = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, ValueError):
        return None
    if not isinstance(meta, dict) or set(meta) != LOCK_KEYS:
        return None
    if type(meta['pid']) is not int or meta['pid'] <= 0:
        return None
    if not isinstance(meta['token'], str) or not TOKEN_RE.match(meta['token']):
        return None
    if meta['operacao'] not in LOCK_OPERATIONS or not isinstance(meta['criado'], str):
        return None
    try:
        datetime.fromisoformat(meta['criado'])
    except ValueError:
        return None
    return meta


def read_lock_meta(paths: 'Paths'):
    """None (arquivo ausente), dict (dono válido) ou 'ILEGIVEL' (vazio, corrompido ou fora do schema)."""
    try:
        raw = _read(paths.lock)
    except FileNotFoundError:
        return None
    except OSError:
        return 'ILEGIVEL'
    meta = parse_lock_meta(raw)
    return meta if meta is not None else 'ILEGIVEL'


@dataclass
class LockHandle:
    paths: 'Paths'
    fd: int | None
    token: str
    operacao: str
    anterior: bytes = b''          # dono registrado encontrado ao adquirir (lock órfão)

    @property
    def orfao_anterior(self) -> bool:
        return bool(self.anterior.strip())


def _lock_write(fd: int, data: bytes) -> None:
    os.lseek(fd, 0, os.SEEK_SET)
    os.ftruncate(fd, 0)
    os.write(fd, data)
    os.fsync(fd)


def acquire_lock(paths: 'Paths', operacao: str) -> LockHandle:
    """Aplicação e recuperação usam o MESMO lock. A exclusão é do sistema
    operacional (msvcrt.locking no Windows, flock no POSIX) sobre um byte do
    ``.m2lock``: o SO a libera quando o processo morre. Assim, dono vivo = lock do
    SO ocupado (recusa, nada é tocado); lock órfão = dono registrado no arquivo,
    lock do SO livre. Isso não depende de PID (imune a reuso de PID); PID, token e
    operação ficam registrados para identificação e propriedade."""
    if operacao not in LOCK_OPERATIONS:
        _abort('operação de lock desconhecida: %r' % operacao)
    flags = os.O_RDWR | getattr(os, 'O_BINARY', 0)
    while True:
        try:
            fd = os.open(paths.lock, flags | os.O_CREAT | os.O_EXCL)
            created = True                       # arquivo novo: vazio é legítimo
        except FileExistsError:
            try:
                fd = os.open(paths.lock, flags)
            except FileNotFoundError:
                continue                         # removido no meio: tenta de novo
            created = False
        if not _os_trylock(fd):
            os.close(fd)
            meta = read_lock_meta(paths)
            who = meta if isinstance(meta, dict) else {}
            raise AbortLote('lock ativo de processo vivo (pid %s, operação %s) — nada foi tocado'
                            % (who.get('pid', '?'), who.get('operacao', '?')))
        if os.name != 'nt':                      # POSIX: o caminho ainda é o arquivo travado?
            try:
                same = os.fstat(fd).st_ino == os.stat(paths.lock).st_ino
            except FileNotFoundError:
                same = False
            if not same:
                _os_unlock(fd)
                os.close(fd)
                continue
        break
    os.lseek(fd, 0, os.SEEK_SET)
    chunks = []
    while True:
        chunk = os.read(fd, 1 << 16)
        if not chunk:
            break
        chunks.append(chunk)
    if not created and parse_lock_meta(b''.join(chunks)) is None:
        # Lock EXISTENTE só pode ser assumido com metadados válidos. Vazio, JSON
        # inválido ou fora do schema: não sobrescreve, não remove, não assume.
        _os_unlock(fd)
        os.close(fd)
        raise AbortLote('lock inválido (vazio, corrompido ou fora do schema) em %s — não assumido nem alterado; '
                        'intervenção manual necessária' % paths.rel(paths.lock))
    token = uuid.uuid4().hex
    meta = {'pid': os.getpid(), 'token': token, 'operacao': operacao,
            'criado': datetime.now().isoformat(timespec='seconds')}
    _lock_write(fd, json.dumps(meta).encode('utf-8'))
    return LockHandle(paths, fd, token, operacao, b''.join(chunks))


def release_lock(h: LockHandle, restore_previous: bool = False) -> None:
    """Só o dono (mesmo token) limpa e remove o lock. ``restore_previous`` devolve o
    dono órfão encontrado (evidência preservada, liberação não destrutiva)."""
    meta = read_lock_meta(h.paths)
    mine = isinstance(meta, dict) and meta.get('token') == h.token
    if h.fd is None:
        return                                   # sem descritor: nada a liberar
    if mine:
        _lock_write(h.fd, h.anterior if restore_previous else b'')
    remove = mine and not (restore_previous and h.orfao_anterior)
    if remove and os.name != 'nt':
        _remove(h.paths.lock)                    # POSIX: remove ainda travado (ver acquire)
    _os_unlock(h.fd)
    os.close(h.fd)
    h.fd = None
    if remove and os.name == 'nt':
        # Windows: não dá para apagar enquanto outro processo mantém o arquivo aberto
        # (ex.: uma tentativa de aquisição recusada). Um lock vazio que sobrasse seria
        # "inválido" (fail-closed), então tenta por um curto intervalo.
        for _ in range(80):
            try:
                os.remove(h.paths.lock)
                break
            except FileNotFoundError:
                break
            except OSError:
                time.sleep(0.025)


def _abandon(h: LockHandle) -> None:
    """Só para a simulação de crash nos testes: o SO solta o lock, o dono registrado fica."""
    if h.fd is not None:
        _os_unlock(h.fd)
        os.close(h.fd)
        h.fd = None


# ---------------------------------------------------------------------------
# Journal: registro verificável (schema fechado), nunca fonte de caminho
# ---------------------------------------------------------------------------
def _official_rels(paths: 'Paths') -> list:
    return [paths.rel(p) for p in paths.official()]


def validate_journal_content(paths: 'Paths', c) -> dict:
    def bad(msg):
        _abort('journal inválido: %s' % msg)

    if not isinstance(c, dict) or set(c) != JOURNAL_KEYS:
        bad('campos %s (esperado %s)' % (sorted(c) if isinstance(c, dict) else type(c).__name__, sorted(JOURNAL_KEYS)))
    if type(c['versao']) is not int or c['versao'] != JOURNAL_VERSION:
        bad('versão %r não suportada' % (c['versao'],))
    if not isinstance(c['transacao'], str) or not TOKEN_RE.match(c['transacao']):
        bad('identificador de transação inválido')
    if not isinstance(c['lote'], str) or c['lote'] not in LOT_ORDER:
        bad('lote %r não aplicável' % (c['lote'],))
    if not isinstance(c['fase'], str) or c['fase'] not in PHASES:
        bad('fase %r desconhecida' % (c['fase'],))
    rels = _official_rels(paths)
    files = c['arquivos']
    if not isinstance(files, list) or len(files) != len(rels):
        bad('lista de arquivos deve ter exatamente os %d oficiais' % len(rels))
    for i, f in enumerate(files):
        if not isinstance(f, dict) or set(f) != FILE_KEYS:
            bad('registro de arquivo %d com campos inválidos' % i)
        if f['arquivo'] != rels[i]:
            bad('arquivo %d = %r, esperado %r' % (i, f['arquivo'], rels[i]))
        if not _is_sha(f['antes']) or not _is_sha(f['depois']):
            bad('hash SHA-256 inválido em %s' % rels[i])
        if f['temporario'] != rels[i] + TMP_SUFFIX or f['backup'] != rels[i] + BAK_SUFFIX:
            bad('temporário/backup de %s fora do caminho derivado' % rels[i])
    subs = c['substituidos']
    if not isinstance(subs, list) or not all(isinstance(s, str) for s in subs) or subs != rels[:len(subs)]:
        bad('lista de substituídos inválida')
    conf = c['conflito']
    if c['fase'] == 'CONFLICT':
        if not isinstance(conf, dict) or set(conf) != CONFLICT_KEYS:
            bad('fase CONFLICT sem registro de conflito válido')
        if conf['arquivo'] not in rels or not _is_sha(conf['esperado']) or not _is_sha(conf['observado']) \
                or conf['momento'] not in CONFLICT_MOMENTS:
            bad('registro de conflito inválido')
        rest = conf['restaurados']
        if not isinstance(rest, list) or not all(isinstance(r, str) for r in rest) \
                or rest != [r for r in rels if r in rest]:
            bad('lista de restaurados inválida')
    elif conf is not None:
        bad('registro de conflito fora da fase CONFLICT')
    return c


def _journal_payload(content: dict) -> bytes:
    body = json.dumps(content, sort_keys=True, ensure_ascii=False)
    return json.dumps({'conteudo': content, 'sha256': _sha(body.encode('utf-8'))},
                      sort_keys=True, ensure_ascii=False, indent=1).encode('utf-8')


def _save_journal(paths: 'Paths', content: dict) -> dict:
    validate_journal_content(paths, content)
    tmp = paths.journal + '.tmp'
    _write_durable(tmp, _journal_payload(content))
    os.replace(tmp, paths.journal)
    _fsync_dir(paths.assets)
    return content


def read_journal(paths: 'Paths') -> dict:
    """Journal íntegro (checksum) e semanticamente válido, ou AbortLote."""
    try:
        obj = json.loads(_read(paths.journal).decode('utf-8'))
    except (OSError, ValueError) as exc:
        _abort('journal ilegível/corrompido (%s)' % exc)
    if not isinstance(obj, dict) or set(obj) != {'conteudo', 'sha256'} or not _is_sha(obj.get('sha256')):
        _abort('journal corrompido (envelope inválido)')
    body = json.dumps(obj['conteudo'], sort_keys=True, ensure_ascii=False)
    if obj['sha256'] != _sha(body.encode('utf-8')):
        _abort('journal corrompido (checksum não confere)')
    return validate_journal_content(paths, obj['conteudo'])


def _mark(paths: 'Paths', content: dict, fase: str, **extra) -> dict:
    new = dict(content, fase=fase, **extra)
    if fase != 'CONFLICT':
        new['conflito'] = None
    return _save_journal(paths, new)


def _conflict(paths: 'Paths', content: dict, idx: int, expected: str, observed: str, momento: str,
              restaurados=()):
    """Grava CONFLICT (arquivo, esperado, observado, momento e os arquivos que este
    rollback já restaurou; BEFORE/AFTER de cada arquivo ficam em ``arquivos``) e para."""
    rel = _official_rels(paths)[idx]
    _mark(paths, content, 'CONFLICT',
          conflito={'arquivo': rel, 'esperado': expected, 'observado': observed, 'momento': momento,
                    'restaurados': list(restaurados)})
    raise ConflictAbort(
        'CONFLITO: %s em estado desconhecido (hash %s…, esperado %s…): conteúdo externo. Nada foi '
        'sobrescrito; arquivo conflitante, journal e backups preservados. Intervenção manual necessária — '
        '--recover só prossegue quando os três oficiais estiverem em BEFORE ou AFTER.'
        % (rel, observed[:12], expected[:12]))


def _hashes(paths: 'Paths') -> list:
    return [_sha(_read(p)) for p in paths.official()]


def _cleanup_files(paths: 'Paths') -> None:
    """Limpeza RETOMÁVEL: só é chamada com ROLLED_BACK/COMMITTED gravado (ou antes do
    journal existir). Arquivos ausentes são aceitos; o journal sai por último."""
    for p in paths.official():
        for s in (TMP_SUFFIX, RESTORE_SUFFIX):
            if os.path.exists(p + s):
                os.remove(p + s)
                _crashpoint('limpeza_tmp')
    for i, p in enumerate(paths.official(), start=1):
        _remove(p + BAK_SUFFIX)
        _crashpoint('limpeza_bak_%d' % i)
    _remove(paths.journal + '.tmp')
    _crashpoint('limpeza_journal')
    _remove(paths.journal)
    _fsync_dir(paths.assets)
    _fsync_dir(paths.docs)


def _classify(observed: str, before: str, after: str) -> str:
    """Estado de um oficial durante rollback/recuperação: BEFORE, AFTER ou UNKNOWN."""
    if observed == before:
        return 'BEFORE'
    if observed == after:
        return 'AFTER'
    return 'UNKNOWN'


def _rollback(paths: 'Paths', content: dict, momento: str) -> None:
    """PREPARED/CONFLICT -> BEFORE. Valida tudo antes de trocar qualquer arquivo e
    reclassifica CADA arquivo imediatamente antes de restaurá-lo:
    BEFORE -> não escreve; AFTER -> restaura o backup validado; UNKNOWN -> CONFLICT
    (nada é sobrescrito, nada é limpo). Troca por temporário + os.replace."""
    files = list(paths.official())
    rels = _official_rels(paths)
    before = [f['antes'] for f in content['arquivos']]
    after = [f['depois'] for f in content['arquivos']]
    cur = _hashes(paths)
    for i in range(len(files)):
        if _classify(cur[i], before[i], after[i]) == 'UNKNOWN':
            _conflict(paths, content, i, before[i], cur[i], momento)
    for i, p in enumerate(files):
        bak = p + BAK_SUFFIX
        if not os.path.exists(bak):
            _abort('backup ausente: %s — recuperação automática impossível' % paths.rel(bak))
        if _sha(_read(bak)) != before[i]:
            _abort('backup adulterado: %s' % paths.rel(bak))
    restored = []
    for i, p in enumerate(files, start=1):
        observed = _sha(_read(p))
        state = _classify(observed, before[i - 1], after[i - 1])
        if state == 'BEFORE':
            continue                                              # já restaurado: não escreve
        if state == 'UNKNOWN':
            _conflict(paths, content, i - 1, before[i - 1], observed, momento, restored)
        data = _read(p + BAK_SUFFIX)                             # AFTER: restaura o BEFORE validado
        if _sha(data) != before[i - 1]:
            _abort('backup adulterado: %s' % paths.rel(p + BAK_SUFFIX))
        _write_durable(p + RESTORE_SUFFIX, data)
        os.replace(p + RESTORE_SUFFIX, p)
        restored.append(rels[i - 1])
        _fsync_dir(os.path.dirname(p))
        _crashpoint('restore_%d' % i)
    if _hashes(paths) != before:
        _abort('restauração não confere com o BEFORE')
    content = _mark(paths, content, 'ROLLED_BACK')      # durável ANTES de apagar qualquer backup
    _crashpoint('rolled_back')
    _cleanup_files(paths)


def _check_before(plan: Plan) -> None:
    """TOCTOU: os oficiais ainda são EXATAMENTE os bytes validados pelo prepare."""
    for p in plan.paths.official():
        if _sha(_read(p)) != plan.before_hashes[p]:
            _abort('%s mudou depois do prepare — nada foi substituído' % plan.paths.rel(p))


def _with_lock(paths: 'Paths', operacao: str, body):
    h = acquire_lock(paths, operacao)
    try:
        result = body(h)
    except SimulatedCrash:
        _abandon(h)
        raise
    except BaseException:
        release_lock(h, restore_previous=h.orfao_anterior)
        raise
    release_lock(h)
    return result


def commit_plan(plan: Plan) -> None:
    """Escrita transacional de um plano já validado (ver protocolo acima)."""
    paths = plan.paths
    if set(plan.new_bytes) != set(paths.official()) or set(plan.before_hashes) != set(paths.official()):
        _abort('plano incompleto')
    if plan.lote not in LOT_ORDER:
        _abort('lote %r não aplicável' % plan.lote)
    _with_lock(paths, 'apply', lambda h: _commit_locked(plan, h))


def _commit_locked(plan: Plan, h: LockHandle) -> None:
    paths = plan.paths
    if h.orfao_anterior:
        _abort('lock órfão de uma operação interrompida (%s) — execute --recover'
               % h.anterior.decode('utf-8', 'replace')[:120])
    others = [p for p in paths.residues() if p != paths.lock]
    if others:
        _abort('resíduos de transação: %s — use --recover' % ', '.join(paths.rel(p) for p in others))
    rels = _official_rels(paths)
    files = list(paths.official())
    content = None
    replaced = 0
    try:
        _check_before(plan)
        for p in files:
            _write_durable(p + TMP_SUFFIX, plan.new_bytes[p])
            if _sha(_read(p + TMP_SUFFIX)) != plan.after_hashes[p]:
                _abort('temporário de %s não confere com o AFTER' % paths.rel(p))
        for p in files:
            data = _read(p)
            if _sha(data) != plan.before_hashes[p]:
                _abort('%s mudou depois do prepare — nada foi substituído' % paths.rel(p))
            _write_durable(p + BAK_SUFFIX, data)
        content = _save_journal(paths, {
            'versao': JOURNAL_VERSION, 'transacao': h.token, 'lote': plan.lote, 'fase': 'PREPARED',
            'substituidos': [], 'conflito': None,
            'arquivos': [{'arquivo': paths.rel(p), 'antes': plan.before_hashes[p], 'depois': plan.after_hashes[p],
                          'temporario': paths.rel(p) + TMP_SUFFIX, 'backup': paths.rel(p) + BAK_SUFFIX}
                         for p in files]})
        _crashpoint('preparado')
        _check_before(plan)
        for i, p in enumerate(files, start=1):
            observed = _sha(_read(p))                        # o DESTINO ainda é o BEFORE?
            if observed != plan.before_hashes[p]:
                if replaced == 0:
                    _abort('%s mudou depois do prepare — nada foi substituído' % paths.rel(p))
                _conflict(paths, content, i - 1, plan.before_hashes[p], observed, 'antes_da_troca')
            if _sha(_read(p + TMP_SUFFIX)) != plan.after_hashes[p]:
                _abort('temporário %s adulterado antes da troca' % paths.rel(p + TMP_SUFFIX))
            os.replace(p + TMP_SUFFIX, p)
            replaced = i
            _fsync_dir(os.path.dirname(p))
            content = _mark(paths, content, 'PREPARED', substituidos=rels[:i])
            _crashpoint('replace_%d' % i)
        _crashpoint('pre_commit')
        for i, observed in enumerate(_hashes(paths)):           # todos == AFTER antes de COMMITTED
            if observed != plan.after_hashes[files[i]]:
                _conflict(paths, content, i, plan.after_hashes[files[i]], observed, 'antes_do_commit')
        content = _mark(paths, content, 'COMMITTED')
        _crashpoint('committed')
    except ConflictAbort:
        raise                                                   # preserva tudo
    except Exception:
        if content is None:
            if not os.path.exists(paths.journal):
                _cleanup_files(paths)                           # journal nunca existiu: nada foi trocado
        elif content['fase'] == 'PREPARED':
            # Rollback de exceção tratada — inclusive com 0 trocas: confere os três
            # (UNKNOWN -> CONFLICT), grava ROLLED_BACK durável e só então limpa.
            _rollback(paths, content, 'rollback')
        raise
    _cleanup_files(paths)


def recover(raiz: str = sources.PROJECT_ROOT) -> str:
    """--recover: resolve uma transação interrompida de forma determinística, com o
    mesmo lock da aplicação (recusa se o dono estiver vivo)."""
    paths = Paths(os.path.abspath(raiz))
    return _with_lock(paths, 'recover', lambda h: _recover_locked(paths, h))


def _recover_locked(paths: 'Paths', h: LockHandle) -> str:
    _crashpoint('recover_lock')
    if not os.path.exists(paths.journal):
        others = [p for p in paths.residues() if p != paths.lock]
        if others or h.orfao_anterior:
            desc = [paths.rel(p) for p in others]
            if h.orfao_anterior:
                desc.append('lock órfão %s' % h.anterior.decode('utf-8', 'replace')[:120])
            _abort('estado inconsistente: resíduos sem journal válido (%s). Recuperação automática proibida; '
                   'pelo protocolo nenhum oficial é trocado antes do journal PREPARED — conferir e remover '
                   'manualmente.' % '; '.join(desc))
        return 'nada a recuperar'
    c = read_journal(paths)
    before = [f['antes'] for f in c['arquivos']]
    after = [f['depois'] for f in c['arquivos']]
    cur = _hashes(paths)
    if c['fase'] == 'COMMITTED':
        if cur != after:
            _abort('journal COMMITTED mas os oficiais não estão todos no AFTER — não recuperável automaticamente')
        _cleanup_files(paths)
        return 'transação COMMITTED do lote %s: arquivos no estado novo; limpeza concluída' % c['lote']
    if c['fase'] == 'ROLLED_BACK':
        if cur != before:
            _abort('journal ROLLED_BACK mas os oficiais não estão todos no BEFORE — não recuperável automaticamente')
        _cleanup_files(paths)
        return 'transação ROLLED_BACK do lote %s: arquivos no estado anterior; limpeza concluída' % c['lote']
    _rollback(paths, c, 'recuperacao')                    # PREPARED ou CONFLICT já resolvido
    return 'transação %s do lote %s revertida: os três arquivos voltaram ao estado anterior' % (c['fase'], c['lote'])


# ---------------------------------------------------------------------------
# Manifesto (gerado uma vez, a partir da base no estado inicial, e versionado)
# ---------------------------------------------------------------------------
def build_manifest(ld: Loaded) -> dict:
    """Recalcula o manifesto a partir do estado INICIAL (todos os lotes pendentes).
    Usado para gerar ``lotes_m2.json`` e, nos testes, para conferir que ele não
    foi editado à mão."""
    src = ld.src
    cands = sorted(p for p, r in ld.rows.items() if r['acao'] == audit.ACTION_MOVE_SEGMENT)
    if len(cands) != TOTAL_CANDIDATOS:
        _abort('%d candidatos, esperado %d' % (len(cands), TOTAL_CANDIDATOS))
    inc = _incident(src)
    lots = {name: [] for name in LOT_ORDER}
    pontos = {}
    for pid in cands:
        name = lot_of(pid, ld.rows[pid]['via'])
        if name == RETIDOS_KEY:
            continue
        t = plan_pa(src, ld.rows[pid], inc)
        lots[name].append(pid)
        rec = {'lote': name, 'via': t.via, 'eixo': t.eixo, 'expositor': ld.rows[pid]['expositor'],
               'trecho_atual': list(t.trecho_atual), 'trecho_proposto': list(t.trecho_proposto),
               'fracao': t.fracao}
        rec.update(t.as_manifest())
        pontos[pid] = rec
    csv_nodes = _parse_csv_bytes(ld.raw[ld.paths.nos])
    csv_edges = _parse_csv_bytes(ld.raw[ld.paths.arestas])
    div = divergences(csv_nodes, csv_edges, xlsx_tables(ld.raw[ld.paths.xlsx]))
    criterios = {
        'L0_CANARIO': '11 M2 com gabarito humano confirmado na planta',
        'L1_RUAS': 'M2 em Rua (fração pos_fileira ou 0,5), exceto L0 e retidos',
        'L2_AVENIDAS_C_M': 'M2 em Avenida de C a M, exceto L0 e retidos (contém PA0208 e PA0006)',
        'L3_AVENIDAS_N_R': 'M2 em Avenida de N a R, exceto L0 e retidos',
    }
    man = {
        'descricao': 'Lotes da Etapa C (M2_ALTA_CONFIANCA). Gerado na C.1 a partir da base inicial; '
                     'valores antes/depois de cada ponto conferidos pelo aplicador antes de qualquer escrita.',
        'total_candidatos': TOTAL_CANDIDATOS,
        'ordem_lotes': list(LOT_ORDER),
        'lotes': {n: {'criterio': criterios[n], 'quantidade': len(lots[n]), 'ids': lots[n]} for n in LOT_ORDER},
        'retidos': {p: RETIDOS[p] for p in sorted(RETIDOS)},
        'fingerprint_campos_imutaveis': None,
        'divergencias_csv_xlsx': {'quantidade': len(div), 'sha256': divergence_digest(div),
                                  'conteudo': 'aba, id, campo, valor CSV, valor XLSX (canônicos)'},
        'pontos': pontos,
    }
    man['fingerprint_campos_imutaveis'] = immutable_fingerprint(src, man)
    return man


# ---------------------------------------------------------------------------
# Preview e CLI
# ---------------------------------------------------------------------------
def render_preview(plan: Plan, apply: bool) -> str:
    out = ['%s — lote %s: %d pontos' % ('APLICAÇÃO' if apply else 'DRY-RUN (nada é escrito)', plan.lote,
                                          len(plan.transforms)), '']
    for t in plan.transforms:
        c, m = t.compartilhada, t.movida
        out.append('%s | %s | atual %s–%s | proposto %s–%s | %s: (%s, %s) -> (%s, %s) | fração %.4f' % (
            t.pid, t.via, *t.trecho_atual, *t.trecho_proposto, t.eixo,
            *('%g' % v for v in t.xy_antes), *('%g' % v for v in t.xy_depois), t.fracao))
        out.append('    compartilhada %s -> %s: peso %s -> %s' % (c['id'], c['destino'], c['peso_antes'], c['peso_depois']))
        out.append('    movida        %s: %s -> %s, peso %s -> %s' % (
            m['id'], m['destino_antes'], m['destino_depois'], m['peso_antes'], m['peso_depois']))
    ruas = sum(1 for t in plan.transforms if t.eixo == 'x')
    out += ['', 'Pontos: %d (Ruas %d, Avenidas %d)' % (len(plan.transforms), ruas, len(plan.transforms) - ruas),
            'Nós que mudam: %d | arestas que mudam: %d' % (len(plan.transforms), 2 * len(plan.transforms)),
            'M2_ALTA_CONFIANCA restantes depois do lote: %d' % plan.m2_restantes,
            'Contagens antes = depois: %s' % (plan.before_counts == plan.after_counts)]
    out += ['   %-22s %5d -> %5d' % (k, plan.before_counts[k], plan.after_counts[k]) for k in plan.before_counts]
    return '\n'.join(out) + '\n'


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='Aplicador controlado dos M2 (dry-run por padrão).')
    ap.add_argument('--lote', help='um dos lotes: %s' % ', '.join(LOT_ORDER))
    ap.add_argument('--apply', action='store_true', help='grava o lote (exige --lote)')
    ap.add_argument('--estado', action='store_true', help='mostra o estado dos lotes')
    ap.add_argument('--recover', action='store_true', help='resolve uma transação interrompida (sozinho)')
    ap.add_argument('--raiz', default=sources.PROJECT_ROOT, help=argparse.SUPPRESS)
    args = ap.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):
        if stream.encoding and stream.encoding.lower() != 'utf-8':
            stream.reconfigure(encoding='utf-8')
    if args.recover:
        if args.lote or args.apply or args.estado:
            print('Recusado: --recover não se combina com outras opções.', file=sys.stderr)
            return 2
        try:
            print(recover(args.raiz))
            return 0
        except AbortLote as exc:
            print('RECUPERAÇÃO RECUSADA (nada foi alterado): %s' % exc, file=sys.stderr)
            return 4
    if args.apply and not args.lote:
        print('Recusado: --apply exige --lote explícito.', file=sys.stderr)
        return 2
    if not args.lote and not args.estado:
        ap.print_usage(sys.stderr)
        return 2
    try:
        ld = load(args.raiz)
        man = load_manifest()
        validate_manifest(man)
        if args.estado:
            states = lot_states(ld.src, man)
            check_membership(ld, man, states)
            for name, st in states.items():
                print('%-18s %-9s %3d pontos' % (name, st, len(man['lotes'][name]['ids'])))
            print('%-18s %-9s %3d pontos' % (RETIDOS_KEY, 'BLOQUEADO', len(man['retidos'])))
            if not args.lote:
                return 0
        plan = prepare(ld, args.lote, man)
        sys.stdout.write(render_preview(plan, args.apply))
        if args.apply:
            commit_plan(plan)
            print('GRAVADO: lote %s (transação COMMITTED e limpa).' % args.lote)
        return 0
    except ConflictAbort as exc:
        print('INTERROMPIDO COM CONFLITO (estado preservado para --recover/intervenção): %s' % exc, file=sys.stderr)
        return 5
    except AbortLote as exc:
        print('ABORTADO (nada foi escrito): %s' % exc, file=sys.stderr)
        return 3


if __name__ == '__main__':
    sys.exit(main())
