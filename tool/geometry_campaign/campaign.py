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
Um traçado herdado só muda se for declarado em ``geometria_herdada_alterada``
com o valor ANTES (conferido na baseline) e o DEPOIS (lista vazia = remoção):
apply exige o antes, revert exige o depois, e a derivação recalcula o peso pelo
percurso de cada lado (Fase 5.1B). A ancestralidade é conferida pelos hashes:
baseline igual à saída de uma campanha conhecida exige ``campanha_anterior``
coerente; só a ``BASELINE_INICIAL`` dispensa o campo.

Topologia (F5.1B.1): um nó pode mudar de x (``x_antes``/``x_depois``); arestas
são removidas e adicionadas com a LINHA INTEIRA do CSV (``arestas_removidas`` /
``arestas_adicionadas``, arquivo em ordem de id, revert byte a byte); um nó
parado só deixa de coincidir com um movido se declarado em ``desempilhados``; e
aresta de comprimento 0 (ponto empilhado) só com ``arestas_empilhadas`` (peso 1).
Nós também entram e saem com a linha inteira (``nos_adicionados`` /
``nos_removidos``); o ``lado`` cadastrado muda no nó e, igual, em
``referencias_ponto.csv`` (``referencias_alteradas`` — o 4º arquivo, coberto por
hash só nessa campanha; ou ``referencias_intactas``, que o cobre sem mudá-lo —
mesmo hash na baseline e na saída). Antes de qualquer escrita, a base resultante inteira
passa pelo esquema do importador do app (``check_schema``).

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
# Quarto arquivo, só para a campanha que muda o `lado` cadastrado de um ponto
# (é o que o app lê para dizer o lado do stand na chegada). Uma campanha que
# não o declara não o toca (e ele precisa ficar idêntico).
REFERENCIAS = 'assets/base_espacial/referencias_ponto.csv'
ALL_FILES = FILES + (REFERENCIAS,)

NOS_COLS = ['id', 'tipo', 'rotulo', 'x', 'y', 'rua', 'avenida', 'id_expositor', 'lado', 'modelo_wc', 'zona']
ARESTAS_COLS = ['id', 'origem', 'destino', 'peso', 'tipo', 'via', 'sentido']
GEOMETRIA_COLS = ['id_aresta', 'ordem', 'x', 'y']
EDGE_IDENTITY = ('origem', 'destino', 'tipo', 'via', 'sentido')
REFERENCIAS_COLS = ['id_no', 'id_ponto', 'id_expositor', 'via', 'lado', 'rotulo_app']

# Esquema aceito pelo importador do app (base_espacial_types.dart e
# BaseEspacialImporter.directionOf): conferido no manifesto e em TODA a base
# resultante antes de qualquer escrita.
NODE_TYPES = {'APROXIMACAO', 'CRUZAMENTO', 'POI_WC', 'POI', 'CONTROLE'}
EDGE_TYPES = {'ACESSO', 'CORREDOR', 'ACESSO_WC', 'ACESSO_POI', 'PORTAO'}
SENTIDOS = {'bidirecional', 'a_b', 'origem_destino', 'b_a', 'destino_origem'}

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

# Única baseline que pode existir sem ``campanha_anterior``: a raiz da cadeia,
# pós-M2 (commit af1e402) com ``arestas_geometria.csv`` só com o cabeçalho
# (M3.2.3A) — a baseline da M3.2.3B. Toda outra baseline é a saída de uma
# campanha conhecida e precisa declará-la (ver ``check_ancestry``).
BASELINE_INICIAL = {
    NOS: '8fe5da2284fde3ee09eeeae68f5de6e5252e22fd7f3579b98079f613c7951135',
    ARESTAS: '10096e7c746a22fd983cd82d7675641a585795c1e65798fd8a27ef6588f22739',
    GEOMETRIA: '2718457c92dfca13a5f24a148f795c2262c0c7ce95f6a9d47328bb87765e2791',
}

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
OPTIONAL_KEYS = {'geometria_herdada', 'arestas_incidentes_peso_mantido',
                 'geometria_herdada_alterada', 'protegidos_movidos',
                 # Topologia (F5.1B.1): arestas removidas/adicionadas com a linha
                 # inteira, nós parados que deixam de coincidir com um movido, e
                 # arestas que ficam com comprimento zero (peso 1, ponto empilhado).
                 'arestas_removidas', 'arestas_adicionadas', 'desempilhados', 'arestas_empilhadas',
                 # Nós adicionados/removidos com a linha inteira; lado cadastrado
                 # (nos.csv) espelhado em referencias_ponto.csv.
                 'nos_adicionados', 'nos_removidos', 'referencias_alteradas',
                 # F5.1C.2: campanha encadeada sobre uma baseline de quatro
                 # arquivos que NÃO muda referencias_ponto.csv, mas o cobre por
                 # hash (mesmo valor na baseline e na saída) — é o que permite
                 # certificar o APK com os quatro hashes.
                 'referencias_intactas',
                 # F5.1C.2: suspensão pontual da proteção de uma aresta, só para
                 # mudar o peso nesta campanha; a proteção volta nas seguintes
                 # com o snapshot depois (inherited_protection).
                 'protecao_suspensa'}
# Contagens opcionais. 'controles' / 'pois': permitem mover nós CONTROLE /
# POI e POI_WC (sem a chave, movê-los é recusado). 'geometrias_redefinidas' /
# 'geometrias_removidas': obrigatórias quando há geometria herdada alterada.
OPTIONAL_COUNT_KEYS = {'controles', 'pois', 'geometrias_redefinidas', 'geometrias_removidas',
                       'arestas_removidas', 'arestas_adicionadas', 'deslocamentos_x',
                       'nos_adicionados', 'nos_removidos', 'lados_alterados'}
NODE_KEYS = {'id', 'identidade', 'y_antes', 'y_depois', 'justificativa'}
NODE_X_KEYS = {'x_antes', 'x_depois'}  # opcionais: o nó também muda de x (F5.1B.1)
NODE_LADO_KEYS = {'lado_antes', 'lado_depois'}  # opcionais: muda o lado cadastrado


def _com_x(n: dict) -> bool:
    return 'x_antes' in n or 'x_depois' in n


def _com_lado(n: dict) -> bool:
    return 'lado_antes' in n or 'lado_depois' in n


def _pos(n: dict, side: str) -> tuple:
    """Estado declarado de um nó do delta: (x ou None, y, lado ou None)."""
    return (n['x_%s' % side] if _com_x(n) else None, n['y_%s' % side],
            n['lado_%s' % side] if _com_lado(n) else None)


def _row_pos(row: dict, n: dict) -> tuple:
    return (row['x'] if _com_x(n) else None, row['y'], row['lado'] if _com_lado(n) else None)


def files_of(man: dict) -> tuple:
    """Arquivos que esta campanha cobre (os três de sempre, mais as
    referências quando ela altera o lado cadastrado)."""
    return tuple(rel for rel in ALL_FILES if rel in man['baseline']['sha256'])


def _core(hashes: dict) -> dict:
    """Só os três arquivos da malha: a identidade de um estado da cadeia."""
    return {rel: hashes.get(rel) for rel in FILES}


def _node_row_problems(row: dict) -> list:
    out = []
    if not isinstance(row, dict) or list(row) != NOS_COLS:
        return ['colunas %s' % (list(row) if isinstance(row, dict) else row)]
    if not all(isinstance(v, str) for v in row.values()):
        return ['valores não textuais']
    if not row['id'].strip():
        out.append('id vazio')
    if row['tipo'] not in NODE_TYPES:
        out.append('tipo de nó %r fora de %s' % (row['tipo'], sorted(NODE_TYPES)))
    for k in ('x', 'y'):
        try:
            float(row[k])
        except ValueError:
            out.append('%s não numérico %r' % (k, row[k]))
    return out


def _edge_row_problems(row: dict) -> list:
    out = []
    if not isinstance(row, dict) or list(row) != ARESTAS_COLS:
        return ['colunas %s' % (list(row) if isinstance(row, dict) else row)]
    if not all(isinstance(v, str) for v in row.values()):
        return ['valores não textuais']
    for k in ('id', 'origem', 'destino'):
        if not row[k].strip():
            out.append('%s vazio' % k)
    if row['tipo'] not in EDGE_TYPES:
        out.append('tipo de aresta %r fora de %s' % (row['tipo'], sorted(EDGE_TYPES)))
    if row['sentido'].lower() not in SENTIDOS:
        out.append('sentido %r fora de %s' % (row['sentido'], sorted(SENTIDOS)))
    if row['tipo'] != 'PORTAO' and not row['via'].strip():
        out.append('via vazia')
    try:
        if not float(row['peso']) > 0:
            out.append('peso não positivo %r' % row['peso'])
    except ValueError:
        out.append('peso não numérico %r' % row['peso'])
    if row['origem'] == row['destino']:
        out.append('laço (origem = destino)')
    return out


def check_schema(base: 'Base') -> None:
    """Toda a base resultante dentro do esquema que o app importa: tipos,
    sentidos, pesos, campos obrigatórios e extremos existentes. Chamada antes
    de qualquer escrita (prepare)."""
    for nid, row in base.nodes.items():
        p = _node_row_problems(dict(row))
        if p:
            raise CampaignError('esquema: nó %s: %s' % (nid, '; '.join(p)))
    for eid, row in base.edges.items():
        p = _edge_row_problems(dict(row))
        if p:
            raise CampaignError('esquema: aresta %s: %s' % (eid, '; '.join(p)))
        for k in ('origem', 'destino'):
            if row[k] not in base.nodes:
                raise CampaignError('esquema: aresta %s: %s %s inexistente' % (eid, k, row[k]))
NODE_TYPES_BY_COUNT = {'controles': {'CONTROLE'}, 'pois': {'POI', 'POI_WC'}}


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
    com_refs = bool(man.get('referencias_alteradas'))
    intactas = man.get('referencias_intactas')
    need(intactas in (None, True), 'referencias_intactas só aceita true')
    need(not (intactas and com_refs), 'referencias_intactas e referencias_alteradas são exclusivas')
    esperados = set(ALL_FILES) if com_refs or intactas else set(FILES)
    for side in ('baseline', 'saida'):
        need(set(man[side].get('sha256', {})) == esperados,
             '%s.sha256 precisa cobrir exatamente %s' % (side, sorted(esperados)))
    if intactas:
        need(man['baseline']['sha256'][REFERENCIAS] == man['saida']['sha256'][REFERENCIAS],
             'referencias_intactas: referencias_ponto.csv precisa ter o mesmo hash na baseline e na saída')
    need(man['baseline']['sha256'] != man['saida']['sha256'], 'baseline e saída idênticas')
    need(COUNT_KEYS <= set(man['contagens']) <= COUNT_KEYS | OPTIONAL_COUNT_KEYS,
         'contagens %s' % sorted((set(man['contagens']) - OPTIONAL_COUNT_KEYS) ^ COUNT_KEYS))

    node_ids = [n['id'] for n in man['nos']]
    need(len(node_ids) == len(set(node_ids)), 'nó repetido')
    for n in man['nos']:
        com_x, com_lado = _com_x(n), _com_lado(n)
        need(set(n) == NODE_KEYS | (NODE_X_KEYS if com_x else set()) | (NODE_LADO_KEYS if com_lado else set()),
             'nó %s com chaves erradas' % n['id'])
        need(set(n['identidade']) == set(NOS_COLS) - {'id', 'y'} - ({'x'} if com_x else set())
             - ({'lado'} if com_lado else set()),
             'nó %s: identidade incompleta' % n['id'])
        need(_pos(n, 'antes') != _pos(n, 'depois'), 'nó %s sem mudança' % n['id'])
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

    # Traçado herdado alterado: antes (como está na baseline) e depois.
    altered = man.get('geometria_herdada_alterada', [])
    alt_ids = [e['id'] for e in altered]
    need(len(alt_ids) == len(set(alt_ids)), 'geometria herdada alterada repetida')
    need(not set(alt_ids) & set(inherited), 'aresta ao mesmo tempo herdada intacta e alterada')
    own = {e['id']: e for e in man['arestas']}
    for e in altered:
        need(set(e) == {'id', 'identidade', 'antes', 'depois', 'justificativa'},
             'alterada %s com chaves erradas' % e['id'])
        need(set(e['identidade']) == set(EDGE_IDENTITY), 'alterada %s: identidade incompleta' % e['id'])
        need(e['antes'] and all(isinstance(p, list) and len(p) == 2 for p in e['antes']),
             'alterada %s: antes precisa ser o traçado herdado (não vazio)' % e['id'])
        need(all(isinstance(p, list) and len(p) == 2 for p in e['depois']), 'alterada %s: depois' % e['id'])
        need(e['antes'] != e['depois'], 'alterada %s sem mudança' % e['id'])
        need(e['justificativa'].strip() != '', 'alterada %s sem justificativa' % e['id'])
        if e['id'] in own:
            need(own[e['id']]['geometria'] == e['depois'],
                 'alterada %s: geometria da aresta difere do depois' % e['id'])
    if altered:
        need({'geometrias_redefinidas', 'geometrias_removidas'} <= set(man['contagens']),
             'geometria herdada alterada exige contagens geometrias_redefinidas/removidas')

    moved_prot = man.get('protegidos_movidos', [])
    need(isinstance(moved_prot, list), 'protegidos_movidos precisa ser lista')
    prot_ids = [e.get('id') for e in moved_prot]
    need(len(prot_ids) == len(set(prot_ids)), 'protegido movido repetido')
    by_id = {n['id']: n for n in man['nos']}
    for e in moved_prot:
        need(set(e) == {'id', 'y_antes', 'y_depois', 'justificativa'} and e['justificativa'].strip() != '',
             'protegido movido %s mal declarado' % e.get('id'))
        need(e['id'] in by_id, 'protegido movido %s não está no delta' % e['id'])
        need(not _com_x(by_id[e['id']]) and not _com_lado(by_id[e['id']]),
             'protegido movido %s: mudança de x/lado não é autorizável' % e['id'])
        need(e['y_antes'] == by_id[e['id']]['y_antes'],
             'protegido movido %s: y_antes declarado %r, delta %r' % (e['id'], e['y_antes'], by_id[e['id']]['y_antes']))
        need(e['y_depois'] == by_id[e['id']]['y_depois'],
             'protegido movido %s: y_depois declarado %r, delta %r' % (e['id'], e['y_depois'], by_id[e['id']]['y_depois']))

    kept = [e['id'] for e in man.get('arestas_incidentes_peso_mantido', [])]
    need(len(kept) == len(set(kept)), 'incidente de peso mantido repetida')
    need(not set(kept) & (set(edge_ids) | set(unchanged)), 'aresta de peso mantido também em outra lista')
    for e in man.get('arestas_incidentes_peso_mantido', []):
        need(set(e) == {'id', 'identidade', 'peso', 'justificativa'}, 'peso mantido %s com chaves erradas' % e['id'])
        need(e['justificativa'].strip() != '', 'peso mantido %s sem justificativa' % e['id'])

    prot = man['protegidos']
    need(set(prot) == {'nos', 'arestas'}, 'protegidos precisa de nos e arestas')
    need(not set(prot['nos']) & set(node_ids), 'nó protegido no delta')
    need(not set(prot['arestas']) & (set(edge_ids) | set(unchanged) | set(kept) | set(alt_ids)),
         'aresta protegida no delta')

    # Suspensão pontual de proteção (F5.1C.2): só o peso muda, exatamente o
    # do delta; identidade, pontas e traçado ficam.
    susp = man.get('protecao_suspensa', [])
    susp_ids = [s.get('id') for s in susp]
    need(len(susp_ids) == len(set(susp_ids)), 'protecao_suspensa repetida')
    by_edge = {e['id']: e for e in man['arestas']}
    for s in susp:
        need(set(s) == {'id', 'antes', 'depois', 'justificativa'} and s['justificativa'].strip() != '',
             'protecao_suspensa %s mal declarada' % s.get('id'))
        need(s['id'] in by_edge and not by_edge[s['id']]['geometria'],
             'protecao_suspensa %s: precisa ser aresta com peso alterado, sem traçado' % s['id'])
        need(s['id'] not in prot['arestas'], 'protecao_suspensa %s também protegida' % s['id'])
        for lado in ('antes', 'depois'):
            need(list(s[lado]) == ARESTAS_COLS and s[lado]['id'] == s['id'],
                 'protecao_suspensa %s: %s precisa ser a linha inteira' % (s['id'], lado))
        need({k: s['antes'][k] for k in s['antes'] if k != 'peso'}
             == {k: s['depois'][k] for k in s['depois'] if k != 'peso'},
             'protecao_suspensa %s: só o peso pode mudar' % s['id'])
        e = by_edge[s['id']]
        need({k: s['antes'][k] for k in EDGE_IDENTITY} == e['identidade'],
             'protecao_suspensa %s: identidade difere da aresta do delta' % s['id'])
        need((s['antes']['peso'], s['depois']['peso']) == (e['peso_antes'], e['peso_depois']),
             'protecao_suspensa %s: pesos diferem dos da aresta do delta' % s['id'])

    # Topologia: remoção e adição de arestas com a linha completa (antes /
    # depois), para o revert reconstruir byte a byte.
    removed = man.get('arestas_removidas', [])
    added = man.get('arestas_adicionadas', [])
    for lst, nome in ((removed, 'removida'), (added, 'adicionada')):
        ids = [e.get('id') for e in lst]
        need(len(ids) == len(set(ids)), 'aresta %s repetida' % nome)
        for e in lst:
            need(set(e) == {'id', 'linha', 'geometria', 'justificativa'}, 'aresta %s %s com chaves erradas' % (nome, e.get('id')))
            need(isinstance(e['linha'], dict) and list(e['linha']) == ARESTAS_COLS,
                 'aresta %s %s: linha precisa ter as colunas %s' % (nome, e['id'], ARESTAS_COLS))
            need(e['linha']['id'] == e['id'], 'aresta %s %s: id da linha difere' % (nome, e['id']))
            need(all(isinstance(v, str) for v in e['linha'].values()), 'aresta %s %s: valores da linha' % (nome, e['id']))
            problemas = _edge_row_problems(e['linha'])
            need(not problemas, 'aresta %s %s: %s' % (nome, e['id'], '; '.join(problemas)))
            need(all(isinstance(p, list) and len(p) == 2 for p in e['geometria']), 'aresta %s %s: geometria' % (nome, e['id']))
            need(e['justificativa'].strip() != '', 'aresta %s %s sem justificativa' % (nome, e['id']))
        if lst:
            need('arestas_%ss' % nome in man['contagens'], 'arestas %ss exigem a contagem arestas_%ss' % (nome, nome))
    rem_ids = {e['id'] for e in removed}
    add_ids = {e['id'] for e in added}
    others = set(edge_ids) | set(unchanged) | set(kept) | set(inherited) | set(alt_ids)
    need(not rem_ids & add_ids, 'aresta removida e adicionada ao mesmo tempo')
    need(not rem_ids & others, 'aresta removida também em outra lista: %s' % sorted(rem_ids & others))
    need(not add_ids & others, 'aresta adicionada também em outra lista: %s' % sorted(add_ids & others))
    need(not (rem_ids | add_ids) & set(prot['arestas']), 'aresta protegida na topologia')
    for e in removed + added:
        need(not {e['linha']['origem'], e['linha']['destino']} & set(prot['nos']),
             'aresta %s toca nó protegido' % e['id'])

    stacked = [e.get('id') for e in man.get('arestas_empilhadas', [])]
    need(len(stacked) == len(set(stacked)), 'aresta empilhada repetida')
    for e in man.get('arestas_empilhadas', []):
        need(set(e) == {'id', 'justificativa'} and e['justificativa'].strip() != '', 'empilhada %s mal declarada' % e.get('id'))
        need(e['id'] in set(edge_ids) | add_ids, 'empilhada %s fora do delta' % e['id'])

    parados = [d.get('parado') for d in man.get('desempilhados', [])]
    need(len(parados) == len(set(parados)), 'desempilhado repetido')
    for d in man.get('desempilhados', []):
        need(set(d) == {'parado', 'movidos', 'justificativa'} and d['justificativa'].strip() != '',
             'desempilhado %s mal declarado' % d.get('parado'))
        need(d['parado'] not in node_ids, 'desempilhado %s está no delta (precisa estar parado)' % d['parado'])
        need(d['movidos'] and set(d['movidos']) <= set(node_ids) and len(d['movidos']) == len(set(d['movidos'])),
             'desempilhado %s: movidos fora do delta' % d['parado'])
    if any(_com_x(n) for n in man['nos']):
        need('deslocamentos_x' in man['contagens'], 'mudança de x exige a contagem deslocamentos_x')

    # Nós adicionados / removidos: linha inteira, dentro do esquema.
    nadd = man.get('nos_adicionados', [])
    nrem = man.get('nos_removidos', [])
    for lst, nome in ((nrem, 'removido'), (nadd, 'adicionado')):
        ids = [e.get('id') for e in lst]
        need(len(ids) == len(set(ids)), 'nó %s repetido' % nome)
        for e in lst:
            need(set(e) == {'id', 'linha', 'justificativa'}, 'nó %s %s com chaves erradas' % (nome, e.get('id')))
            problemas = _node_row_problems(e['linha'])
            need(not problemas, 'nó %s %s: %s' % (nome, e['id'], '; '.join(problemas)))
            need(e['linha']['id'] == e['id'], 'nó %s %s: id da linha difere' % (nome, e['id']))
            need(e['justificativa'].strip() != '', 'nó %s %s sem justificativa' % (nome, e['id']))
        if lst:
            need('nos_%ss' % nome in man['contagens'], 'nós %ss exigem a contagem nos_%ss' % (nome, nome))
    nrem_ids, nadd_ids = {e['id'] for e in nrem}, {e['id'] for e in nadd}
    need(not nrem_ids & nadd_ids, 'nó removido e adicionado ao mesmo tempo')
    need(not (nrem_ids | nadd_ids) & set(node_ids), 'nó da topologia também no delta de posição')
    need(not (nrem_ids | nadd_ids) & set(prot['nos']), 'nó protegido na topologia')
    need(not (nrem_ids | nadd_ids) & {d['parado'] for d in man.get('desempilhados', [])},
         'nó da topologia declarado como desempilhado')

    # Lado cadastrado: muda em nos.csv (no nó do delta) e, exatamente igual,
    # em referencias_ponto.csv — é dali que o app lê o lado do stand.
    refs = man.get('referencias_alteradas', [])
    ref_ids = [r.get('id') for r in refs]
    need(len(ref_ids) == len(set(ref_ids)), 'referência alterada repetida')
    for r in refs:
        need(set(r) == {'id', 'lado_antes', 'lado_depois', 'justificativa'} and r['justificativa'].strip() != '',
             'referência %s mal declarada' % r.get('id'))
        need(r['lado_antes'] != r['lado_depois'], 'referência %s sem mudança' % r['id'])
    lados = {n['id']: (n['lado_antes'], n['lado_depois']) for n in man['nos'] if _com_lado(n)}
    need(lados == {r['id']: (r['lado_antes'], r['lado_depois']) for r in refs},
         'lado alterado em nos.csv e em referencias_ponto.csv precisa ser o mesmo, ponto a ponto')
    if lados:
        need('lados_alterados' in man['contagens'], 'mudança de lado exige a contagem lados_alterados')


# ---------------------------------------------------------------------------
# Proteção herdada (campanhas encadeadas)
# ---------------------------------------------------------------------------
def known_manifests() -> list:
    """Os manifestos das campanhas conhecidas (lote_*.json, ao lado da ferramenta)."""
    out = []
    for name in sorted(os.listdir(TOOL_DIR)):
        if name.startswith('lote_') and name.endswith('.json'):
            with open(os.path.join(TOOL_DIR, name), encoding='utf-8') as f:
                m = json.load(f)
            validate_manifest(m)
            out.append(m)
    return out


def find_manifest(campanha: str) -> dict:
    """O manifesto da campanha [campanha]."""
    found = [m for m in known_manifests() if m['campanha'] == campanha]
    if len(found) != 1:
        raise CampaignError('campanha anterior %s: %d manifestos encontrados' % (campanha, len(found)))
    return found[0]


def check_ancestry(man: dict):
    """Ancestralidade conferida pelos HASHES, não só pela declaração. Se a
    baseline é a saída de uma campanha conhecida, ``campanha_anterior`` é
    obrigatória e precisa ser exatamente essa campanha; sem ela, a baseline
    precisa ser a ``BASELINE_INICIAL`` reconhecida. Omitir o campo não faz uma
    campanha encadeada passar por inicial (nem perder a proteção herdada).
    Devolve o manifesto da anterior (ou None na raiz)."""
    baseline = _core(man['baseline']['sha256'])
    produtores = sorted(m['campanha'] for m in known_manifests() if _core(m['saida']['sha256']) == baseline)
    anterior = man['baseline'].get('campanha_anterior')
    if not anterior:
        if produtores:
            raise CampaignError('ancestralidade: a baseline é a saída de %s; campanha_anterior é obrigatória'
                                % ', '.join(produtores))
        if baseline != BASELINE_INICIAL:
            raise CampaignError('ancestralidade: sem campanha_anterior, a baseline precisa ser a inicial '
                                'reconhecida (pós-M2 + traçado vazio)')
        return None
    if produtores != [anterior]:
        raise CampaignError('ancestralidade: campanha_anterior %s, mas a baseline é a saída de %s'
                            % (anterior, produtores or 'nenhuma campanha conhecida'))
    return find_manifest(anterior)


def reverter_ate(base: 'Base', alvo: dict) -> 'Base':
    """Estado [alvo] (hashes) reconstruído EM MEMÓRIA a partir de [base],
    revertendo do topo para baixo as campanhas conhecidas aplicadas. Nada é
    escrito; cada passo exige o estado APLICADO da campanha do topo."""
    manifests = known_manifests()
    alvo = _core(alvo)
    for _ in range(len(manifests) + 1):
        if _core(base.hashes) == alvo:
            return base
        topo = [m for m in manifests if _core(m['saida']['sha256']) == _core(base.hashes)]
        if len(topo) != 1 or classify(topo[0], base) != APLICADO:
            raise CampaignError('estado sem campanha conhecida aplicada no topo; não chega ao alvo')
        base = parse(build(topo[0], base, 'revert'))
    raise CampaignError('alvo não alcançado revertendo a cadeia')


def inherited_protection(man: dict) -> dict:
    """Proteções que a campanha anterior entrega a esta (vazias só na raiz):
    as que ela manteve e as que ela suspendeu (``protecao_suspensa``), estas
    com o snapshot DEPOIS — a suspensão vale só para aquela campanha."""
    prev = check_ancestry(man)
    if not prev:
        return {'nos': {}, 'arestas': {}}
    arestas = dict(prev['protegidos']['arestas'])
    arestas.update({s['id']: s['depois'] for s in prev.get('protecao_suspensa', [])})
    return {'nos': prev['protegidos']['nos'], 'arestas': arestas}


def restored_protection(man: dict) -> set:
    """Arestas cuja proteção, herdada por [man], foi restaurada depois de uma
    suspensão pontual em alguma campanha anterior da cadeia. Para elas, tratar
    a aresta no delta não basta para tirar a proteção: só outra
    ``protecao_suspensa`` explícita."""
    prev = check_ancestry(man)
    if not prev:
        return set()
    return ({s['id'] for s in prev.get('protecao_suspensa', [])}
            | (restored_protection(prev) & set(prev['protegidos']['arestas'])))


def check_protection_chain(man: dict) -> None:
    """Toda proteção herdada continua (com o mesmo snapshot) ou sai por
    declaração explícita: nó protegido movido só com entrada própria em
    ``protegidos_movidos`` (y antes = snapshot herdado, y depois = delta), e
    nada além dos protegidos que o delta de fato move. Aresta protegida só sai
    da lista se o delta a tratar (incidente a nó movido; a derivação confere).
    Exceção pontual (F5.1C.2): ``protecao_suspensa`` autoriza mudar só o peso
    de uma aresta protegida nesta campanha; a proteção volta nas seguintes com
    o snapshot depois, e daí em diante tratar a aresta não basta."""
    def need(cond, msg):
        if not cond:
            raise CampaignError('proteção herdada: ' + msg)

    inh = inherited_protection(man)
    prot = man['protegidos']
    moved = {n['id']: n for n in man['nos']}
    required = set(inh['nos']) & set(moved)
    need(not required or 'protegidos_movidos' in man,
         'nós protegidos movidos sem a chave protegidos_movidos: %s' % sorted(required))
    decl = {e['id']: e for e in man.get('protegidos_movidos', [])}
    need(not required or decl, 'protegidos_movidos vazio, mas o delta move %s' % sorted(required))
    need(not required - set(decl), 'nó protegido movido sem declaração: %s' % sorted(required - set(decl)))
    need(not set(decl) - required,
         'declaração sem nó protegido herdado movido: %s' % sorted(set(decl) - required))
    for pid in sorted(decl):
        snap, n = inh['nos'][pid], moved[pid]
        need(decl[pid]['y_antes'] == snap['y'],
             '%s: y_antes declarado %r, protegido herdado em %r' % (pid, decl[pid]['y_antes'], snap['y']))
        need(n['identidade'] == {k: v for k, v in snap.items() if k not in ('id', 'y')},
             '%s: identidade difere do snapshot herdado' % pid)
    for pid, snap in sorted(inh['nos'].items()):
        if pid in decl:
            continue
        need(pid in prot['nos'], 'proteção de %s retirada sem declaração' % pid)
        need(prot['nos'][pid] == snap, 'snapshot de %s difere do herdado' % pid)
    treated = ({e['id'] for e in man['arestas']} | {e['id'] for e in man['arestas_incidentes_sem_alteracao']}
               | {e['id'] for e in man.get('arestas_incidentes_peso_mantido', [])}
               | {e['id'] for e in man.get('arestas_removidas', [])})
    susp = {s['id']: s for s in man.get('protecao_suspensa', [])}
    need(not set(susp) - set(inh['arestas']),
         'protecao_suspensa de aresta não protegida: %s' % sorted(set(susp) - set(inh['arestas'])))
    restauradas = restored_protection(man)
    for eid, snap in sorted(inh['arestas'].items()):
        if eid in prot['arestas']:
            need(prot['arestas'][eid] == snap, 'snapshot da aresta %s difere do herdado' % eid)
        elif eid in susp:
            need(susp[eid]['antes'] == snap, 'protecao_suspensa %s: antes difere do snapshot herdado' % eid)
        else:
            # Proteção restaurada depois de suspensão pontual: só sai de novo
            # com outra autorização explícita (protecao_suspensa).
            need(eid not in restauradas,
                 'aresta %s com proteção restaurada (F5.1C.2): alterá-la exige protecao_suspensa' % eid)
            need(eid in treated, 'proteção da aresta %s retirada sem tratá-la no delta' % eid)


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
        return {rel: sha256(self.raw[rel]) for rel in ALL_FILES if rel in self.raw}

    def hashes_of(self, files) -> dict:
        missing = [rel for rel in files if rel not in self.raw]
        if missing:
            raise CampaignError('arquivo ausente da base: %s' % missing)
        return {rel: sha256(self.raw[rel]) for rel in files}


def read_files(root: str) -> dict:
    """Os três arquivos da malha (obrigatórios) e as referências, se houver."""
    out = {}
    for rel in ALL_FILES:
        p = os.path.join(root, *rel.split('/'))
        if rel == REFERENCIAS and not os.path.exists(p):
            continue
        with open(p, 'rb') as f:
            out[rel] = f.read()
    return out


def _referencias(base: 'Base') -> dict:
    if REFERENCIAS not in base.raw:
        raise CampaignError('referencias_ponto.csv ausente da base')
    return parse_csv(base.raw[REFERENCIAS], REFERENCIAS_COLS, REFERENCIAS)


def parse(raw: dict) -> Base:
    return Base(raw, parse_csv(raw[NOS], NOS_COLS, NOS), parse_csv(raw[ARESTAS], ARESTAS_COLS, ARESTAS),
                raw[GEOMETRIA])


def _side_values(man: dict, side: str):
    """Valores esperados de cada registro no lado 'antes' ou 'depois'. O
    traçado herdado de campanhas anteriores está nos dois lados."""
    ny = {n['id']: n['y_%s' % side] for n in man['nos']}
    ew = {e['id']: e['peso_%s' % side] for e in man['arestas']}
    inherited = list(man.get('geometria_herdada', []))
    altered = man.get('geometria_herdada_alterada', [])
    alt_ids = {e['id'] for e in altered}
    alt = [{'id': e['id'], 'geometria': e[side]} for e in altered if e[side]]
    own = [e for e in man['arestas'] if e['geometria'] and e['id'] not in alt_ids] if side == 'depois' else []
    # Arestas removidas existem (com o traçado) só antes; adicionadas, só depois.
    topo = man.get('arestas_removidas' if side == 'antes' else 'arestas_adicionadas', [])
    topo = [{'id': e['id'], 'geometria': e['geometria']} for e in topo if e['geometria']]
    return ny, ew, geometry_csv(inherited + alt + own + topo)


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
        pos = _row_pos(row, n)
        out['N:' + n['id']] = ('antes' if pos == _pos(n, 'antes') else
                               'depois' if pos == _pos(n, 'depois') else 'outro')
    for e in man['arestas']:
        row = base.edges.get(e['id'])
        if row is None:
            raise CampaignError('aresta %s ausente da base' % e['id'])
        for k, v in e['identidade'].items():
            if row[k] != v:
                raise CampaignError('aresta %s: identidade estrutural %s=%r, esperado %r' % (e['id'], k, row[k], v))
        out['E:' + e['id']] = ('antes' if row['peso'] == e['peso_antes'] else
                               'depois' if row['peso'] == e['peso_depois'] else 'outro')
    for e in man.get('nos_removidos', []):
        row = base.nodes.get(e['id'])
        out['NR:' + e['id']] = 'antes' if row == e['linha'] else 'depois' if row is None else 'outro'
    for e in man.get('nos_adicionados', []):
        row = base.nodes.get(e['id'])
        out['NA:' + e['id']] = 'depois' if row == e['linha'] else 'antes' if row is None else 'outro'
    if man.get('referencias_alteradas'):
        refs = _referencias(base)
        for r in man['referencias_alteradas']:
            row = refs.get(r['id'])
            if row is None:
                raise CampaignError('referência %s ausente' % r['id'])
            out['RF:' + r['id']] = ('antes' if row['lado'] == r['lado_antes'] else
                                    'depois' if row['lado'] == r['lado_depois'] else 'outro')
    for e in man.get('arestas_removidas', []):
        row = base.edges.get(e['id'])
        out['R:' + e['id']] = 'antes' if row == e['linha'] else 'depois' if row is None else 'outro'
    for e in man.get('arestas_adicionadas', []):
        row = base.edges.get(e['id'])
        out['A:' + e['id']] = 'depois' if row == e['linha'] else 'antes' if row is None else 'outro'
    for e in man['arestas_incidentes_sem_alteracao'] + man.get('arestas_incidentes_peso_mantido', []):
        row = base.edges.get(e['id'])
        if row is None or {k: row[k] for k in EDGE_IDENTITY} != e['identidade'] or row['peso'] != e['peso']:
            raise CampaignError('aresta incidente sem alteração %s difere do manifesto' % e['id'])
    for e in man.get('geometria_herdada', []) + man.get('geometria_herdada_alterada', []):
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
    check_protection_chain(man)
    states = record_state(man, base)
    sides = set(states.values())
    files = files_of(man)
    hashes = base.hashes_of(files)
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
            lado, sorted(rel for rel in files if hashes[rel] != ref[rel]))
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
        new_xy[n['id']] = (float(n['x_depois']) if _com_x(n) else xy[n['id']][0], float(n['y_depois']))
    nos_rem = {e['id']: e for e in man.get('nos_removidos', [])}
    nos_add = {e['id']: e for e in man.get('nos_adicionados', [])}
    for nid, e in nos_rem.items():
        if before.nodes.get(nid) != e['linha']:
            raise CampaignError('nó removido %s difere da baseline' % nid)
    for nid, e in nos_add.items():
        if nid in before.nodes:
            raise CampaignError('nó adicionado %s já existe na baseline' % nid)
        new_xy[nid] = (float(e['linha']['x']), float(e['linha']['y']))
    moved = {n['id'] for n in man['nos']}
    removed = {e['id']: e for e in man.get('arestas_removidas', [])}
    added = man.get('arestas_adicionadas', [])
    stacked = {e['id'] for e in man.get('arestas_empilhadas', [])}
    for eid, e in removed.items():
        if before.edges.get(eid) != e['linha']:
            raise CampaignError('aresta removida %s difere da baseline' % eid)
    for e in added:
        if e['id'] in before.edges:
            raise CampaignError('aresta adicionada %s já existe na baseline' % e['id'])
    altered = man.get('geometria_herdada_alterada', [])
    alt_before = {e['id']: [tuple(map(float, p)) for p in e['antes']] for e in altered}
    alt_after = {e['id']: [tuple(map(float, p)) for p in e['depois']] for e in altered}
    geom = {e['id']: [tuple(map(float, p)) for p in e['geometria']] for e in man['arestas']
            if e['geometria'] and e['id'] not in alt_before}
    own_new = set(geom)
    geom.update({k: v for k, v in alt_after.items() if v})
    inherited = {e['id']: [tuple(map(float, p)) for p in e['geometria']]
                 for e in man.get('geometria_herdada', [])}
    kept = {e['id']: e for e in man.get('arestas_incidentes_peso_mantido', [])}

    allowed = {'CRUZAMENTO', 'APROXIMACAO'}
    for key, types in NODE_TYPES_BY_COUNT.items():
        if key in man['contagens']:
            allowed |= types
    for n in moved:
        if before.nodes[n]['tipo'] not in allowed:
            raise CampaignError('nó %s do tipo %s não pode ser movido por este manifesto'
                                % (n, before.nodes[n]['tipo']))

    # Um nó parado que coincidia com um nó movido deixaria de coincidir — só
    # com declaração explícita em 'desempilhados' (exatamente os movidos).
    desemp = {d['parado']: set(d['movidos']) for d in man.get('desempilhados', [])}
    for pid, p in xy.items():
        if pid in moved:
            continue
        co = {m for m in moved if xy[m] == p}
        if co and desemp.get(pid) != co:
            raise CampaignError('nó %s coincide com %s e ficaria para trás' % (pid, sorted(co)))
        if not co and pid in desemp:
            raise CampaignError('desempilhado %s não coincide com nenhum nó movido' % pid)

    def path(eid, coords, mids=None):
        e = before.edges[eid]
        return [coords[e['origem']]] + (geom.get(eid, []) if mids is None else mids) + [coords[e['destino']]]

    incident = sorted(eid for eid, e in before.edges.items()
                      if (e['origem'] in moved or e['destino'] in moved or eid in geom or eid in alt_before)
                      and eid not in removed)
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
        before_mids = alt_before.get(eid, [])
        if eid in kept:
            # Fora da regra L1 já na baseline (ex.: acesso de POI com peso 1):
            # o peso fica como está — corrigi-lo não é desta campanha —, mas o
            # percurso continua precisando ser ortogonal.
            if round(l1(path(eid, xy, before_mids)), 1) == old:
                raise CampaignError('aresta %s segue a regra L1; não é caso de peso mantido' % eid)
            if not orthogonal(path(eid, new_xy)):
                raise CampaignError('aresta %s ficaria diagonal (atravessaria quarteirão): %s'
                                    % (eid, path(eid, new_xy)))
            continue
        if round(l1(path(eid, xy, before_mids)), 1) != old:
            # Na baseline não há traçado. A regra L1 só é imposta às arestas
            # desta campanha, e elas já a seguiam; se não seguirem, a premissa
            # do lote não vale.
            raise CampaignError('aresta %s: peso antes %s não é o L1 das pontas' % (eid, e['peso']))
        if not orthogonal(path(eid, new_xy)):
            raise CampaignError('aresta %s ficaria diagonal (atravessaria quarteirão): %s' % (eid, path(eid, new_xy)))
        new = round(l1(path(eid, new_xy)), 1)
        if eid in stacked:
            if new != 0:
                raise CampaignError('aresta %s declarada empilhada, mas o percurso mede %s' % (eid, new))
            new = 1.0   # piso intencional da base para ponto empilhado (comprimento 0)
        elif new == 0:
            raise CampaignError('aresta %s ficaria com comprimento zero sem declaração' % eid)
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

    for eid in stacked - {e['id'] for e in added}:
        if eid not in {c[0] for c in changed}:
            raise CampaignError('empilhada %s não é aresta alterada do delta' % eid)
    # Nó removido só sem nenhuma aresta restante; nó adicionado só ligado
    # por arestas adicionadas (e por pelo menos uma).
    for nid in nos_rem:
        resta = sorted(eid for eid, e in before.edges.items()
                       if nid in (e['origem'], e['destino']) and eid not in removed)
        if resta:
            raise CampaignError('nó removido %s ainda tem arestas: %s' % (nid, resta))
    for nid in nos_add:
        if not any(nid in (e['linha']['origem'], e['linha']['destino']) for e in added):
            raise CampaignError('nó adicionado %s sem aresta' % nid)
    added_geo = 0
    for e in added:
        row = e['linha']
        for k in ('origem', 'destino'):
            if row[k] in nos_rem or (row[k] not in before.nodes and row[k] not in nos_add):
                raise CampaignError('aresta adicionada %s: nó %s inexistente' % (e['id'], row[k]))
        pts = [new_xy[row['origem']]] + [tuple(map(float, p)) for p in e['geometria']] + [new_xy[row['destino']]]
        if not orthogonal(pts):
            raise CampaignError('aresta adicionada %s ficaria diagonal: %s' % (e['id'], pts))
        new = round(l1(pts), 1)
        if e['id'] in stacked:
            if new != 0:
                raise CampaignError('aresta %s declarada empilhada, mas o percurso mede %s' % (e['id'], new))
            new = 1.0
        elif new == 0:
            raise CampaignError('aresta adicionada %s com comprimento zero sem declaração' % e['id'])
        if float(row['peso']) != new:
            raise CampaignError('aresta adicionada %s: peso %r, L1 recalculado %s' % (e['id'], row['peso'], new))
        added_geo += bool(e['geometria'])

    counts = {
        **({'arestas_removidas': len(removed)} if 'arestas_removidas' in man['contagens'] else {}),
        **({'arestas_adicionadas': len(added)} if 'arestas_adicionadas' in man['contagens'] else {}),
        **({'deslocamentos_x': sum(_com_x(n) for n in man['nos'])} if 'deslocamentos_x' in man['contagens'] else {}),
        **({'nos_adicionados': len(nos_add)} if 'nos_adicionados' in man['contagens'] else {}),
        **({'nos_removidos': len(nos_rem)} if 'nos_removidos' in man['contagens'] else {}),
        **({'lados_alterados': sum(_com_lado(n) for n in man['nos'])} if 'lados_alterados' in man['contagens'] else {}),
        **({'controles': sum(before.nodes[n]['tipo'] == 'CONTROLE' for n in moved)}
           if 'controles' in man['contagens'] else {}),
        **({'pois': sum(before.nodes[n]['tipo'] in ('POI', 'POI_WC') for n in moved)}
           if 'pois' in man['contagens'] else {}),
        **({'geometrias_redefinidas': sum(1 for v in alt_after.values() if v),
            'geometrias_removidas': sum(1 for v in alt_after.values() if not v)}
           if 'geometrias_redefinidas' in man['contagens'] else {}),
        'cruzamentos': sum(before.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moved),
        'pontos_aproximacao': sum(before.nodes[n]['tipo'] == 'APROXIMACAO' for n in moved),
        'arestas_incidentes': len(incident),
        'pesos_alterados': len(changed),
        'pesos_corredor': sum(c[1] == 'CORREDOR' for c in changed),
        'pesos_acesso': sum(c[1] == 'ACESSO' for c in changed),
        'arestas_com_geometria': len(own_new) + added_geo,
    }
    if counts != man['contagens']:
        raise CampaignError('contagens recalculadas %s diferem do manifesto %s' % (counts, man['contagens']))
    return {'contagens': counts, 'alteradas': changed, 'incidentes': incident,
            'peso_mantido': sorted(kept)}


# ---------------------------------------------------------------------------
# Transformações puras
# ---------------------------------------------------------------------------
def _node_changes(man, a, b):
    out = {}
    for n in man['nos']:
        out[n['id']] = {'y': (n['y_%s' % a], n['y_%s' % b])}
        if _com_x(n):
            out[n['id']]['x'] = (n['x_%s' % a], n['x_%s' % b])
        if _com_lado(n):
            out[n['id']]['lado'] = (n['lado_%s' % a], n['lado_%s' % b])
    return out


def splice_rows(data: bytes, cols: list, remove: list, insert: list, rel: str) -> bytes:
    """Remove e insere linhas inteiras (dicts com todas as colunas) num CSV em
    ordem de id. A linha removida precisa reproduzir os próprios bytes; a
    inserida entra na posição da ordem de id. Sem remoção nem inserção, os
    bytes voltam intactos."""
    if not remove and not insert:
        return data
    _check_crlf(data, rel)
    lines = data[:-2].split(b'\r\n')
    header, body = lines[0], lines[1:]
    ids = [line.decode('utf-8').split(',', 1)[0] for line in body]
    if ids != sorted(ids):
        raise CampaignError('%s: linhas fora da ordem de id; topologia recusada' % rel)
    pos = {k: i for i, k in enumerate(ids)}
    drop = set()
    for row in remove:
        i = pos.get(row['id'])
        if i is None:
            raise CampaignError('%s: linha a remover %s ausente' % (rel, row['id']))
        if body[i] != _ser([row[c] for c in cols]).encode('utf-8'):
            raise CampaignError('%s: linha a remover %s difere do manifesto' % (rel, row['id']))
        drop.add(i)
    out = [line for i, line in enumerate(body) if i not in drop]
    for row in insert:
        if row['id'] in pos and pos[row['id']] not in drop:
            raise CampaignError('%s: linha a inserir %s já existe' % (rel, row['id']))
        fields = [row[c] for c in cols]
        line = _ser(fields)
        if next(csv.reader([line])) != fields:
            raise CampaignError('%s: linha a inserir %s não se reproduz' % (rel, row['id']))
        out.append(line.encode('utf-8'))
    out.sort(key=lambda line: line.decode('utf-8').split(',', 1)[0])
    return b'\r\n'.join([header] + out) + b'\r\n'


def _edge_changes(man, a, b):
    return {e['id']: {'peso': (e['peso_%s' % a], e['peso_%s' % b])} for e in man['arestas']}


def build(man: dict, base: Base, direction: str) -> dict:
    """Bytes do estado de destino: 'apply' (antes -> depois) ou 'revert'."""
    a, b = ('antes', 'depois') if direction == 'apply' else ('depois', 'antes')
    _, _, geom = _side_values(man, b)
    removed = [e['linha'] for e in man.get('arestas_removidas', [])]
    added = [e['linha'] for e in man.get('arestas_adicionadas', [])]
    if direction == 'revert':
        removed, added = added, removed
    nrem = [e['linha'] for e in man.get('nos_removidos', [])]
    nadd = [e['linha'] for e in man.get('nos_adicionados', [])]
    if direction == 'revert':
        nrem, nadd = nadd, nrem
    arestas = rewrite_csv(base.raw[ARESTAS], ARESTAS_COLS, _edge_changes(man, a, b), ARESTAS)
    nos = rewrite_csv(base.raw[NOS], NOS_COLS, _node_changes(man, a, b), NOS)
    out = dict(base.raw)   # arquivos fora desta campanha passam intactos
    out.update({
        NOS: splice_rows(nos, NOS_COLS, nrem, nadd, NOS),
        ARESTAS: splice_rows(arestas, ARESTAS_COLS, removed, added, ARESTAS),
        GEOMETRIA: geom,
    })
    if man.get('referencias_alteradas'):
        if REFERENCIAS not in base.raw:
            raise CampaignError('referencias_ponto.csv ausente da base')
        out[REFERENCIAS] = rewrite_csv(
            base.raw[REFERENCIAS], REFERENCIAS_COLS,
            {r['id']: {'lado': (r['lado_%s' % a], r['lado_%s' % b])} for r in man['referencias_alteradas']},
            REFERENCIAS)
    return out


def check_only_targets(man: dict, old: Base, new: Base) -> None:
    """Nada fora do delta mudou: mesmos nós, as mesmas arestas a menos da
    topologia declarada (sempre em ordem de id), e nas linhas-alvo só os campos
    autorizados (y, e x quando declarado; peso)."""
    rem = {e['id'] for e in man.get('arestas_removidas', [])}
    add = {e['id'] for e in man.get('arestas_adicionadas', [])}
    nrem = {e['id'] for e in man.get('nos_removidos', [])}
    nadd = {e['id'] for e in man.get('nos_adicionados', [])}
    if nrem or nadd:
        on, nn = set(old.nodes), set(new.nodes)
        forward = nrem <= on and not nadd & on and nn == (on - nrem) | nadd
        backward = nadd <= on and not nrem & on and nn == (on - nadd) | nrem
        if not (forward or backward) or list(new.nodes) != sorted(new.nodes):
            raise CampaignError('conjunto ou ordem de nós mudou fora da topologia declarada')
    elif list(old.nodes) != list(new.nodes):
        raise CampaignError('conjunto ou ordem de ids mudou')
    if rem or add:
        oe, ne = set(old.edges), set(new.edges)
        forward = rem <= oe and not add & oe and ne == (oe - rem) | add
        backward = add <= oe and not rem & oe and ne == (oe - add) | rem
        if not (forward or backward) or list(new.edges) != sorted(new.edges):
            raise CampaignError('conjunto ou ordem de arestas mudou fora da topologia declarada')
    elif list(old.edges) != list(new.edges):
        raise CampaignError('conjunto ou ordem de ids mudou')
    tn = {n['id']: {'y'} | ({'x'} if _com_x(n) else set()) | ({'lado'} if _com_lado(n) else set())
          for n in man['nos']}
    te = {e['id'] for e in man['arestas']}
    for k in set(old.nodes) & set(new.nodes):
        diff = {c for c in NOS_COLS if old.nodes[k][c] != new.nodes[k][c]}
        if diff - tn.get(k, set()):
            raise CampaignError('nó %s: campos não autorizados alterados %s' % (k, sorted(diff)))
    for k in set(old.edges) & set(new.edges):
        diff = {c for c in ARESTAS_COLS if old.edges[k][c] != new.edges[k][c]}
        if diff - ({'peso'} if k in te else set()):
            raise CampaignError('aresta %s: campos não autorizados alterados %s' % (k, sorted(diff)))
    for rel in (NOS, ARESTAS):
        lo, ln = old.raw[rel].split(b'\r\n'), new.raw[rel].split(b'\r\n')
        targets = set(tn) if rel == NOS else te
        if lo[0] != ln[0]:
            raise CampaignError('%s: cabeçalho alterado' % rel)
        bo = {x.split(b',', 1)[0]: x for x in lo[1:] if x}
        bn = {x.split(b',', 1)[0]: x for x in ln[1:] if x}
        for key in bo.keys() & bn.keys():
            if bo[key] != bn[key] and key.decode('utf-8') not in targets:
                raise CampaignError('%s: linha fora do delta alterada' % rel)
    if REFERENCIAS in old.raw or REFERENCIAS in new.raw:
        if REFERENCIAS not in files_of(man) or man.get('referencias_intactas'):
            # Não coberto, ou coberto como intacto: precisa ficar byte a byte.
            if old.raw.get(REFERENCIAS) != new.raw.get(REFERENCIAS):
                raise CampaignError('%s alterado por campanha que não o altera' % REFERENCIAS)
        else:
            ro, rn = parse_csv(old.raw[REFERENCIAS], REFERENCIAS_COLS, REFERENCIAS), \
                parse_csv(new.raw[REFERENCIAS], REFERENCIAS_COLS, REFERENCIAS)
            alvo = {r['id'] for r in man['referencias_alteradas']}
            if list(ro) != list(rn):
                raise CampaignError('%s: conjunto ou ordem de linhas mudou' % REFERENCIAS)
            for k in ro:
                diff = {c for c in REFERENCIAS_COLS if ro[k][c] != rn[k][c]}
                if diff - ({'lado'} if k in alvo else set()):
                    raise CampaignError('%s: %s com campos não autorizados alterados %s' % (REFERENCIAS, k, sorted(diff)))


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
    check_schema(new)
    check_only_targets(man, cur, new)
    expected = man['saida' if operation == 'apply' else 'baseline']['sha256']
    got = new.hashes_of(files_of(man))
    if got != expected:
        raise CampaignError('resultado com hash diferente do manifesto: %s' % sorted(
            rel for rel in got if got[rel] != expected[rel]))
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
    for rel in ALL_FILES:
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
    for rel in ALL_FILES:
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
    files = files_of(plan.man)
    before_h, after_h = plan.before.hashes_of(files), plan.after.hashes_of(files)
    _acquire_lock(root)
    try:
        check_no_residues_except_lock(root)
        cur = read_files(root)
        if {rel: sha256(cur[rel]) for rel in files if rel in cur} != before_h:
            raise CampaignError('a base mudou depois da validação — nada foi escrito')
        journal = {
            'versao': JOURNAL_VERSION, 'campanha': plan.man['campanha'], 'operacao': plan.operation,
            'fase': 'PREPARED',
            'arquivos': [{'arquivo': rel, 'antes': before_h[rel], 'depois': after_h[rel]} for rel in files],
        }
        for rel in files:
            _write_durable(_abs(root, rel) + TMP_SUFFIX, plan.after.raw[rel])
            _write_durable(_abs(root, rel) + BAK_SUFFIX, cur[rel])
        _save_journal(root, journal)
        _crashpoint('prepared')
        try:
            for i, rel in enumerate(files):
                p = _abs(root, rel)
                if sha256(_read(p)) != before_h[rel]:
                    raise CampaignError('%s alterado durante a transação' % rel)
                os.replace(p + TMP_SUFFIX, p)
                _crashpoint('troca_%d' % i)
            if {rel: sha256(_read(_abs(root, rel))) for rel in files} != after_h:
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
        assert [f['arquivo'] for f in journal['arquivos']] in (list(FILES), list(ALL_FILES))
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
    for rel in files_of(plan.man):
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
    if baseline.hashes_of(files_of(man)) != man['baseline']['sha256']:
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
