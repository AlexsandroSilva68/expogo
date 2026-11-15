"""Operações administrativas das edições (Painel Administrativo).

- **Trilha** ([audit]): toda operação relevante registra quem, quando e o
  quê em `admin_audit_events`, na mesma transação da operação.
- **Edição padrão** ([set_default_edition]): a edição que o aplicativo
  abre por padrão. Só uma edição não arquivada com revisão publicada pode
  ser a padrão; mais de uma edição pode estar publicada ao mesmo tempo
  (ABCasa 2026 publicada enquanto a 2027 é preparada ou também publicada).
  A troca é explícita, travada, auditada e reversível (basta escolher a
  anterior de novo; o histórico mostra qual era).
- **Duplicação seletiva** ([duplicate_selective]): a edição nova recebe só
  as estruturas escolhidas. Posições dos estandes, associações
  expositor ↔ estande e nós de chegada **não** são copiados por padrão:
  podem ter mudado de uma edição para outra. Acesso dos expositores
  (espaços, vínculos, convites) nunca passa de uma edição para outra.
- **Restauração**: ver `publication.create_revision(from_revision=...)`.
"""

from __future__ import annotations

from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import (
    AdminAuditEvent,
    AdminUser,
    Edition,
    EditionRevision,
    EditionStatus,
    FloorPlan,
    RevisionStatus,
    Stand,
    utcnow,
)

ACTION_LABELS = {
    "edicao_criada": "Edição criada",
    "edicao_duplicada": "Edição duplicada",
    "revisao_criada": "Revisão criada",
    "revisao_restaurada": "Restauração preparada",
    "revisao_publicada": "Revisão publicada",
    "edicao_padrao": "Edição padrão do aplicativo",
    "publicacao_moderada": "Publicação retirada pela moderação",
    "publicacao_liberada": "Publicação liberada pela moderação",
    "posicoes_sugeridas": "Posições aplicadas a partir de sugestões",
    "datas_feira": "Datas da feira",
}


class EditionAdminError(ValueError):
    """Operação recusada; a mensagem é mostrada ao administrador."""


def audit(
    session: Session, admin: AdminUser | None, action: str, summary: str, *,
    edition: Edition | None = None, revision: EditionRevision | None = None,
    details: dict | None = None,
) -> AdminAuditEvent:
    event = AdminAuditEvent(
        admin_id=admin.id if admin else None,
        edition_id=edition.id if edition else (revision.edition_id if revision else None),
        revision_id=revision.id if revision else None,
        action=action, summary=summary, details=details, created_at=utcnow(),
    )
    session.add(event)
    session.flush()
    return event


def history(session: Session, edition: Edition | None = None,
            limit: int = 100) -> list[AdminAuditEvent]:
    query = select(AdminAuditEvent).order_by(AdminAuditEvent.id.desc()).limit(limit)
    if edition is not None:
        query = query.where(AdminAuditEvent.edition_id == edition.id)
    return list(session.scalars(query))


# ------------------------------------------------------------ edição padrão


def default_edition(session: Session) -> Edition | None:
    return session.scalar(select(Edition).where(Edition.is_default.is_(True)))


def has_published_package(session: Session, edition: Edition) -> bool:
    from .package_export import published_export_of
    from .publication import published_revision

    revision = published_revision(edition)
    return revision is not None and published_export_of(session, revision) is not None


def set_default_edition(session: Session, edition: Edition, admin: AdminUser) -> Edition | None:
    """Define [edition] como a edição padrão do aplicativo. Devolve a
    padrão anterior (ou `None`).

    Trava, em ordem crescente de id, a edição escolhida e a padrão atual
    (`FOR UPDATE`): duas trocas simultâneas ficam em série, e o índice
    único parcial `uq_edicao_padrao` garante uma só padrão no banco."""
    ids = sorted({edition.id} | set(session.scalars(
        select(Edition.id).where(Edition.is_default.is_(True)))))
    locked = {e.id: e for e in session.scalars(
        select(Edition).where(Edition.id.in_(ids)).order_by(Edition.id)
        .with_for_update().execution_options(populate_existing=True))}
    target = locked[edition.id]
    for revision in target.revisions:
        session.refresh(revision)
    if target.status == EditionStatus.ARQUIVADA:
        raise EditionAdminError("Uma edição arquivada não pode ser a padrão.")
    if not has_published_package(session, target):
        raise EditionAdminError(
            "Só uma edição com revisão publicada pode ser a padrão do aplicativo.")
    previous = next((e for e in locked.values() if e.is_default and e.id != target.id),
                    None)
    if target.is_default:
        return None
    if previous is not None:
        previous.is_default = False
        session.flush()  # a anterior sai antes (índice de uma só padrão)
    target.is_default = True
    session.flush()
    audit(session, admin, "edicao_padrao",
          f"{target.name} passou a ser a edição padrão do aplicativo"
          + (f" (antes: {previous.name})." if previous else "."),
          edition=target,
          details={"anterior": previous.slug if previous else None,
                   "nova": target.slug})
    if previous is not None:
        audit(session, admin, "edicao_padrao",
              f"{previous.name} deixou de ser a edição padrão (nova: {target.name}).",
              edition=previous, details={"anterior": previous.slug, "nova": target.slug})
    return previous


# -------------------------------------------------------- duplicação seletiva


@dataclass(frozen=True)
class CopyOptions:
    plantas: bool = True
    estandes: bool = True
    posicoes: bool = False
    expositores: bool = True
    associacoes: bool = False
    grafo: bool = True

    @classmethod
    def from_form(cls, values: set[str]) -> CopyOptions:
        return cls(**{name: name in values for name in cls.__dataclass_fields__})

    def problems(self) -> list[str]:
        out = []
        if self.posicoes and not (self.plantas and self.estandes):
            out.append("Copiar as posições exige copiar as plantas e os estandes.")
        if self.associacoes and not (self.estandes and self.expositores):
            out.append("Copiar as associações exige copiar os estandes e os expositores.")
        return out


def duplicate_selective(
    session: Session, source: Edition, *, slug: str, name: str,
    options: CopyOptions, created_by: AdminUser | None,
) -> Edition:
    """Edição nova (rascunho) com as estruturas escolhidas da revisão mais
    recente de [source], como linhas novas. A origem nunca é alterada."""
    from . import editions as svc
    from .exhibitors import copy_exhibitors
    from .graph_copy import copy_graph
    from .package_export import copy_package_source

    problems = options.problems()
    if problems:
        raise EditionAdminError(" ".join(problems))
    edition = Edition(
        slug=svc._clean_slug(session, slug), name=svc._clean_name(name),
        status=EditionStatus.RASCUNHO, source_edition_id=source.id,
        created_by_id=created_by.id if created_by else None,
    )
    origin = svc.latest_revision(source)
    edition.revisions.append(EditionRevision(
        package_version=1, source_revision_id=origin.id if origin else None))
    session.add(edition)
    session.flush()
    target = edition.revisions[0]
    copied = []
    if origin is not None:
        plan_ids: dict[int, int] = {}
        if options.plantas:
            for plan in origin.floor_plans:
                copy = FloorPlan(
                    revision_id=target.id, name=plan.name, file_sha256=plan.file_sha256,
                    content_type=plan.content_type, byte_size=plan.byte_size,
                    width=plan.width, height=plan.height,
                    original_filename=plan.original_filename)
                session.add(copy)
                session.flush()
                plan_ids[plan.id] = copy.id
            copied.append(f"{len(plan_ids)} planta(s)")
        stand_ids: dict[int, int] = {}
        if options.estandes:
            for stand in origin.stands:
                keep = options.posicoes and stand.floor_plan_id in plan_ids
                copy = Stand(
                    revision_id=target.id, code=stand.code, label=stand.label,
                    floor_plan_id=plan_ids[stand.floor_plan_id] if keep else None,
                    pos_x=stand.pos_x if keep else None,
                    pos_y=stand.pos_y if keep else None,
                    arrival_node_id=stand.arrival_node_id if keep and options.grafo else None,
                    # Chegada copiada de outra edição: sempre a conferir.
                    arrival_needs_review=bool(keep and options.grafo and stand.arrival_node_id),
                )
                session.add(copy)
                session.flush()
                stand_ids[stand.id] = copy.id
            copied.append(f"{len(stand_ids)} estande(s)"
                          + (" com posições" if options.posicoes else " sem posições"))
        if options.expositores:
            # Sem as associações, os vínculos com estandes ficam de fora.
            if options.associacoes:
                copy_exhibitors(session, origin, target, stand_ids)
            else:
                _copy_without_links(session, origin, target)
            copied.append(f"{len(origin.exhibitors)} expositor(es)"
                          + (" com estandes" if options.associacoes else " sem estandes"))
        if options.grafo:
            copy_graph(session, origin, target, plan_ids)
            if not plan_ids:
                from .models import AlignmentPoint
                for point in session.scalars(select(AlignmentPoint).where(
                        AlignmentPoint.revision_id == target.id)):
                    session.delete(point)
            copy_package_source(session, origin, target)
            copied.append("grafo e base espacial")
    session.flush()
    audit(session, created_by, "edicao_duplicada",
          f"{edition.name} criada a partir de {source.name}: "
          + (", ".join(copied) if copied else "nada copiado") + ".",
          edition=edition, revision=target,
          details={"origem": source.slug, **options.__dict__})
    return edition


def _copy_without_links(session: Session, source: EditionRevision,
                        target: EditionRevision) -> None:
    from .models import Exhibitor

    for exhibitor in source.exhibitors:
        session.add(Exhibitor(revision_id=target.id, name=exhibitor.name,
                              category=exhibitor.category,
                              external_code=exhibitor.external_code,
                              source=exhibitor.source))
    session.flush()


# ------------------------------------------------------------- catálogo


def catalog_rows(session: Session) -> list[tuple[Edition, EditionRevision, object]]:
    """Edições não arquivadas com revisão publicada e pacote publicado."""
    from .models import PackageExport

    rows = session.execute(
        select(Edition, EditionRevision, PackageExport)
        .join(EditionRevision, EditionRevision.edition_id == Edition.id)
        .join(PackageExport, PackageExport.revision_id == EditionRevision.id)
        .where(Edition.status != EditionStatus.ARQUIVADA,
               EditionRevision.status == RevisionStatus.PUBLICADA,
               PackageExport.published_at.is_not(None))
        .order_by(Edition.slug)
    ).all()
    return [(e, r, p) for e, r, p in rows]


def revision_states(edition: Edition) -> dict[str, EditionRevision | None]:
    published = next((r for r in edition.revisions if r.status == RevisionStatus.PUBLICADA),
                     None)
    draft = next((r for r in edition.revisions if r.status == RevisionStatus.RASCUNHO), None)
    return {"publicada": published, "rascunho": draft}

