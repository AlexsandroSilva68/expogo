"""Regra estrutural substituta da escolha de trecho dos pontos de aproximação.

DECISÃO A apenas: em qual trecho (ou cruzamento) o ponto deveria estar.
A posição dentro do trecho (pos_fileira / ponto médio) está fora desta fase.

Proibições deliberadas deste módulo:
- não lê coordenada nem aresta de ponto de aproximação (produto do defeito);
- não usa o "Lado do Stand" do PRÓPRIO ponto para decidir o lado;
- não contém nome ou ID de expositor.

Convenção de coordenadas: imagem da planta (+y para baixo). Ao longo de uma
Rua a ordem é oeste→leste (x); ao longo de uma Avenida, norte→sul (y).
"""
from __future__ import annotations

from dataclasses import dataclass, field

from sources import Sources, split_vias

# Face voltada para a via -> lado em que o estande está em relação a ela.
# "Sul (voltado para a Rua 11)": a face sul dá para a Rua 11, o estande fica ao NORTE.
STAND_SIDE_OF_FACE = {'Sul': 'N', 'Norte': 'S', 'Oeste': 'L', 'Leste': 'O'}
OPPOSITE = {'N': 'S', 'S': 'N', 'L': 'O', 'O': 'L'}
LOWER_COORD_SIDES = {'O', 'N'}   # oeste (x menor) / norte (y menor)


# Classes estruturais (antes de olhar o estado atual do ponto).
S_TRECHO = 'TRECHO'                 # duas perpendiculares: trecho explícito
S_BLOCO = 'BLOCO'                   # face sem perpendicular: fronteiras do Quarteirão
S_MULTISEGMENTO = 'MULTISEGMENTO'   # trecho/bloco atravessa cruzamento intermediário
S_LADO = 'LADO'                     # âncora + lado determinado + trecho existe
S_FIM_DE_VIA = 'FIM_DE_VIA'         # âncora + lado determinado + via termina na âncora desse lado
S_BARREIRA = 'BARREIRA'             # o trecho do lado do estande existe mas não tem corredor
S_SEM_CORREDOR = 'SEM_CORREDOR'     # cruzamentos existem, corredor não, e nenhuma barreira explica
S_REFERENCIA_INVALIDA = 'REFERENCIA_INVALIDA'   # perpendicular duplicada
S_AMBIGUO = 'AMBIGUO'               # evidências de lado em conflito
S_SEM_EVIDENCIA = 'SEM_EVIDENCIA'   # nenhuma evidência de lado / âncora inexistente


@dataclass
class StructuralDecision:
    pid: str
    expositor_id: str
    expositor: str
    via: str | None
    perpendiculars: list
    structural_class: str
    anchor: str | None = None          # id do cruzamento-âncora
    anchor_other_via: str | None = None
    side: str | None = None            # N/S/L/O: lado do estande em relação à âncora
    side_by_block: str | None = None
    side_by_siblings: str | None = None
    n_evidence: int = 0
    proposed_segment: tuple = ()       # (via perpendicular inicial, final) na ordem da via
    proposed_crossing_ids: tuple = ()  # ids dos cruzamentos que delimitam o trecho proposto
    corridor_evidence: bool = False    # outro estande com face no trecho além do fim da via
    barrier_ids: tuple = ()
    evidence: list = field(default_factory=list)


def _stand_side(point_row) -> str | None:
    face = str(point_row.get('Lado do Stand') or '').split(' ')[0]
    return STAND_SIDE_OF_FACE.get(face)


def main_via(point_row) -> tuple[str | None, list]:
    """Via principal pela face (como no gerador original) e vias perpendiculares."""
    side = _stand_side(point_row)
    on_street = side in ('N', 'S')
    via_col = point_row.get('Rua') if on_street else point_row.get('Avenida')
    perp_col = point_row.get('Avenida') if on_street else point_row.get('Rua')
    vias = split_vias(via_col)
    return (vias[0] if vias else None), split_vias(perp_col)


def parse_quarteirao(text) -> dict:
    """'RuaN / RuaS × AvW / AvE'. Um lado com uma via só NÃO diz qual borda ela é."""
    text = str(text or '')
    if '×' not in text:
        return {}
    left, right = text.split('×', 1)
    ruas = [x.strip() for x in left.split('/') if x.strip()]
    avs = [x.strip() for x in right.split('/') if x.strip()]
    out = {}
    if len(ruas) == 2:
        out['ruaN'], out['ruaS'] = ruas
    if len(avs) == 2:
        out['avW'], out['avE'] = avs
    return out


def _blocks_of(src: Sources, point_row) -> list[dict]:
    """Blocos do expositor: ORDEM_QUARTEIRAO (por nome, como no gerador) + Quarteirão do ponto."""
    name = str(point_row.get('Expositor') or '').strip()
    blocks = []
    for q in src.ordem:
        seq = [s.strip() for s in str(q.get('Ordem (Oeste → Leste)') or '').split('→')]
        if name in seq:
            blocks.append({'ruaN': q.get('Rua Norte'), 'ruaS': q.get('Rua Sul'),
                           'avW': q.get('Avenida Oeste'), 'avE': q.get('Avenida Leste'),
                           'fonte': 'ORDEM_QUARTEIRAO ' + str(q.get('ID Quarteirão'))})
    own = parse_quarteirao(point_row.get('Quarteirão'))
    if own:
        blocks.append(dict(own, fonte='Quarteirão do ponto'))
    return blocks


def _one(values: set) -> str | None:
    if not values:
        return None
    return values.pop() if len(values) == 1 else 'CONFLITO'


def side_by_block(src: Sources, point_row, via: str, anchor_via: str) -> str | None:
    sides = set()
    for b in _blocks_of(src, point_row):
        if via.startswith('Rua'):
            if b.get('avW') == anchor_via:
                sides.add('L')
            if b.get('avE') == anchor_via:
                sides.add('O')
        else:
            if b.get('ruaN') == anchor_via:
                sides.add('S')
            if b.get('ruaS') == anchor_via:
                sides.add('N')
    return _one(sides)


def side_by_siblings(src: Sources, pid: str, via: str, anchor_via: str) -> str | None:
    """Lado pelos pontos IRMÃOS voltados para a via da âncora (nunca o próprio ponto)."""
    me = src.pontos[pid]
    sides = set()
    for other_id in sorted(src.pontos):
        q = src.pontos[other_id]
        if other_id == pid or q.get('ID Expositor') != me.get('ID Expositor'):
            continue
        s = _stand_side(q)
        if via.startswith('Rua') and s in ('L', 'O') and anchor_via in split_vias(q.get('Avenida')):
            sides.add(s)
        if via.startswith('Avenida') and s in ('N', 'S') and anchor_via in split_vias(q.get('Rua')):
            sides.add(s)
    return _one(sides)


def barriers_at(src: Sources, via: str, anchor_via: str) -> tuple:
    """Barreiras cadastradas que envolvem a via principal no cruzamento-âncora.

    A aba BARREIRAS tem dois formatos:
    - trecho de RUA: Rua inicial == Rua final, e os Lados A/B são as avenidas
      que delimitam o trecho (ex.: Rua 6 entre Av F e Av O);
    - faixa entre RUAS: Rua inicial != Rua final, e os Lados A/B são as
      avenidas afetadas (ex.: Av E e Av F entre a Rua 9 e a Rua 7).
    """
    hits = []
    for b in src.barreiras:
        lados = {b.get('Lado A'), b.get('Lado B')}
        r0, r1 = b.get('Rua inicial'), b.get('Rua final')
        if r0 and r0 == r1:
            if via == r0 and anchor_via in lados:
                hits.append(b['ID'])
        elif r0 and r1:
            if via.startswith('Avenida') and via in lados and anchor_via in (r0, r1):
                hits.append(b['ID'])
    return tuple(sorted(hits))


def _structural_side(src: Sources, pid: str, via: str, anchor_via: str):
    by_block = side_by_block(src, src.pontos[pid], via, anchor_via)
    by_sib = side_by_siblings(src, pid, via, anchor_via)
    return by_block, by_sib


def _corridor_evidence(src: Sources, pid: str, via: str, anchor_via: str, side: str) -> bool:
    """Outro expositor com face validada na mesma via, mesma âncora, mesmo lado
    além da âncora e do lado OPOSTO da via: então existe corredor ali (curto),
    não apenas um T. A ausência disso não prova T."""
    me = src.pontos[pid]
    my_stand_side = _stand_side(me)
    for other_id in sorted(src.pontos):
        q = src.pontos[other_id]
        if q.get('ID Expositor') == me.get('ID Expositor'):
            continue
        v, perp = main_via(q)
        if v != via or perp != [anchor_via]:
            continue
        b, s = _structural_side(src, other_id, via, anchor_via)
        votes = {x for x in (b, s) if x in OPPOSITE}
        if votes == {side} and _stand_side(q) == OPPOSITE.get(my_stand_side):
            return True
    return False


def decide(src: Sources, pid: str) -> StructuralDecision:
    row = src.pontos[pid]
    via, perp = main_via(row)
    d = StructuralDecision(pid=pid, expositor_id=row.get('ID Expositor'), expositor=row.get('Expositor'),
                           via=via, perpendiculars=perp, structural_class=S_SEM_EVIDENCIA)
    if not via:
        d.evidence.append('sem via principal')
        return d
    crossings = src.crossings_on(via)
    names = [n for _c, n, _id in crossings]

    def span(refs, label):
        """Trecho delimitado por TODAS as referências, ordenadas pela topologia da via."""
        d.evidence.append(label)
        missing = [x for x in refs if x not in names]
        if missing:
            d.structural_class = S_SEM_EVIDENCIA
            d.evidence.append('referência sem cruzamento em %s: %s' % (via, ', '.join(missing)))
            return d
        if len(set(refs)) != len(refs):
            d.structural_class = S_REFERENCIA_INVALIDA
            d.evidence.append('referência duplicada: %s' % ', '.join(refs))
            return d
        idx = sorted(names.index(x) for x in refs)          # ordem estrutural, não textual
        lo, hi = crossings[idx[0]], crossings[idx[-1]]
        d.proposed_segment = (lo[1], hi[1])
        d.proposed_crossing_ids = (lo[2], hi[2])
        if len(refs) > 2 or idx[-1] - idx[0] > 1:
            d.structural_class = S_MULTISEGMENTO
            d.evidence.append('%d referência(s), %d trecho(s) entre %s e %s' % (
                len(refs), idx[-1] - idx[0], lo[1], hi[1]))
            return d
        return _require_corridor(src, d, via, lo, hi)

    if len(perp) >= 2:
        d.structural_class = S_TRECHO
        return span(perp, 'Rua/Avenida do ponto citam o trecho')
    if not perp:
        d.structural_class = S_BLOCO
        blk = parse_quarteirao(row.get('Quarteirão'))
        a, b = (blk.get('ruaN'), blk.get('ruaS')) if via.startswith('Avenida') else (blk.get('avW'), blk.get('avE'))
        if not (a and b):
            d.structural_class = S_SEM_EVIDENCIA
            d.evidence.append('face sem perpendicular e Quarteirão sem as duas bordas')
            return d
        return span([a, b], 'fronteiras do Quarteirão do ponto')

    anchor_via = perp[0]
    d.anchor_other_via = anchor_via
    if anchor_via not in names:
        d.evidence.append('âncora %s × %s não existe no grafo' % (via, anchor_via))
        return d
    i = names.index(anchor_via)
    d.anchor = crossings[i][2]
    by_block, by_sib = _structural_side(src, pid, via, anchor_via)
    d.side_by_block, d.side_by_siblings = by_block, by_sib
    d.evidence.append('lado pelo quarteirão: %s' % (by_block or '—'))
    d.evidence.append('lado pelos irmãos: %s' % (by_sib or '—'))
    votes = {x for x in (by_block, by_sib) if x in OPPOSITE}
    if 'CONFLITO' in (by_block, by_sib) or len(votes) == 2:
        d.structural_class = S_AMBIGUO
        return d
    if not votes:
        d.structural_class = S_SEM_EVIDENCIA
        return d
    side = votes.pop()
    d.side = side
    d.n_evidence = sum(1 for x in (by_block, by_sib) if x == side)
    j = i + (-1 if side in LOWER_COORD_SIDES else 1)
    if not 0 <= j < len(crossings):
        d.structural_class = S_FIM_DE_VIA
        d.proposed_segment = (anchor_via,)
        d.proposed_crossing_ids = (d.anchor,)
        d.barrier_ids = barriers_at(src, via, anchor_via)
        d.corridor_evidence = _corridor_evidence(src, pid, via, anchor_via, side)
        d.evidence.append('%s termina em %s do lado do estande' % (via, anchor_via))
        if d.corridor_evidence:
            d.evidence.append('outro estande com face do lado oposto da via além da âncora (corredor)')
        return d
    lo, hi = sorted([crossings[i], crossings[j]])
    d.proposed_segment = (lo[1], hi[1])
    d.proposed_crossing_ids = (lo[2], hi[2])
    d.structural_class = S_LADO
    return _require_corridor(src, d, via, lo, hi)


def barriers_covering(src: Sources, via: str, a_via: str, b_via: str) -> tuple:
    """Barreiras cadastradas que cobrem o trecho inteiro (as duas pontas)."""
    hits = []
    ends = {a_via, b_via}
    for b in src.barreiras:
        lados = {b.get('Lado A'), b.get('Lado B')}
        r0, r1 = b.get('Rua inicial'), b.get('Rua final')
        if r0 and r0 == r1:
            if via == r0 and ends <= lados:
                hits.append(b['ID'])
        elif r0 and r1:
            if via.startswith('Avenida') and via in lados and ends <= {r0, r1}:
                hits.append(b['ID'])
    return tuple(sorted(hits))


def _require_corridor(src: Sources, d: StructuralDecision, via: str, lo, hi) -> StructuralDecision:
    """Todo trecho usado como suporte de um PA precisa de CORREDOR entre os dois
    cruzamentos. Usa só arestas CORREDOR (topologia), nunca ACESSO do ponto.
    Sem corredor: BARREIRA quando uma barreira cadastrada cobre o trecho;
    senão SEM_CORREDOR (dado inconsistente) — nunca coerente."""
    if src.corridor_linked(lo[2], hi[2], via):
        return d
    d.barrier_ids = barriers_covering(src, via, lo[1], hi[1])
    if d.barrier_ids:
        d.structural_class = S_BARREIRA
        d.evidence.append('trecho %s–%s sem corredor: barreira %s' % (lo[1], hi[1], ', '.join(d.barrier_ids)))
    else:
        d.structural_class = S_SEM_CORREDOR
        d.evidence.append('trecho %s–%s sem corredor e sem barreira cadastrada' % (lo[1], hi[1]))
    return d
