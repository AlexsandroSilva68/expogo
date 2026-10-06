"""Auditoria determinística dos pontos de aproximação — SOMENTE DRY-RUN.

Uso (a partir da raiz do projeto):

    python tool/approach_audit/audit.py                 # resumo por classe
    python tool/approach_audit/audit.py --format table  # uma linha por ponto
    python tool/approach_audit/audit.py --format csv --output C:/temp/audit.csv
    python tool/approach_audit/audit.py --only M2_ALTA_CONFIANCA --format table

Não existe modo de escrita na base. ``--output`` recusa qualquer caminho dentro
do projeto: relatórios vão para stdout ou para fora do repositório.

Separação deliberada:
- rule.py decide, a partir de dados ESTRUTURAIS, onde o ponto deveria estar;
- este módulo compara com o estado ATUAL (coordenada/arestas do ponto, produto
  do gerador defeituoso) apenas para montar o diff e a ação sugerida.
"""
from __future__ import annotations

import argparse
import csv
import io
import json
import os
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import rule  # noqa: E402
from sources import PROJECT_ROOT, PROTECTED_FILES, Sources, load  # noqa: E402

HUMAN_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'validacoes_humanas.json')

ACTION_NONE = 'NONE'
ACTION_MOVE_SEGMENT = 'MOVE_SEGMENT_CANDIDATE'
ACTION_MOVE_CROSSING = 'MOVE_TO_CROSSING_CANDIDATE'
ACTION_REVIEW = 'REVIEW'

CLASS_ORDER = [
    'COERENTE', 'COERENTE_CRUZAMENTO', 'M1_T_REAL_CONFIRMADO', 'M1_CORREDOR_CURTO',
    'M1_INDETERMINADO', 'M1_BARREIRA', 'M2_ALTA_CONFIANCA', 'M2_VALIDAR', 'AMBIGUO', 'BARREIRA',
    'TRECHO_MULTISEGMENTO', 'TRECHO_DIVERGENTE', 'SEM_EVIDENCIA', 'CONFLITO_VALIDACAO_HUMANA',
]

FIELDS = ['pa', 'expositor_id', 'expositor', 'classificacao', 'acao', 'confianca', 'via', 'ancora',
          'lado', 'lado_quarteirao', 'lado_irmaos', 'trecho_atual', 'trecho_proposto',
          'posicao_atual', 'posicao_proposta', 'arestas_propostas', 'evidencia']


def load_human(path: str = HUMAN_FILE) -> dict:
    with open(path, encoding='utf-8') as f:
        data = json.load(f)
    return {
        't_confirmado': set(data.get('m1_t_real_confirmado', {})),
        't_aplicado': set(data.get('m1_t_real_ja_aplicado', {})),
    }


def historical_fraction(src: Sources, point_row, via: str) -> float:
    """Fração do gerador original (pos_fileira ou 0,5). Usada SÓ para ilustrar a
    posição proposta no diff: a correção da posição interna está fora desta fase."""
    name = point_row.get('Expositor')
    for q in src.ordem:
        v = q.get('Via que a fileira margeia')
        seq = [s.strip() for s in str(q.get('Ordem (Oeste → Leste)')).split('→')]
        if v == via and name in seq:
            return (seq.index(name) + 0.5) / len(seq)
    return 0.5


def _current_segment(src: Sources, pid: str, via: str) -> list:
    """Cruzamentos ligados ao ponto pela própria via (estado ATUAL, só p/ diff).
    Ligação a uma junção de circulação segue pela via até o cruzamento real
    seguinte; ficam os mais próximos de cada lado do ponto."""
    ids = set()
    for nb, v, _w, _id in src.current_access(pid):
        n = src.nodes.get(nb)
        if not n or n['tipo'] != 'CRUZAMENTO' or v != via:
            continue
        if src.junction(nb):
            ids |= src.through_junctions(nb, via)
        else:
            ids.add(nb)
    axis = 0 if via.startswith('Rua') else 1
    p = src.xy(pid)[axis]
    lados = ([c for c in ids if src.xy(c)[axis] <= p], [c for c in ids if src.xy(c)[axis] > p])
    ids = {max(lados[0], key=lambda c: src.xy(c)[axis])} if lados[0] else set()
    ids |= {min(lados[1], key=lambda c: src.xy(c)[axis])} if lados[1] else set()
    out = {src.nodes[c]['avenida'] if via.startswith('Rua') else src.nodes[c]['rua'] for c in ids}
    order = [name for _c, name, _i in src.crossings_on(via)]
    return sorted(out, key=lambda x: order.index(x) if x in order else 999)


def _fmt_xy(xy) -> str:
    return '' if xy is None else '(%.2f, %.2f)' % xy


def _proposal_on_segment(src: Sources, d: rule.StructuralDecision):
    lo_id, hi_id = d.proposed_crossing_ids
    f = historical_fraction(src, src.pontos[d.pid], d.via)
    (x0, y0), (x1, y1) = src.xy(lo_id), src.xy(hi_id)
    x, y = x0 + (x1 - x0) * f, y0 + (y1 - y0) * f
    edges = []
    for end in (lo_id, hi_id):
        ex, ey = src.xy(end)
        edges.append('%s via %s peso %.2f' % (end, d.via, abs(ex - x) + abs(ey - y)))
    return (x, y), edges


def _proposal_at_crossing(src: Sources, d: rule.StructuralDecision):
    n = src.nodes[d.anchor]
    edges = ['%s via %s peso 1' % (d.anchor, n['rua']), '%s via %s peso 1' % (d.anchor, n['avenida'])]
    return src.xy(d.anchor), edges


def _is_at_anchor(src: Sources, pid: str, anchor: str) -> bool:
    access = src.current_access(pid)
    return bool(access) and src.xy(pid) == src.xy(anchor) and all(nb == anchor for nb, *_ in access)


def audit_point(src: Sources, pid: str, human: dict) -> dict:
    d = rule.decide(src, pid)
    current = _current_segment(src, pid, d.via) if d.via else []
    row = {
        'pa': pid, 'expositor_id': d.expositor_id, 'expositor': d.expositor, 'via': d.via or '',
        'ancora': d.anchor or '', 'lado': d.side or '', 'lado_quarteirao': d.side_by_block or '',
        'lado_irmaos': d.side_by_siblings or '', 'trecho_atual': ' -> '.join(current),
        'trecho_proposto': ' -> '.join(d.proposed_segment) if len(d.proposed_segment) == 2 else
                           ('no cruzamento %s' % d.proposed_segment[0] if d.proposed_segment else ''),
        'posicao_atual': _fmt_xy(src.xy(pid)), 'posicao_proposta': '', 'arestas_propostas': '',
        'evidencia': '; '.join(d.evidence),
    }
    corrected = str(src.expositores.get(d.expositor_id, {}).get('Endereço Corrigido na Validação')) == 'SIM'
    cls, action, conf = 'SEM_EVIDENCIA', ACTION_REVIEW, 'BAIXA'
    s = d.structural_class

    if s in (rule.S_TRECHO, rule.S_BLOCO):
        cls = 'COERENTE' if current == list(d.proposed_segment) else 'TRECHO_DIVERGENTE'
        action, conf = (ACTION_NONE, 'ALTA') if cls == 'COERENTE' else (ACTION_REVIEW, 'MEDIA')
    elif s == rule.S_MULTISEGMENTO:
        cls, action, conf = 'TRECHO_MULTISEGMENTO', ACTION_REVIEW, 'MEDIA'
    elif s in (rule.S_SEM_CORREDOR, rule.S_REFERENCIA_INVALIDA):
        # Suporte espacial inconsistente (sem corredor sem barreira que explique,
        # ou referência duplicada): nunca coerente, nunca movido.
        cls, action, conf = 'TRECHO_DIVERGENTE', ACTION_REVIEW, 'BAIXA'
    elif s == rule.S_LADO:
        if current == list(d.proposed_segment):
            cls, action = 'COERENTE', ACTION_NONE
            conf = 'ALTA' if d.n_evidence == 2 else 'MEDIA'
        elif d.n_evidence == 2 and not corrected:
            cls, action, conf = 'M2_ALTA_CONFIANCA', ACTION_MOVE_SEGMENT, 'ALTA'
        else:
            cls, action, conf = 'M2_VALIDAR', ACTION_REVIEW, 'MEDIA'
            row['evidencia'] += '; ' + ('endereço corrigido manualmente (campos podem estar defasados)'
                                        if corrected else 'apenas uma evidência de lado')
        if cls != 'COERENTE':
            xy, edges = _proposal_on_segment(src, d)
            row['posicao_proposta'], row['arestas_propostas'] = _fmt_xy(xy), ' | '.join(edges)
    elif s == rule.S_FIM_DE_VIA:
        if _is_at_anchor(src, pid, d.anchor):
            cls, action, conf = 'COERENTE_CRUZAMENTO', ACTION_NONE, 'ALTA'
        elif d.barrier_ids:
            cls, action, conf = 'M1_BARREIRA', ACTION_REVIEW, 'BAIXA'
            row['evidencia'] += '; barreira(s) %s' % ', '.join(d.barrier_ids)
        elif pid in human['t_confirmado']:
            if d.corridor_evidence:
                cls, action, conf = 'CONFLITO_VALIDACAO_HUMANA', ACTION_REVIEW, 'BAIXA'
            else:
                cls, action, conf = 'M1_T_REAL_CONFIRMADO', ACTION_MOVE_CROSSING, 'ALTA'
                row['evidencia'] += '; T real confirmado por validação humana'
                xy, edges = _proposal_at_crossing(src, d)
                row['posicao_proposta'], row['arestas_propostas'] = _fmt_xy(xy), ' | '.join(edges)
        elif d.corridor_evidence:
            cls, action, conf = 'M1_CORREDOR_CURTO', ACTION_REVIEW, 'MEDIA'
        else:
            cls, action, conf = 'M1_INDETERMINADO', ACTION_REVIEW, 'BAIXA'
    elif s == rule.S_BARREIRA:
        cls, action, conf = 'BARREIRA', ACTION_REVIEW, 'BAIXA'
    elif s == rule.S_AMBIGUO:
        cls, action, conf = 'AMBIGUO', ACTION_REVIEW, 'BAIXA'

    # Validação humana nunca é aplicada por cima de uma estrutura que a contradiz.
    if pid in human['t_confirmado'] and cls not in ('M1_T_REAL_CONFIRMADO', 'COERENTE_CRUZAMENTO'):
        cls, action, conf = 'CONFLITO_VALIDACAO_HUMANA', ACTION_REVIEW, 'BAIXA'
    if pid in human['t_aplicado'] and cls != 'COERENTE_CRUZAMENTO':
        cls, action, conf = 'CONFLITO_VALIDACAO_HUMANA', ACTION_REVIEW, 'BAIXA'

    # Sem proposta automática: o campo descreve a constatação estrutural, nunca um destino.
    if cls == 'BARREIRA':
        row['trecho_proposto'] = 'bloqueado: ' + (row['trecho_proposto'] or '—')
    elif cls == 'M1_BARREIRA':
        row['trecho_proposto'] = 'fim de via em %s junto a barreira (sem proposta)' % d.anchor_other_via
    elif cls in ('M1_CORREDOR_CURTO', 'M1_INDETERMINADO') or (cls == 'CONFLITO_VALIDACAO_HUMANA' and s == rule.S_FIM_DE_VIA):
        row['trecho_proposto'] = 'fim de via em %s (sem proposta)' % d.anchor_other_via

    row.update(classificacao=cls, acao=action, confianca=conf)
    return row


def run(src: Sources | None = None, human: dict | None = None) -> list[dict]:
    src = src or load()
    human = human or load_human()
    ids = sorted(pid for pid, n in src.nodes.items() if n['tipo'] == 'APROXIMACAO')
    return [audit_point(src, pid, human) for pid in ids]


def render(rows: list[dict], fmt: str) -> str:
    if fmt == 'json':
        return json.dumps(rows, ensure_ascii=False, indent=1, sort_keys=True)
    if fmt == 'csv':
        buf = io.StringIO()
        w = csv.DictWriter(buf, fieldnames=FIELDS, delimiter=';', lineterminator='\n')
        w.writeheader()
        w.writerows(rows)
        return buf.getvalue()
    if fmt == 'table':
        lines = []
        for r in rows:
            lines.append('%s | %s | %s | %s | ação=%s | conf=%s | atual: %s | proposto: %s | %s' % (
                r['pa'], r['expositor'], r['via'], r['classificacao'], r['acao'], r['confianca'],
                r['trecho_atual'] or '—', r['trecho_proposto'] or '—', r['evidencia']))
        return '\n'.join(lines) + '\n'
    counts = Counter(r['classificacao'] for r in rows)
    actions = Counter(r['acao'] for r in rows)
    out = ['DRY-RUN — nenhuma alteração na base. %d pontos de aproximação.' % len(rows), '']
    out += ['%-28s %4d' % (c, counts.get(c, 0)) for c in CLASS_ORDER]
    out += ['', 'Ações sugeridas:'] + ['%-28s %4d' % (a, n) for a, n in sorted(actions.items())]
    return '\n'.join(out) + '\n'


def resolve_output(path: str) -> tuple[str | None, str]:
    """Valida o destino de --output ANTES de qualquer abertura para escrita.

    Devolve (caminho canônico, '') quando é possível provar que o destino fica
    fora do projeto; senão (None, motivo). Falha fechado: qualquer dúvida recusa.

    Comparação pela localização canônica efetiva, não pelo texto:
    - abspath resolve relativo e '..';
    - realpath(strict=True) do diretório pai resolve aliases 8.3, symlinks e
      junctions do caminho que existe;
    - se o próprio arquivo existe, ele também é resolvido e comparado por
      identidade (samefile) com os arquivos oficiais protegidos.
    """
    if not path or not str(path).strip():
        return None, 'destino vazio'
    try:
        absolute = os.path.abspath(path)
        name = os.path.basename(absolute)
        if name in ('', '.', '..'):
            return None, 'destino não é um arquivo'
        parent = os.path.dirname(absolute)
        if not os.path.isdir(parent):
            return None, 'diretório de destino não existe: %s' % parent
        root = os.path.realpath(PROJECT_ROOT, strict=True)
        target = os.path.join(os.path.realpath(parent, strict=True), name)
        if os.path.lexists(absolute):
            if os.path.isdir(absolute):
                return None, 'destino é um diretório'
            target = os.path.realpath(absolute, strict=True)
            for protected in PROTECTED_FILES:
                if os.path.exists(protected) and os.path.samefile(absolute, protected):
                    return None, 'destino é um arquivo oficial protegido'
        norm_root, norm_target = os.path.normcase(root), os.path.normcase(target)
        if os.path.splitdrive(norm_root)[0] != os.path.splitdrive(norm_target)[0]:
            return target, ''                # outro drive: fora do projeto
        if os.path.commonpath([norm_root, norm_target]) == norm_root:
            return None, 'destino fica dentro do projeto (%s)' % root
        return target, ''
    except (OSError, ValueError) as exc:
        return None, 'não foi possível resolver o destino com segurança (%s)' % exc


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='Auditoria dos pontos de aproximação (somente dry-run).')
    ap.add_argument('--format', choices=('summary', 'table', 'csv', 'json'), default='summary')
    ap.add_argument('--only', help='filtra por classificação (ex.: M2_ALTA_CONFIANCA)')
    ap.add_argument('--output', help='arquivo de saída FORA do projeto (padrão: stdout)')
    args = ap.parse_args(argv)
    rows = run()
    if args.only:
        rows = [r for r in rows if r['classificacao'] == args.only]
    text = render(rows, args.format)
    if args.output:
        target, reason = resolve_output(args.output)
        if target is None:
            print('Recusado: --output inválido: %s.' % reason, file=sys.stderr)
            return 2
        with open(target, 'w', encoding='utf-8', newline='') as f:
            f.write(text)
    else:
        sys.stdout.reconfigure(encoding='utf-8')
        sys.stdout.write(text)
    return 0


if __name__ == '__main__':
    sys.exit(main())
