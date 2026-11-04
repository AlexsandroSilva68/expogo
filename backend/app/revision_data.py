"""Dados de uma revisão: plantas e estandes.

**Isolamento:** toda operação recebe a revisão e só enxerga as linhas dela.
Uma planta ou um estande de outra revisão (ou de outra edição) nunca é
aceito, nem para associar.

**Versionamento:** só uma revisão em **rascunho** (em preparação), de uma
edição não arquivada, pode ser alterada. Revisões publicadas ou
substituídas e edições arquivadas ficam somente leitura (ADR-F53-001,
Fase 7: uma edição publicada recebe alterações numa revisão nova).
"""

from __future__ import annotations

import math
import re

from sqlalchemy import select
from sqlalchemy.orm import Session, object_session

from .models import (
    AlignmentPoint,
    Edition,
    EditionRevision,
    EditionStatus,
    FloorPlan,
    RevisionStatus,
    Stand,
)
from .storage import PlanStorage, inspect_image

MAX_PLAN_NAME = 120
MAX_STAND_LABEL = 120
#: Identificação de estande: letras, números e separadores comuns
#: ("A-12", "B 03", "G.7", "Q/14"), até 32 caracteres.
STAND_CODE_PATTERN = re.compile(r"^[A-Z0-9](?:[A-Z0-9 .\-/]{0,30}[A-Z0-9])?$")


class RevisionDataError(ValueError):
    """Operação recusada; a mensagem é mostrada ao administrador."""


def is_editable(revision: EditionRevision) -> bool:
    return (
        revision.status == RevisionStatus.RASCUNHO
        and revision.edition.status != EditionStatus.ARQUIVADA
    )


def _require_editable(revision: EditionRevision) -> None:
    """Recusa a alteração de uma revisão não editável.

    Trava a edição com `FOR SHARE` e relê os estados (INT-B): a publicação
    trava a mesma edição com `FOR NO KEY UPDATE`, que conflita com esta
    trava. Ou a publicação termina antes (e a alteração vê a revisão
    publicada e é recusada), ou espera esta alteração confirmar (e então
    remonta o pacote, vê a diferença e recusa publicar o exportado). Duas
    alterações da mesma edição não se bloqueiam."""
    session = object_session(revision)
    if session is not None and revision.id is not None:
        session.execute(
            select(Edition.id)
            .where(Edition.id == revision.edition_id)
            .with_for_update(read=True)
        )
        session.refresh(revision, ["status"])
        session.refresh(revision.edition, ["status"])
    if not is_editable(revision):
        raise RevisionDataError(
            "Esta revisão não pode ser alterada: só revisões em preparação, de "
            "edições não arquivadas, são editáveis."
        )


# ---------------------------------------------------------------- plantas


def _clean_plan_name(name: str) -> str:
    name = (name or "").strip()
    if not name:
        raise RevisionDataError("Informe o nome da planta.")
    if len(name) > MAX_PLAN_NAME:
        raise RevisionDataError(
            f"O nome da planta pode ter no máximo {MAX_PLAN_NAME} caracteres."
        )
    return name


def _check_plan_name_free(
    session: Session, revision: EditionRevision, name: str, ignore_id: int | None
) -> None:
    query = select(FloorPlan.id).where(
        FloorPlan.revision_id == revision.id, FloorPlan.name == name
    )
    existing = session.scalar(query)
    if existing is not None and existing != ignore_id:
        raise RevisionDataError(f"Já existe uma planta chamada {name} nesta revisão.")


def add_floor_plan(
    session: Session,
    storage: PlanStorage,
    revision: EditionRevision,
    *,
    name: str,
    data: bytes,
    filename: str | None,
) -> FloorPlan:
    _require_editable(revision)
    name = _clean_plan_name(name)
    _check_plan_name_free(session, revision, name, None)
    info = inspect_image(data)
    sha256 = storage.save(data)
    plan = FloorPlan(
        revision_id=revision.id,
        name=name,
        file_sha256=sha256,
        content_type=info.content_type,
        byte_size=len(data),
        width=info.width,
        height=info.height,
        original_filename=(filename or None) and filename[:255],
    )
    session.add(plan)
    session.flush()
    return plan


def rename_floor_plan(
    session: Session, revision: EditionRevision, plan: FloorPlan, name: str
) -> None:
    _require_editable(revision)
    _require_same_revision(revision, plan)
    name = _clean_plan_name(name)
    _check_plan_name_free(session, revision, name, plan.id)
    plan.name = name
    session.flush()


def remove_floor_plan(
    session: Session, revision: EditionRevision, plan: FloorPlan
) -> None:
    """Remove a planta **desta revisão** (o arquivo, imutável, continua no
    armazenamento para outras revisões). Recusada se algum estande a usa."""
    _require_editable(revision)
    _require_same_revision(revision, plan)
    in_use = session.scalar(
        select(Stand.id).where(Stand.floor_plan_id == plan.id).limit(1)
    )
    if in_use is not None:
        raise RevisionDataError(
            "Esta planta tem estandes associados. Mova ou remova os estandes "
            "antes de remover a planta."
        )
    # Os pontos de alinhamento são dados desta planta e saem com ela.
    for point in session.scalars(
        select(AlignmentPoint).where(AlignmentPoint.floor_plan_id == plan.id)
    ):
        session.delete(point)
    session.delete(plan)
    session.flush()


def _require_same_revision(revision: EditionRevision, item) -> None:
    if item.revision_id != revision.id:
        raise RevisionDataError("Item de outra revisão.")


# ---------------------------------------------------------------- estandes


def normalize_stand_code(code: str) -> str:
    """Maiúsculas e espaços simples: "  a-12 " → "A-12"."""
    return " ".join((code or "").upper().split())


def _clean_stand_code(code: str) -> str:
    code = normalize_stand_code(code)
    if not STAND_CODE_PATTERN.fullmatch(code):
        raise RevisionDataError(
            "Identificação de estande inválida: use letras, números, espaço, "
            "ponto, hífen ou barra (ex.: A-12), com até 32 caracteres."
        )
    return code


def _clean_label(label: str | None) -> str | None:
    label = (label or "").strip()
    if len(label) > MAX_STAND_LABEL:
        raise RevisionDataError(
            f"A descrição pode ter no máximo {MAX_STAND_LABEL} caracteres."
        )
    return label or None


def _plan_of_revision(
    session: Session, revision: EditionRevision, plan_id: int | None
) -> FloorPlan | None:
    if plan_id is None:
        return None
    plan = session.get(FloorPlan, plan_id)
    if plan is None or plan.revision_id != revision.id:
        raise RevisionDataError("A planta escolhida não é desta revisão.")
    return plan


def _check_code_free(
    session: Session, revision: EditionRevision, code: str, ignore_id: int | None
) -> None:
    existing = session.scalar(
        select(Stand.id).where(Stand.revision_id == revision.id, Stand.code == code)
    )
    if existing is not None and existing != ignore_id:
        raise RevisionDataError(f"O estande {code} já existe nesta revisão.")


def add_stand(
    session: Session,
    revision: EditionRevision,
    *,
    code: str,
    label: str | None,
    plan_id: int | None,
) -> Stand:
    _require_editable(revision)
    code = _clean_stand_code(code)
    _check_code_free(session, revision, code, None)
    plan = _plan_of_revision(session, revision, plan_id)
    stand = Stand(
        revision_id=revision.id,
        code=code,
        label=_clean_label(label),
        floor_plan_id=plan.id if plan else None,
    )
    session.add(stand)
    session.flush()
    return stand


def update_stand(
    session: Session,
    revision: EditionRevision,
    stand: Stand,
    *,
    code: str,
    label: str | None,
    plan_id: int | None,
) -> None:
    _require_editable(revision)
    _require_same_revision(revision, stand)
    code = _clean_stand_code(code)
    _check_code_free(session, revision, code, stand.id)
    plan = _plan_of_revision(session, revision, plan_id)
    new_plan_id = plan.id if plan else None
    if new_plan_id != stand.floor_plan_id:
        # A posição é relativa à planta: em outra planta, não vale mais.
        if is_positioned(stand):
            _flag_arrival_review(stand)
        stand.pos_x = stand.pos_y = None
    stand.code = code
    stand.label = _clean_label(label)
    stand.floor_plan_id = new_plan_id
    session.flush()


def remove_stand(
    session: Session, revision: EditionRevision, stand: Stand
) -> None:
    """Recusada se algum expositor está vinculado ao estande."""
    _require_editable(revision)
    _require_same_revision(revision, stand)
    if stand.exhibitors:
        raise RevisionDataError(
            "Este estande tem expositores vinculados. Desvincule-os antes de "
            "remover o estande."
        )
    session.delete(stand)
    session.flush()


# ---------------------------------------------------------------- posição


#: Casas decimais guardadas: 1e-6 da largura de uma planta de 3.000 px é
#: 0,003 px, abaixo de qualquer clique.
POSITION_DECIMALS = 6


def parse_position(value: str | float | None) -> float:
    """Coordenada relativa (0 a 1) vinda do editor; recusa texto, NaN,
    infinito e valores fora da planta."""
    try:
        number = float(value)  # type: ignore[arg-type]
    except (TypeError, ValueError):
        raise RevisionDataError("Posição inválida.") from None
    if not math.isfinite(number) or not 0.0 <= number <= 1.0:
        raise RevisionDataError("A posição precisa estar dentro da planta.")
    return round(number, POSITION_DECIMALS)


def set_stand_position(
    session: Session,
    revision: EditionRevision,
    plan: FloorPlan,
    stand: Stand,
    *,
    x: str | float,
    y: str | float,
) -> None:
    """Posiciona o estande na planta, em coordenadas relativas à imagem.

    Um estande sem planta passa a ser desta planta. Um estande de **outra**
    planta é recusado: a troca de planta é feita no cadastro do estande, de
    propósito, e não por um clique no mapa.
    """
    _require_editable(revision)
    _require_same_revision(revision, plan)
    _require_same_revision(revision, stand)
    if stand.floor_plan_id not in (None, plan.id):
        raise RevisionDataError(
            f"O estande {stand.code} está em outra planta "
            f"({stand.floor_plan.name}). Troque a planta no cadastro do "
            "estande antes de posicioná-lo aqui."
        )
    pos_x, pos_y = parse_position(x), parse_position(y)
    if (stand.floor_plan_id, stand.pos_x, stand.pos_y) != (plan.id, pos_x, pos_y):
        _flag_arrival_review(stand)
    stand.floor_plan_id = plan.id
    stand.pos_x, stand.pos_y = pos_x, pos_y
    session.flush()


def clear_stand_position(
    session: Session, revision: EditionRevision, stand: Stand
) -> None:
    """Tira a posição; o estande continua na mesma planta."""
    _require_editable(revision)
    _require_same_revision(revision, stand)
    if is_positioned(stand):
        _flag_arrival_review(stand)
    stand.pos_x = stand.pos_y = None
    session.flush()


def is_positioned(stand: Stand) -> bool:
    return stand.pos_x is not None and stand.pos_y is not None


def _flag_arrival_review(stand: Stand) -> None:
    """O estande mudou de lugar: o nó de chegada é **mantido**, mas marcado
    para revisão antes da publicação (nunca trocado ou apagado sozinho)."""
    if stand.arrival_node_id:
        stand.arrival_needs_review = True


# ---------------------------------------------------------------- cópia


def copy_revision_data(
    session: Session, source: EditionRevision, target: EditionRevision
) -> None:
    """Copia plantas, estandes (com a posição na planta), expositores, a cópia
    do grafo, os pontos de alinhamento e o pacote de origem de [source] para [target] como
    **linhas novas**. A origem não é alterada; as imagens são compartilhadas
    pelo hash (imutáveis), sem copiar bytes; os vínculos expositor ↔
    estande apontam para os estandes copiados."""
    from .exhibitor_access import copy_space_links
    from .exhibitors import copy_exhibitors  # evita import circular
    from .graph_copy import copy_graph
    from .package_export import copy_package_source

    plan_ids: dict[int, int] = {}
    for plan in source.floor_plans:
        copy = FloorPlan(
            revision_id=target.id,
            name=plan.name,
            file_sha256=plan.file_sha256,
            content_type=plan.content_type,
            byte_size=plan.byte_size,
            width=plan.width,
            height=plan.height,
            original_filename=plan.original_filename,
        )
        session.add(copy)
        session.flush()
        plan_ids[plan.id] = copy.id
    stand_ids: dict[int, int] = {}
    for stand in source.stands:
        copy = Stand(
            revision_id=target.id,
            code=stand.code,
            label=stand.label,
            floor_plan_id=plan_ids.get(stand.floor_plan_id)
            if stand.floor_plan_id is not None
            else None,
            pos_x=stand.pos_x,
            pos_y=stand.pos_y,
            arrival_node_id=stand.arrival_node_id,
            arrival_needs_review=stand.arrival_needs_review,
        )
        session.add(copy)
        session.flush()
        stand_ids[stand.id] = copy.id
    exhibitor_ids = copy_exhibitors(session, source, target, stand_ids)
    # Associações com os espaços estáveis dos expositores (F6.1): pela
    # correspondência explícita da cópia, só dentro da mesma edição.
    copy_space_links(session, source, target, exhibitor_ids)
    copy_graph(session, source, target, plan_ids)
    copy_package_source(session, source, target)
