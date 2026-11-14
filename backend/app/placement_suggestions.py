"""Sugestões de posição de estandes a partir da edição anterior.

Só há sugestão quando há **evidência suficiente**:

1. o estande da revisão em preparação está sem posição;
2. a edição tem uma edição de origem (foi preparada a partir dela), e a
   revisão mais recente da origem tem um estande com o **mesmo código**,
   posicionado;
3. a planta onde ele estava é **a mesma imagem** (mesmo SHA-256) de uma
   planta desta revisão.

Sem isso, nenhuma posição é inventada: o estande continua para o
posicionamento manual no editor. Nenhuma sugestão é aplicada sem o
administrador escolher; ao aplicar, o nó de chegada **não** é copiado
(continua a definir e conferir).
"""

from __future__ import annotations

from dataclasses import dataclass

from sqlalchemy.orm import Session

from .models import EditionRevision, FloorPlan, Stand
from .revision_data import is_positioned, set_stand_position


@dataclass(frozen=True)
class PlacementSuggestion:
    stand: Stand
    plan: FloorPlan
    x: float
    y: float
    source_label: str


def suggestions(session: Session, revision: EditionRevision) -> list[PlacementSuggestion]:
    source = revision.edition.source_edition
    if source is None or not source.revisions:
        return []
    origin = source.revisions[-1]
    plans_by_hash = {p.file_sha256: p for p in revision.floor_plans}
    origin_plans = {p.id: p for p in origin.floor_plans}
    previous = {s.code: s for s in origin.stands if is_positioned(s)}
    out = []
    for stand in sorted(revision.stands, key=lambda s: s.code):
        if is_positioned(stand):
            continue
        old = previous.get(stand.code)
        if old is None:
            continue
        old_plan = origin_plans.get(old.floor_plan_id)
        plan = plans_by_hash.get(old_plan.file_sha256) if old_plan else None
        if plan is None:
            continue
        if stand.floor_plan_id not in (None, plan.id):
            continue  # o estande já está em outra planta: decisão do administrador
        out.append(PlacementSuggestion(
            stand, plan, old.pos_x, old.pos_y,
            f"{source.name}, revisão {origin.package_version}, planta {old_plan.name}"))
    return out


def apply(session: Session, revision: EditionRevision, stand_ids: set[int]) -> int:
    """Aplica as sugestões escolhidas (recalculadas agora). Devolve
    quantas posições foram gravadas."""
    applied = 0
    for s in suggestions(session, revision):
        if s.stand.id in stand_ids:
            set_stand_position(session, revision, s.plan, s.stand, x=s.x, y=s.y)
            applied += 1
    return applied
