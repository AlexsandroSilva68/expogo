"""Ferramenta das campanhas geométricas da base operacional (M3.2.3B em diante).

Uso (a partir da raiz do projeto):

    python tool/geometry_campaign/campaign.py status   lote_m323b.json
    python tool/geometry_campaign/campaign.py validate lote_m323b.json
    python tool/geometry_campaign/campaign.py apply    lote_m323b.json   # dry-run
    python tool/geometry_campaign/campaign.py apply    lote_m323b.json --write
    python tool/geometry_campaign/campaign.py revert   lote_m323b.json   # dry-run
    python tool/geometry_campaign/campaign.py revert   lote_m323b.json --write
    python tool/geometry_campaign/campaign.py recover

Modelo (ver README.md):

    baseline pós-M2 (+ traçado vazio do M3.2.3A)  +  delta da campanha  =  base operacional

Campanhas encadeadas (Fase 5.1A em diante): a baseline de uma campanha é a
saída da anterior. O traçado que ela já trazia é declarado no manifesto como
``geometria_herdada`` e mantido nos dois lados (o arquivo é gerado inteiro).

- A **baseline** é um estado histórico imutável, identificado pelos SHA-256 dos
  três CSVs no manifesto.
- O **manifesto** é a autoridade sobre o DELTA, e só sobre ele: cada nó e cada
  aresta autorizados, com identidade estrutural, valor antes e depois e o
  traçado intermediário. Nada mais da base pode mudar.
- Os **CSVs operacionais** são o artefato materializado que o app consome.
  ``arestas_geometria.csv`` é GERADO aqui a partir do manifesto.

Esta ferramenta não usa nem altera o ``apply_m2.py`` (campanha M2 histórica,
encerrada em pós-L3) e nunca toca o ``ExpoGo_Grafo.xlsx`` (referência histórica
pós-M2).

Fail-closed: o estado inteiro é conferido antes de qualquer escrita. Estado
desconhecido, parcial, reaplicação e revert de estado adulterado são recusados.
Todos os valores derivados (pesos L1, conjunto de arestas incidentes,
contagens, hashes de saída) são RECALCULADOS e precisam coincidir com o
manifesto.

Escrita transacional (não atômica): os três arquivos são trocados um a um sob
um journal durável (``.m3transaction.json``) com os hashes antes/depois.
Exceção tratada -> rollback imediato. Interrupção do processo -> a próxima
execução recusa e ``recover`` restaura o estado anterior (fase PREPARED) ou
conclui a limpeza (fase COMMITTED).
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import os
import sys
from dataclasses import dataclass

TOOL_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(TOOL_DIR, '..', '..'))

NOS = 'assets/base_espacial/nos.csv'
ARESTAS = 'assets/base_espacial/arestas.csv'
GEOMETRIA = 'assets/base_espacial/arestas_geometria.csv'
FILES = (NOS, ARESTAS, GEOMETRIA)

NOS_COLS = ['id', 'tipo', 'rotulo', 'x', 'y', 'rua', 'avenida', 'id_expositor', 'lado', 'modelo_wc', 'zona']
ARESTAS_COLS = ['id', 'origem', 'destino', 'peso', 'tipo', 'via', 'sentido']
GEOMETRIA_COLS = ['id_aresta', 'ordem', 'x', 'y']
EDGE_IDENTITY = ('origem', 'destino', 'tipo', 'via', 'sentido')

JOURNAL = 'assets/base_espacial/.m3transaction.json'
LOCK = 'assets/base_espacial/.m3lock'
TMP_SUFFIX = '.m3tmp'
BAK_SUFFIX = '.m3bak'
JOURNAL_VERSION = 1
# Rastros de uma transação do apply_m2 (só lidos aqui, nunca escritos).
M2_RESIDUE_NAMES = ('.m2transaction.json', '.m2transaction.json.tmp')
M2_RESIDUE_SUFFIXES = ('.m2tmp', '.m2bak', '.m2restore')

BASELINE = 'BASELINE'
APLICADO = 'APLICADO'

# Ponto de falha simulada (só testes). Levanta BaseException: atravessa o
# rollback de exceção tratada, como um processo morto.
CRASH_AT = None


class CampaignError(Exception):
    """Recusa fail-closed: nada foi escrito por esta chamada."""


class SimulatedCrash(BaseException):
    pass


def _crashpoint(name: str) -> None:
    if CRASH_AT == name:
        raise SimulatedCrash(name)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------------------
# Números: formato da base preservado
# ---------------------------------------------------------------------------
def fmt_like(previous: str, value: float) -> str:
    """Formata [value] no mesmo estilo do valor que substitui: inteiro sem ponto
    ('174' -> '217') ou decimal com ponto ('87.0' -> '130.0', '70.5' -> '81.5')."""
    value = round(value, 1)
    if '.' in previous:
        return str(float(value))
    if not float(value).is_integer():
        raise CampaignError('valor %r não é inteiro, mas o anterior (%r) era' % (value, previous))
    return str(int(value))


def fmt_coord(value: float) -> str:
    """Coordenada do traçado gerado: inteiro sem ponto, senão decimal curto."""
    f = float(value)
    return str(int(f)) if f.is_integer() else repr(f)


def l1(points) -> float:
    return sum(abs(b[0] - a[0]) + abs(b[1] - a[1]) for a, b in zip(points, points[1:]))


def orthogonal(points) -> bool:
    return all(a[0] == b[0] or a[1] == b[1] for a, b in zip(points, points[1:]))


# ---------------------------------------------------------------------------
# CSV: leitura e reescrita restrita às linhas e campos-alvo
# ---------------------------------------------------------------------------
def _check_crlf(data: bytes, rel: str) -> None:
    if not data.endswith(b'\r\n') or data.count(b'\n') != data.count(b'\r\n') \
            or data.count(b'\r') != data.count(b'\r\n'):
        raise CampaignError('%s: terminador de linha diferente de CRLF' % rel)


def parse_csv(data: bytes, cols: list, rel: str) -> dict:
    _check_crlf(data, rel)
    reader = csv.DictReader(io.StringIO(data.decode('utf-8'), newline=''))
    if reader.fieldnames != cols:
        raise CampaignError('%s: cabeçalho inesperado %s' % (rel, reader.fieldnames))
    out = {}
    for row in reader:
        key = row[cols[0]]
        if key in out:
            raise CampaignError('%s: id repetido %s' % (rel, key))
        out[key] = row
    return out


def _ser(fields) -> str:
    buf = io.StringIO()
    csv.writer(buf, lineterminator='').writerow(fields)
    return buf.getvalue()


def rewrite_csv(data: bytes, cols: list, changes: dict, rel: str) -> bytes:
    """changes: id -> {campo: (antes, depois)}. Só as linhas-alvo são reescritas e,
    nelas, só os campos-alvo; todo o resto do arquivo é mantido byte a byte."""
    _check_crlf(data, rel)
    lines = data[:-2].split(b'\r\n')
    if next(csv.reader([lines[0].decode('utf-8')])) != cols:
        raise CampaignError('%s: cabeçalho inesperado' % rel)
    seen = set()
    for i in range(1, len(lines)):
        text = lines[i].decode('utf-8')
        key = text.split(',', 1)[0]
        if key not in changes:
            continue
        if key in seen:
            raise CampaignError('%s: id repetido %s' % (rel, key))
        seen.add(key)
        fields = next(csv.reader([text]))
        if _ser(fields) != text:
            raise CampaignError('%s: linha %s não reproduz os próprios bytes' % (rel, key))
        for campo, (before, after) in changes[key].items():
            j = cols.index(campo)
            if fields[j] != before:
                raise CampaignError('%s: %s.%s = %r, esperado %r' % (rel, key, campo, fields[j], before))
            fields[j] = after
        lines[i] = _ser(fields).encode('utf-8')
    if seen != set(changes):
        raise CampaignError('%s: ids-alvo ausentes %s' % (rel, sorted(set(changes) - seen)))
    return b'\r\n'.join(lines) + b'\r\n'


def geometry_csv(records: list) -> bytes:
    """``arestas_geometria.csv`` gerado: cabeçalho e, por aresta (em ordem de id),
    os pontos intermediários na ordem canônica origem -> destino."""
    lines = [','.join(GEOMETRIA_COLS)]
    for rec in sorted(records, key=lambda r: r['id']):
        for ordem, (x, y) in enumerate(rec['geometria'], start=1):
            lines.append('%s,%d,%s,%s' % (rec['id'], ordem, fmt_coord(x), fmt_coord(y)))
    return ('\r\n'.join(lines) + '\r\n').encode('utf-8')


# ---------------------------------------------------------------------------
# Manifesto
# ---------------------------------------------------------------------------
MANIFEST_KEYS = {'campanha', 'versao', 'descricao', 'convencao_coordenadas', 'regra_peso',
                 'baseline', 'saida', 'nos', 'arestas', 'arestas_incidentes_sem_alteracao',
                 'protegidos', 'contagens', 'evidencias'}
COUNT_KEYS = {'cruzamentos', 'pontos_aproximacao', 'arestas_incidentes', 'pesos_alterados',
              'pesos_corredor', 'pesos_acesso', 'arestas_com_geometria'}
# Chaves opcionais (campanhas encadeadas, Fase 5.1A em diante). Um manifesto
# sem elas se comporta exatamente como antes.
OPTIONAL_KEYS = {'geometria_herdada', 'arestas_incidentes_peso_mantido'}
# Contagem opcional: nós CONTROLE movidos junto com o cruzamento em que estão
# (sem a chave, mover um CONTROLE é recusado).
OPTIONAL_COUNT_KEYS = {'controles'}


def load_manifest(path: str) -> dict:
    if not os.path.isabs(path) and not os.path.exists(path):
        path = os.path.join(TOOL_DIR, path)
    with open(path, encoding='utf-8') as f:
        man = json.load(f)
    validate_manifest(man)
    return man


def validate_manifest(man: dict) -> None:
    """Forma do manifesto: chaves, ids únicos, coerência interna. Os valores
    derivados são conferidos depois, contra a base (``derive``)."""
    def need(cond, msg):
        if not cond:
            raise CampaignError('manifesto: ' + msg)

    need(isinstance(man, dict) and MANIFEST_KEYS <= set(man) <= MANIFEST_KEYS | OPTIONAL_KEYS,
         'chaves %s' % sorted((set(man) - OPTIONAL_KEYS) ^ MANIFEST_KEYS) if isinstance(man, dict)
         else 'não é objeto')
    for side in ('baseline', 'saida'):
        need(set(man[side].get('sha256', {})) == set(FILES), '%s.sha256 precisa cobrir %s' % (side, FILES))
    need(man['baseline']['sha256'] != man['saida']['sha256'], 'baseline e saída idênticas')
    need(COUNT_KEYS <= set(man['contagens']) <= COUNT_KEYS | OPTIONAL_COUNT_KEYS,
         'contagens %s' % sorted((set(man['contagens']) - OPTIONAL_COUNT_KEYS) ^ COUNT_KEYS))

    node_ids = [n['id'] for n in man['nos']]
    need(len(node_ids) == len(set(node_ids)), 'nó repetido')
    for n in man['nos']:
        need(set(n) == {'id', 'identidade', 'y_antes', 'y_depois', 'justificativa'}, 'nó %s com chaves erradas' % n['id'])
        need(set(n['identidade']) == set(NOS_COLS) - {'id', 'y'}, 'nó %s: identidade incompleta' % n['id'])
        need(n['y_antes'] != n['y_depois'], 'nó %s sem mudança' % n['id'])
        need(n['justificativa'].strip() != '', 'nó %s sem justificativa' % n['id'])

    edge_ids = [e['id'] for e in man['arestas']]
    need(len(edge_ids) == len(set(edge_ids)), 'aresta repetida')
    for e in man['arestas']:
        need(set(e) == {'id', 'identidade', 'peso_antes', 'peso_depois', 'geometria', 'justificativa'},
             'aresta %s com chaves erradas' % e['id'])
        need(set(e['identidade']) == set(EDGE_IDENTITY), 'aresta %s: identidade incompleta' % e['id'])
        need(e['peso_antes'] != e['peso_depois'], 'aresta %s sem mudança de peso' % e['id'])
        need(all(isinstance(p, list) and len(p) == 2 for p in e['geometria']), 'aresta %s: geometria' % e['id'])
        need(e['justificativa'].strip() != '', 'aresta %s sem justificativa' % e['id'])

    unchanged = [e['id'] for e in man['arestas_incidentes_sem_alteracao']]
    need(len(unchanged) == len(set(unchanged)), 'incidente sem alteração repetida')
    need(not set(unchanged) & set(edge_ids), 'aresta ao mesmo tempo alterada e sem alteração')
    for e in man['arestas_incidentes_sem_alteracao']:
        need(set(e) == {'id', 'identidade', 'peso'}, 'incidente %s com chaves erradas' % e['id'])

    inherited = [e['id'] for e in man.get('geometria_herdada', [])]
    need(len(inherited) == len(set(inherited)), 'geometria herdada repetida')
    for e in man.get('geometria_herdada', []):
        need(set(e) == {'id', 'identidade', 'geometria'}, 'herdada %s com chaves erradas' % e['id'])
        need(set(e['identidade']) == set(EDGE_IDENTITY), 'herdada %s: identidade incompleta' % e['id'])
        need(e['geometria'] and all(isinstance(p, list) and len(p) == 2 for p in e['geometria']),
             'herdada %s: geometria' % e['id'])
    need(not set(inherited) & set(edge_ids), 'aresta com geometria herdada redefinida no delta')

    kept = [e['id'] for e in man.get('arestas_incidentes_peso_mantido', [])]
    need(len(kept) == len(set(kept)), 'incidente de peso mantido repetida')
    need(not set(kept) & (set(edge_ids) | set(unchanged)), 'aresta de peso mantido também em outra lista')
    for e in man.get('arestas_incidentes_peso_mantido', []):
        need(set(e) == {'id', 'identidade', 'peso', 'justificativa'}, 'peso mantido %s com chaves erradas' % e['id'])
        need(e['justificativa'].strip() != '', 'peso mantido %s sem justificativa' % e['id'])

    prot = man['protegidos']
    need(set(prot) == {'nos', 'arestas'}, 'protegidos precisa de nos e arestas')
    need(not set(prot['nos']) & set(node_ids), 'nó protegido no delta')
    need(not set(prot['arestas']) & (set(edge_ids) | set(unchanged) | set(kept)), 'aresta protegida no delta')


# ---------------------------------------------------------------------------
# Estado
# ---------------------------------------------------------------------------
@dataclass
class Base:
    raw: dict      # rel -> bytes
    nodes: dict
    edges: dict
    geometry: bytes

    @property
    def hashes(self) -> dict:
        return {rel: sha256(self.raw[rel]) for rel in FILES}


def read_files(root: str) -> dict:
    out = {}
    for rel in FILES:
        with open(os.path.join(root, *rel.split('/')), 'rb') as f:
            out[rel] = f.read()
    return out


def parse(raw: dict) -> Base:
    return Base(raw, parse_csv(raw[NOS], NOS_COLS, NOS), parse_csv(raw[ARESTAS], ARESTAS_COLS, ARESTAS),
                raw[GEOMETRIA])


def _side_values(man: dict, side: str):
    """Valores esperados de cada registro no lado 'antes' ou 'depois'. O
    traçado herdado de campanhas anteriores está nos dois lados."""
    ny = {n['id']: n['y_%s' % side] for n in man['nos']}
    ew = {e['id']: e['peso_%s' % side] for e in man['arestas']}
    inherited = list(man.get('geometria_herdada', []))
    own = [e for e in man['arestas'] if e['geometria']] if side == 'depois' else []
    return ny, ew, geometry_csv(inherited + own)


def record_state(man: dict, base: Base) -> dict:
    """Para cada registro autorizado: 'antes', 'depois' ou 'outro'. Também
    confere identidade estrutural, protegidos e incidentes sem alteração —
    qualquer violação é recusa imediata, independente do lado."""
    out = {}
    for n in man['nos']:
        row = base.nodes.get(n['id'])
        if row is None:
            raise CampaignError('nó %s ausente da base' % n['id'])
        for k, v in n['identidade'].items():
            if row[k] != v:
                raise CampaignError('nó %s: identidade estrutural %s=%r, esperado %r' % (n['id'], k, row[k], v))
        out['N:' + n['id']] = ('antes' if row['y'] == n['y_antes'] else
                               'depois' if row['y'] == n['y_depois'] else 'outro')
    for e in man['arestas']:
        row = base.edges.get(e['id'])
        if row is None:
            raise CampaignError('aresta %s ausente da base' % e['id'])
        for k, v in e['identidade'].items():
            if row[k] != v:
                raise CampaignError('aresta %s: identidade estrutural %s=%r, esperado %r' % (e['id'], k, row[k], v))
        out['E:' + e['id']] = ('antes' if row['peso'] == e['peso_antes'] else
                               'depois' if row['peso'] == e['peso_depois'] else 'outro')
    for e in man['arestas_incidentes_sem_alteracao'] + man.get('arestas_incidentes_peso_mantido', []):
        row = base.edges.get(e['id'])
        if row is None or {k: row[k] for k in EDGE_IDENTITY} != e['identidade'] or row['peso'] != e['peso']:
            raise CampaignError('aresta incidente sem alteração %s difere do manifesto' % e['id'])
    for e in man.get('geometria_herdada', []):
        row = base.edges.get(e['id'])
        if row is None or {k: row[k] for k in EDGE_IDENTITY} != e['identidade']:
            raise CampaignError('aresta com geometria herdada %s difere do manifesto' % e['id'])
    for pid, snap in man['protegidos']['nos'].items():
        if base.nodes.get(pid) != snap:
            raise CampaignError('nó protegido %s alterado' % pid)
    for eid, snap in man['protegidos']['arestas'].items():
        if base.edges.get(eid) != snap:
            raise CampaignError('aresta protegida %s alterada' % eid)
    _, _, g_before = _side_values(man, 'antes')
    _, _, g_after = _side_values(man, 'depois')
    out['G:' + GEOMETRIA] = ('antes' if base.geometry == g_before else
                             'depois' if base.geometry == g_after else 'outro')
    return out


def classify(man: dict, base: Base) -> str:
    """BASELINE ou APLICADO, reconhecidos por hash E por registro. Qualquer
    outra coisa é recusada: parcial, adulterado ou desconhecido."""
    states = record_state(man, base)
    sides = set(states.values())
    hashes = base.hashes
    if hashes == man['baseline']['sha256'] and sides == {'antes'}:
        return BASELINE
    if hashes == man['saida']['sha256'] and sides == {'depois'}:
        return APLICADO
    if sides == {'antes', 'depois'} or (len(sides) > 1 and 'outro' not in sides):
        detail = 'estado PARCIAL (%d registros antes, %d depois)' % (
            sum(v == 'antes' for v in states.values()), sum(v == 'depois' for v in states.values()))
    elif 'outro' in sides:
        detail = 'registros com valor fora do manifesto: %s' % sorted(k for k, v in states.items() if v == 'outro')[:10]
    else:
        lado = sides.pop()
        ref = man['baseline' if lado == 'antes' else 'saida']['sha256']
        detail = 'registros no lado %r, mas arquivos com hash inesperado: %s' % (
            lado, sorted(rel for rel in FILES if hashes[rel] != ref[rel]))
    raise CampaignError('estado desconhecido — %s' % detail)


# ---------------------------------------------------------------------------
# Derivação independente (recalcula tudo a partir da base e das decisões)
# ---------------------------------------------------------------------------
def derive(man: dict, before: Base) -> dict:
    """Recalcula, a partir da BASELINE e só das decisões primárias do manifesto
    (novas coordenadas + traçados), tudo o que é derivado: arestas incidentes,
    pesos L1, formato, ortogonalidade e contagens. Exige igualdade com o
    manifesto. Devolve um resumo para o relatório."""
    xy = {k: (float(v['x']), float(v['y'])) for k, v in before.nodes.items()}
    new_xy = dict(xy)
    for n in man['nos']:
        new_xy[n['id']] = (xy[n['id']][0], float(n['y_depois']))
    moved = {n['id'] for n in man['nos']}
    geom = {e['id']: [tuple(map(float, p)) for p in e['geometria']] for e in man['arestas'] if e['geometria']}
    inherited = {e['id']: [tuple(map(float, p)) for p in e['geometria']]
                 for e in man.get('geometria_herdada', [])}
    kept = {e['id']: e for e in man.get('arestas_incidentes_peso_mantido', [])}

    allowed = {'CRUZAMENTO', 'APROXIMACAO'} | ({'CONTROLE'} if 'controles' in man['contagens'] else set())
    for n in moved:
        if before.nodes[n]['tipo'] not in allowed:
            raise CampaignError('nó %s do tipo %s não pode ser movido por este manifesto'
                                % (n, before.nodes[n]['tipo']))

    # Um nó parado que coincidia com um nó movido deixaria de coincidir.
    for pid, p in xy.items():
        if pid not in moved and any(p == xy[m] for m in moved):
            raise CampaignError('nó %s coincide com um nó movido e ficaria para trás' % pid)

    def path(eid, coords, mids=None):
        e = before.edges[eid]
        return [coords[e['origem']]] + (geom.get(eid, []) if mids is None else mids) + [coords[e['destino']]]

    incident = sorted(eid for eid, e in before.edges.items()
                      if e['origem'] in moved or e['destino'] in moved or eid in geom)
    for eid in incident:
        if eid in inherited:
            raise CampaignError('aresta %s tem traçado herdado e seria afetada pelo delta' % eid)
    declared = {e['id']: e for e in man['arestas']}
    unchanged = {e['id'] for e in man['arestas_incidentes_sem_alteracao']}
    if set(incident) != set(declared) | unchanged | set(kept):
        listed = set(declared) | unchanged | set(kept)
        raise CampaignError('arestas incidentes recalculadas diferem do manifesto: faltam %s, sobram %s' % (
            sorted(set(incident) - listed), sorted(listed - set(incident))))

    changed = []
    for eid in incident:
        e = before.edges[eid]
        old = float(e['peso'])
        if eid in kept:
            # Fora da regra L1 já na baseline (ex.: acesso de POI com peso 1):
            # o peso fica como está — corrigi-lo não é desta campanha —, mas o
            # percurso continua precisando ser ortogonal.
            if round(l1(path(eid, xy, [])), 1) == old:
                raise CampaignError('aresta %s segue a regra L1; não é caso de peso mantido' % eid)
            if not orthogonal(path(eid, new_xy)):
                raise CampaignError('aresta %s ficaria diagonal (atravessaria quarteirão): %s'
                                    % (eid, path(eid, new_xy)))
            continue
        if round(l1([xy[e['origem']], xy[e['destino']]]), 1) != old:
            # Na baseline não há traçado. A regra L1 só é imposta às arestas
            # desta campanha, e elas já a seguiam; se não seguirem, a premissa
            # do lote não vale.
            raise CampaignError('aresta %s: peso antes %s não é o L1 das pontas' % (eid, e['peso']))
        if not orthogonal(path(eid, new_xy)):
            raise CampaignError('aresta %s ficaria diagonal (atravessaria quarteirão): %s' % (eid, path(eid, new_xy)))
        new = round(l1(path(eid, new_xy)), 1)
        if new == old:
            if eid in declared:
                raise CampaignError('aresta %s declarada como alterada, mas o peso não muda' % eid)
            continue
        if eid not in declared:
            raise CampaignError('aresta %s muda de peso (%s -> %s) e não está no manifesto' % (eid, old, new))
        d = declared[eid]
        if d['peso_antes'] != e['peso']:
            raise CampaignError('aresta %s: peso_antes %r, base %r' % (eid, d['peso_antes'], e['peso']))
        if d['peso_depois'] != fmt_like(e['peso'], new):
            raise CampaignError('aresta %s: peso_depois %r, L1 recalculado %s' % (eid, d['peso_depois'], fmt_like(e['peso'], new)))
        changed.append((eid, e['tipo'], e['via'], e['origem'], e['destino'], e['peso'], d['peso_depois'], geom.get(eid, [])))

    counts = {
        **({'controles': sum(before.nodes[n]['tipo'] == 'CONTROLE' for n in moved)}
           if 'controles' in man['contagens'] else {}),
        'cruzamentos': sum(before.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moved),
        'pontos_aproximacao': sum(before.nodes[n]['tipo'] == 'APROXIMACAO' for n in moved),
        'arestas_incidentes': len(incident),
        'pesos_alterados': len(changed),
        'pesos_corredor': sum(c[1] == 'CORREDOR' for c in changed),
        'pesos_acesso': sum(c[1] == 'ACESSO' for c in changed),
        'arestas_com_geometria': len(geom),
    }
    if counts != man['contagens']:
        raise CampaignError('contagens recalculadas %s diferem do manifesto %s' % (counts, man['contagens']))
    return {'contagens': counts, 'alteradas': changed, 'incidentes': incident,
            'peso_mantido': sorted(kept)}


# ---------------------------------------------------------------------------
# Transformações puras
# ---------------------------------------------------------------------------
def _node_changes(man, a, b):
    return {n['id']: {'y': (n['y_%s' % a], n['y_%s' % b])} for n in man['nos']}


def _edge_changes(man, a, b):
    return {e['id']: {'peso': (e['peso_%s' % a], e['peso_%s' % b])} for e in man['arestas']}


def build(man: dict, base: Base, direction: str) -> dict:
    """Bytes do estado de destino: 'apply' (antes -> depois) ou 'revert'."""
    a, b = ('antes', 'depois') if direction == 'apply' else ('depois', 'antes')
    _, _, geom = _side_values(man, b)
    return {
        NOS: rewrite_csv(base.raw[NOS], NOS_COLS, _node_changes(man, a, b), NOS),
        ARESTAS: rewrite_csv(base.raw[ARESTAS], ARESTAS_COLS, _edge_changes(man, a, b), ARESTAS),
        GEOMETRIA: geom,
    }


def check_only_targets(man: dict, old: Base, new: Base) -> None:
    """Nada fora do delta mudou: mesmas linhas, mesmos ids, e nas linhas-alvo
    só o campo autorizado."""
    if list(old.nodes) != list(new.nodes) or list(old.edges) != list(new.edges):
        raise CampaignError('conjunto ou ordem de ids mudou')
    tn = {n['id'] for n in man['nos']}
    te = {e['id'] for e in man['arestas']}
    for k in old.nodes:
        diff = {c for c in NOS_COLS if old.nodes[k][c] != new.nodes[k][c]}
        if diff - ({'y'} if k in tn else set()):
            raise CampaignError('nó %s: campos não autorizados alterados %s' % (k, sorted(diff)))
    for k in old.edges:
        diff = {c for c in ARESTAS_COLS if old.edges[k][c] != new.edges[k][c]}
        if diff - ({'peso'} if k in te else set()):
            raise CampaignError('aresta %s: campos não autorizados alterados %s' % (k, sorted(diff)))
    for rel in (NOS, ARESTAS):
        lo, ln = old.raw[rel].split(b'\r\n'), new.raw[rel].split(b'\r\n')
        targets = tn if rel == NOS else te
        for x, y in zip(lo, ln):
            if x != y and x.split(b',', 1)[0].decode('utf-8') not in targets:
                raise CampaignError('%s: linha fora do delta alterada' % rel)


@dataclass
class Plan:
    man: dict
    root: str
    operation: str          # 'apply' | 'revert'
    before: Base
    after: Base
    summary: dict


def prepare(man: dict, root: str, operation: str) -> Plan:
    """Valida o estado inteiro e calcula o resultado — sem escrever nada."""
    assert operation in ('apply', 'revert')
    check_no_residues(root)
    cur = parse(read_files(root))
    state = classify(man, cur)
    if operation == 'apply' and state == APLICADO:
        raise CampaignError('campanha %s já aplicada — reaplicação recusada' % man['campanha'])
    if operation == 'revert' and state == BASELINE:
        raise CampaignError('campanha %s não está aplicada — nada a reverter' % man['campanha'])
    new = parse(build(man, cur, operation))
    check_only_targets(man, cur, new)
    expected = man['saida' if operation == 'apply' else 'baseline']['sha256']
    if new.hashes != expected:
        raise CampaignError('resultado com hash diferente do manifesto: %s' % sorted(
            rel for rel in FILES if new.hashes[rel] != expected[rel]))
    if classify(man, new) != (APLICADO if operation == 'apply' else BASELINE):
        raise CampaignError('resultado não reconhecido')
    baseline = cur if operation == 'apply' else new
    summary = derive(man, baseline)
    return Plan(man, root, operation, cur, new, summary)


# ---------------------------------------------------------------------------
# Transação
# ---------------------------------------------------------------------------
def _abs(root, rel):
    return os.path.join(root, *rel.split('/'))


def residues(root: str) -> list:
    out = []
    for rel in (JOURNAL, JOURNAL + '.tmp', LOCK):
        if os.path.exists(_abs(root, rel)):
            out.append(rel)
    for rel in FILES:
        for s in (TMP_SUFFIX, BAK_SUFFIX):
            if os.path.exists(_abs(root, rel) + s):
                out.append(rel + s)
    assets = _abs(root, 'assets/base_espacial')
    for name in sorted(os.listdir(assets)):
        if name in M2_RESIDUE_NAMES or name.endswith(M2_RESIDUE_SUFFIXES):
            out.append('assets/base_espacial/' + name + ' (M2)')
    return out


def check_no_residues(root: str) -> None:
    res = residues(root)
    if res:
        raise CampaignError('transação pendente ou resíduo (%s) — execute recover' % ', '.join(res))


def _write_durable(path: str, data: bytes) -> None:
    with open(path, 'wb') as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def _read(path: str) -> bytes:
    with open(path, 'rb') as f:
        return f.read()


def _save_journal(root: str, content: dict) -> None:
    tmp = _abs(root, JOURNAL) + '.tmp'
    _write_durable(tmp, json.dumps(content, indent=1, sort_keys=True).encode('utf-8'))
    os.replace(tmp, _abs(root, JOURNAL))


def _acquire_lock(root: str) -> None:
    try:
        fd = os.open(_abs(root, LOCK), os.O_CREAT | os.O_EXCL | os.O_WRONLY)
    except FileExistsError:
        raise CampaignError('outra operação em andamento (%s existe) — se nenhuma estiver rodando, '
                            'confira a base e remova o arquivo manualmente' % LOCK)
    with os.fdopen(fd, 'w') as f:
        f.write(str(os.getpid()))


def _release_lock(root: str) -> None:
    try:
        os.remove(_abs(root, LOCK))
    except FileNotFoundError:
        pass


def _cleanup(root: str) -> None:
    for rel in FILES:
        for s in (TMP_SUFFIX, BAK_SUFFIX):
            p = _abs(root, rel) + s
            if os.path.exists(p):
                os.remove(p)
    for rel in (JOURNAL + '.tmp', JOURNAL):
        p = _abs(root, rel)
        if os.path.exists(p):
            os.remove(p)


def _rollback(root: str, journal: dict) -> None:
    """Devolve cada arquivo ao 'antes'. Só restaura o que reconhece: o oficial
    precisa estar no 'antes' (nada a fazer) ou no 'depois' (restaura do backup,
    que precisa ter o hash 'antes'). Qualquer outra coisa é conflito: nada é
    sobrescrito e o journal fica para intervenção."""
    plan = []
    for f in journal['arquivos']:
        p = _abs(root, f['arquivo'])
        cur = sha256(_read(p)) if os.path.exists(p) else None
        if cur == f['antes']:
            continue
        if cur != f['depois']:
            raise CampaignError('conflito: %s com hash %s (nem antes nem depois) — journal preservado'
                                % (f['arquivo'], cur))
        bak = p + BAK_SUFFIX
        if not os.path.exists(bak) or sha256(_read(bak)) != f['antes']:
            raise CampaignError('backup de %s ausente ou adulterado — journal preservado' % f['arquivo'])
        plan.append((bak, p))
    for bak, p in plan:
        tmp = p + TMP_SUFFIX
        _write_durable(tmp, _read(bak))
        os.replace(tmp, p)
    _cleanup(root)


def commit(plan: Plan) -> None:
    """Grava o plano: temporários e backups duráveis, journal PREPARED, trocas
    um a um com conferência, COMMITTED, limpeza."""
    root = plan.root
    _acquire_lock(root)
    try:
        check_no_residues_except_lock(root)
        cur = read_files(root)
        if {rel: sha256(cur[rel]) for rel in FILES} != plan.before.hashes:
            raise CampaignError('a base mudou depois da validação — nada foi escrito')
        journal = {
            'versao': JOURNAL_VERSION, 'campanha': plan.man['campanha'], 'operacao': plan.operation,
            'fase': 'PREPARED',
            'arquivos': [{'arquivo': rel, 'antes': plan.before.hashes[rel], 'depois': plan.after.hashes[rel]}
                         for rel in FILES],
        }
        for rel in FILES:
            _write_durable(_abs(root, rel) + TMP_SUFFIX, plan.after.raw[rel])
            _write_durable(_abs(root, rel) + BAK_SUFFIX, cur[rel])
        _save_journal(root, journal)
        _crashpoint('prepared')
        try:
            for i, rel in enumerate(FILES):
                p = _abs(root, rel)
                if sha256(_read(p)) != plan.before.hashes[rel]:
                    raise CampaignError('%s alterado durante a transação' % rel)
                os.replace(p + TMP_SUFFIX, p)
                _crashpoint('troca_%d' % i)
            if {rel: sha256(_read(_abs(root, rel))) for rel in FILES} != plan.after.hashes:
                raise CampaignError('resultado gravado difere do plano')
        except Exception:
            _rollback(root, journal)
            raise
        journal['fase'] = 'COMMITTED'
        _save_journal(root, journal)
        _crashpoint('committed')
        _cleanup(root)
    finally:
        _release_lock(root)


def check_no_residues_except_lock(root: str) -> None:
    res = [r for r in residues(root) if r != LOCK]
    if res:
        raise CampaignError('resíduo de transação (%s) — execute recover' % ', '.join(res))


def recover(root: str = PROJECT_ROOT) -> str:
    """Resolve uma transação interrompida: PREPARED -> volta ao 'antes';
    COMMITTED -> confere o 'depois' e limpa. Sem journal, só aceita limpar
    temporários/backups/lock se os oficiais não forem tocados."""
    jp = _abs(root, JOURNAL)
    if not os.path.exists(jp):
        res = residues(root)
        if any('(M2)' in r for r in res):
            raise CampaignError('resíduo do apply_m2 — use apply_m2.py --recover')
        if not res:
            return 'nada a recuperar'
        if any(r.startswith(JOURNAL) for r in res):
            raise CampaignError('journal temporário sem journal — intervenção manual')
        _cleanup(root)
        _release_lock(root)
        return 'resíduos sem journal removidos (oficiais intocados): %s' % ', '.join(res)
    try:
        journal = json.loads(_read(jp).decode('utf-8'))
        assert journal['versao'] == JOURNAL_VERSION and journal['fase'] in ('PREPARED', 'COMMITTED')
        assert [f['arquivo'] for f in journal['arquivos']] == list(FILES)
    except Exception as exc:  # noqa: BLE001
        raise CampaignError('journal ilegível — intervenção manual (%s)' % exc)
    if journal['fase'] == 'COMMITTED':
        for f in journal['arquivos']:
            if sha256(_read(_abs(root, f['arquivo']))) != f['depois']:
                raise CampaignError('COMMITTED, mas %s não está no estado gravado' % f['arquivo'])
        _cleanup(root)
        _release_lock(root)
        return 'transação COMMITTED concluída (limpeza)'
    _rollback(root, journal)
    _release_lock(root)
    return 'transação PREPARED desfeita: arquivos de volta ao estado anterior'


# ---------------------------------------------------------------------------
# Relatório e CLI
# ---------------------------------------------------------------------------
def render(plan: Plan, written: bool) -> str:
    s = plan.summary
    out = ['Campanha %s — %s (%s)' % (plan.man['campanha'], plan.operation,
                                      'GRAVADO' if written else 'dry-run, nada escrito')]
    out.append('Contagens recalculadas: %s' % json.dumps(s['contagens'], sort_keys=True))
    out.append('Arestas com peso alterado (%d):' % len(s['alteradas']))
    for eid, tipo, via, a, b, p0, p1, g in s['alteradas']:
        out.append('  %s %-8s %-10s %s -> %s  %s -> %s%s' % (
            eid, tipo, via, a, b, p0, p1, ('  traçado %s' % g) if g else ''))
    for rel in FILES:
        out.append('  %s  %s -> %s' % (rel, plan.before.hashes[rel][:16], plan.after.hashes[rel][:16]))
    return '\n'.join(out) + '\n'


def status(man: dict, root: str) -> str:
    check_no_residues(root)
    return classify(man, parse(read_files(root)))


def validate(man: dict, root: str) -> dict:
    """Estado reconhecido + derivação completa contra a baseline (a atual, ou a
    reconstruída pelo revert puro em memória)."""
    st = status(man, root)
    cur = parse(read_files(root))
    baseline = cur if st == BASELINE else parse(build(man, cur, 'revert'))
    if baseline.hashes != man['baseline']['sha256']:
        raise CampaignError('baseline reconstruída com hash diferente do manifesto')
    return {'estado': st, **derive(man, baseline)}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='Campanhas geométricas da base operacional.')
    ap.add_argument('comando', choices=('status', 'validate', 'apply', 'revert', 'recover'))
    ap.add_argument('manifesto', nargs='?')
    ap.add_argument('--write', action='store_true', help='grava (apply/revert); sem ele é dry-run')
    ap.add_argument('--raiz', default=PROJECT_ROOT, help=argparse.SUPPRESS)
    args = ap.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):
        if stream.encoding and stream.encoding.lower() != 'utf-8':
            stream.reconfigure(encoding='utf-8')
    try:
        if args.comando == 'recover':
            if args.manifesto or args.write:
                print('Recusado: recover não recebe manifesto nem --write.', file=sys.stderr)
                return 2
            print(recover(args.raiz))
            return 0
        if not args.manifesto:
            print('Recusado: %s exige o manifesto.' % args.comando, file=sys.stderr)
            return 2
        if args.write and args.comando not in ('apply', 'revert'):
            print('Recusado: --write só vale para apply/revert.', file=sys.stderr)
            return 2
        man = load_manifest(args.manifesto)
        if args.comando == 'status':
            print('%s: %s' % (man['campanha'], status(man, args.raiz)))
            return 0
        if args.comando == 'validate':
            r = validate(man, args.raiz)
            print('%s: %s; derivação conferida: %s' % (man['campanha'], r['estado'],
                                                       json.dumps(r['contagens'], sort_keys=True)))
            return 0
        plan = prepare(man, args.raiz, args.comando)
        if args.write:
            commit(plan)
        sys.stdout.write(render(plan, args.write))
        return 0
    except CampaignError as exc:
        print('RECUSADO (nada foi escrito por esta chamada): %s' % exc, file=sys.stderr)
        return 3


if __name__ == '__main__':
    sys.exit(main())
