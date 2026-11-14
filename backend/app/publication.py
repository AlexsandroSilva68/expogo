"""Criação e publicação de revisões (ADR-F53-001, Fase 7).

**Estados.** Uma revisão está em preparação (`rascunho`), publicada ou
substituída. Por edição, no máximo uma de cada um dos dois primeiros, o
que é garantido também por índices únicos parciais no banco.

**Criação** ([create_revision]): só a partir da revisão **publicada**, e só
sem outra em preparação. A nova recebe `packageVersion` = maior + 1, uma
cópia dos dados da publicada (linhas novas, ver `copy_revision_data`) e,
como origem espacial, o pacote publicado dela: a base espacial e o
histórico de ids seguem dele. A revisão publicada não muda.

**Publicação** ([publish_revision]): exige a revisão em preparação, sem
pendências, e a exportação certificada **mais recente** dela. No momento da
publicação o pacote é montado de novo, com `publicadoEm` desse dia, e
precisa ser igual ao exportado (todos os arquivos byte a byte; no
manifesto, só `publicadoEm` pode mudar). Qualquer alteração depois da
exportação (cadastro, histórico de ids, origem) faz a publicação ser
recusada até uma nova exportação. A revisão 1 de uma edição que é o próprio
pacote de origem mantém o `publicadoEm` dela (o pacote já está no APK).

A revisão publicada anterior passa a substituída na mesma transação. As
duas operações travam a linha da edição (`FOR NO KEY UPDATE`): criações e
publicações da mesma edição são serializadas, e uma falha desfaz tudo (a
anterior continua publicada).
"""

from __future__ import annotations

from datetime import datetime, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from . import package_export as pkg
from .models import (
    AdminUser,
    Edition,
    EditionRevision,
    EditionStatus,
    PackageExport,
    RevisionStatus,
)
from .revision_data import copy_revision_data
from .storage import PlanStorage


class PublicationError(ValueError):
    """Operação recusada; `problems` traz cada motivo, para o administrador."""

    def __init__(self, problems: list[str]):
        self.problems = problems
        super().__init__(" ".join(problems))


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _lock_edition(session: Session, edition: Edition) -> Edition:
    """Trava a edição e relê as revisões dela (o estado depois da trava)."""
    session.execute(
        select(Edition.id)
        .where(Edition.id == edition.id)
        .with_for_update(key_share=True)
    )
    session.refresh(edition)
    for revision in edition.revisions:
        session.refresh(revision)
    return edition


def published_revision(edition: Edition) -> EditionRevision | None:
    return next(
        (r for r in edition.revisions if r.status == RevisionStatus.PUBLICADA), None
    )


def create_revision(
    session: Session, edition: Edition, *, created_by: AdminUser | None,
    from_revision: EditionRevision | None = None,
) -> EditionRevision:
    """Revisão nova em preparação, a partir da publicada ou, numa
    **restauração**, de [from_revision]: uma revisão anterior que já foi
    publicada (hoje substituída), com o pacote certificado dela.

    A restauração não reativa a revisão antiga: cria uma revisão nova, com
    `packageVersion` maior (o app só aceita versões crescentes), com os
    dados e a base espacial da escolhida. Ela passa pela mesma exportação,
    certificação e publicação de qualquer revisão. Nada é apagado: a
    publicada atual continua no ar até a nova ser publicada, e o histórico
    fica inteiro."""
    edition = _lock_edition(session, edition)
    if edition.status == EditionStatus.ARQUIVADA:
        raise PublicationError(["Uma edição arquivada não recebe revisões novas."])
    draft = next(
        (r for r in edition.revisions if r.status == RevisionStatus.RASCUNHO), None
    )
    if draft is not None:
        raise PublicationError([
            f"A revisão {draft.package_version} já está em preparação: publique-a "
            "antes de criar outra."
        ])
    if from_revision is not None:
        base = next((r for r in edition.revisions if r.id == from_revision.id), None)
        if base is None or base.status not in (RevisionStatus.PUBLICADA,
                                               RevisionStatus.SUBSTITUIDA):
            raise PublicationError([
                "Só é possível restaurar uma revisão desta edição que já foi publicada."
            ])
    else:
        base = published_revision(edition)
    export = pkg.published_export_of(session, base) if base else None
    if base is None or export is None:
        raise PublicationError([
            "A edição não tem revisão publicada com pacote: a revisão nova parte "
            "sempre de uma revisão publicada."
        ])
    target = EditionRevision(
        edition_id=edition.id,
        package_version=max(r.package_version for r in edition.revisions) + 1,
        source_revision_id=base.id,
    )
    session.add(target)
    session.flush()
    copy_revision_data(session, base, target)
    # A origem espacial da revisão nova é o pacote publicado da base.
    source = pkg.source_of(session, target)
    source.created_by_id = created_by.id if created_by else None
    source.package_version = export.package_version
    source.package_hash = export.package_hash
    source.files = dict(export.files)
    source.created_at = _now()
    session.flush()
    session.refresh(edition)
    return target


def _same_content(rebuilt: dict[str, bytes], approved: dict[str, bytes]) -> bool:
    if set(rebuilt) != set(approved):
        return False
    if any(rebuilt[p] != approved[p] for p in rebuilt if p != pkg.MANIFEST):
        return False
    a, b = pkg._manifest_of(rebuilt), pkg._manifest_of(approved)
    a.pop("publicadoEm", None)
    b.pop("publicadoEm", None)
    return a == b


def _activate(
    session: Session, edition: Edition, revision: EditionRevision, when: datetime
) -> None:
    revision.status = RevisionStatus.PUBLICADA
    revision.published_at = when
    edition.status = EditionStatus.PUBLICADA
    edition.published_at = edition.published_at or when
    session.flush()


def publication_problems(session: Session, revision: EditionRevision) -> list[str]:
    """Pendências que impedem publicar [revision] agora (vazio = pode),
    sem contar a conferência do pacote, feita na publicação."""
    from .editions import revision_issues  # evita import circular

    problems = []
    if revision.edition.status == EditionStatus.ARQUIVADA:
        problems.append("A edição está arquivada.")
    if revision.status != RevisionStatus.RASCUNHO:
        problems.append(f"A revisão {revision.package_version} não está em preparação.")
    problems += [i.text for i in revision_issues(session, revision)]
    if not pkg.exports_of(session, revision):
        problems.append(
            f"A revisão {revision.package_version} ainda não tem pacote exportado "
            "e certificado."
        )
    return problems


def publish_revision(
    session: Session,
    storage: PlanStorage,
    revision: EditionRevision,
    export_id: int,
    *,
    published_by: AdminUser | None,
) -> PackageExport:
    edition = _lock_edition(session, revision.edition)
    problems = publication_problems(session, revision)
    if problems:
        raise PublicationError(problems)
    latest = pkg.exports_of(session, revision)[0]
    if latest.id != export_id:
        raise PublicationError([
            "O pacote escolhido não é a exportação mais recente desta revisão: "
            "confira a página e publique de novo."
        ])
    when = _now()
    try:
        rebuilt = pkg.build_package(
            session, storage, revision, published_on=when.date()
        )
    except pkg.PackageError as e:
        raise PublicationError(e.problems) from None
    if not _same_content(rebuilt, pkg.load_files(storage, latest.files)):
        raise PublicationError([
            "Os dados da revisão mudaram depois da exportação: exporte e "
            "certifique de novo antes de publicar."
        ])
    published = PackageExport(
        revision_id=revision.id,
        created_by_id=published_by.id if published_by else None,
        package_version=revision.package_version,
        package_hash=pkg._sha256(rebuilt[pkg.MANIFEST]),
        files=pkg._store(storage, rebuilt),
        published_at=when,
    )
    session.add(published)
    previous = published_revision(edition)
    if previous is not None:
        previous.status = RevisionStatus.SUBSTITUIDA
    # A anterior sai antes de a nova entrar (índice de uma publicada).
    session.flush()
    _activate(session, edition, revision, when)
    return published
