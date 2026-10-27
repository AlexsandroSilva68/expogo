"""Modelo de dados do painel.

Hierarquia (ADR-F53-001, D1 e D4):

- **Edição** (`editions`): uma realização da feira, identificada por um
  `slug` imutável (o `editionId` do app, ex.: ``abcasa-2026``).
- **Revisão** (`edition_revisions`): uma versão dos dados de uma edição, com
  `package_version` inteiro e crescente.

**Os dados espaciais e cadastrais pertencem à revisão, não ao sistema.**
As tabelas futuras de planta, estandes, expositores e grafo terão uma chave
estrangeira para `edition_revisions.id`. Assim cada edição tem dados
independentes, e duplicar uma edição significa copiar as linhas da revisão
de origem para uma revisão nova, sem tocar na original. Nesta etapa essas
tabelas ainda não existem: a revisão só registra versão, estado e origem.
"""

from __future__ import annotations

import enum
from datetime import UTC, datetime

from sqlalchemy import (
    DateTime,
    Enum,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


def utcnow() -> datetime:
    return datetime.now(UTC)


class Base(DeclarativeBase):
    pass


class AdminUser(Base):
    __tablename__ = "admin_users"

    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(254), unique=True)
    #: Hash Argon2id. A senha em texto nunca é guardada.
    password_hash: Mapped[str] = mapped_column(String(255))
    is_active: Mapped[bool] = mapped_column(default=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    last_login_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )


class LoginAttempt(Base):
    """Falha de login recente (ver `app/throttle.py`)."""

    __tablename__ = "login_attempts"

    id: Mapped[int] = mapped_column(primary_key=True)
    #: E-mail como digitado (normalizado), exista ou não um administrador.
    email: Mapped[str] = mapped_column(String(254), index=True)
    ip: Mapped[str] = mapped_column(String(64), index=True)
    attempted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), index=True
    )


class EditionStatus(enum.StrEnum):
    """Ciclo de vida de uma edição no painel."""

    RASCUNHO = "rascunho"
    EM_TESTE = "em_teste"
    PUBLICADA = "publicada"
    ARQUIVADA = "arquivada"


class RevisionStatus(enum.StrEnum):
    RASCUNHO = "rascunho"
    PUBLICADA = "publicada"
    SUBSTITUIDA = "substituida"


class Edition(Base):
    __tablename__ = "editions"

    id: Mapped[int] = mapped_column(primary_key=True)
    #: `editionId` do app: `[a-z0-9]+(-[a-z0-9]+)*`, imutável (ADR D1).
    slug: Mapped[str] = mapped_column(String(64), unique=True)
    name: Mapped[str] = mapped_column(String(120))
    status: Mapped[EditionStatus] = mapped_column(
        Enum(EditionStatus, native_enum=False, length=20,
             values_callable=lambda e: [m.value for m in e]),
        default=EditionStatus.RASCUNHO,
    )
    #: Edição de onde esta foi duplicada, se for o caso.
    source_edition_id: Mapped[int | None] = mapped_column(
        ForeignKey("editions.id"), default=None
    )
    created_by_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )
    published_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )

    revisions: Mapped[list[EditionRevision]] = relationship(
        back_populates="edition",
        order_by="EditionRevision.package_version",
        foreign_keys="EditionRevision.edition_id",
    )
    source_edition: Mapped[Edition | None] = relationship(
        remote_side=[id], foreign_keys=[source_edition_id]
    )


class EditionRevision(Base):
    __tablename__ = "edition_revisions"
    __table_args__ = (
        UniqueConstraint("edition_id", "package_version",
                         name="uq_revision_version"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    edition_id: Mapped[int] = mapped_column(ForeignKey("editions.id"))
    #: `packageVersion` do manifesto: inteiro crescente dentro da edição.
    package_version: Mapped[int] = mapped_column(Integer)
    status: Mapped[RevisionStatus] = mapped_column(
        Enum(RevisionStatus, native_enum=False, length=20,
             values_callable=lambda e: [m.value for m in e]),
        default=RevisionStatus.RASCUNHO,
    )
    #: Revisão de onde os dados virão quando a cópia for implementada.
    source_revision_id: Mapped[int | None] = mapped_column(
        ForeignKey("edition_revisions.id"), default=None
    )
    notes: Mapped[str | None] = mapped_column(Text, default=None)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    published_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )

    edition: Mapped[Edition] = relationship(
        back_populates="revisions", foreign_keys=[edition_id]
    )
    floor_plans: Mapped[list[FloorPlan]] = relationship(
        back_populates="revision", order_by="FloorPlan.name"
    )
    stands: Mapped[list[Stand]] = relationship(
        back_populates="revision", order_by="Stand.code"
    )


class FloorPlan(Base):
    """Planta de uma revisão: só metadados; a imagem fica no armazenamento,
    endereçada por `file_sha256` (ver `app/storage.py`)."""

    __tablename__ = "floor_plans"
    __table_args__ = (
        UniqueConstraint("revision_id", "name", name="uq_floor_plan_name"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    name: Mapped[str] = mapped_column(String(120))
    file_sha256: Mapped[str] = mapped_column(String(64))
    content_type: Mapped[str] = mapped_column(String(32))
    byte_size: Mapped[int] = mapped_column(Integer)
    width: Mapped[int] = mapped_column(Integer)
    height: Mapped[int] = mapped_column(Integer)
    original_filename: Mapped[str | None] = mapped_column(
        String(255), default=None
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )

    revision: Mapped[EditionRevision] = relationship(
        back_populates="floor_plans"
    )


class Stand(Base):
    """Estande de uma revisão, com a identificação oficial (`code`)."""

    __tablename__ = "stands"
    __table_args__ = (
        UniqueConstraint("revision_id", "code", name="uq_stand_code"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    #: Planta em que o estande fica (da mesma revisão), se já definida.
    floor_plan_id: Mapped[int | None] = mapped_column(
        ForeignKey("floor_plans.id"), default=None
    )
    #: Identificação oficial do estande na feira (ex.: "A-12").
    code: Mapped[str] = mapped_column(String(32))
    #: Descrição livre opcional (ex.: "Esquina com a Rua 7").
    label: Mapped[str | None] = mapped_column(String(120), default=None)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )

    revision: Mapped[EditionRevision] = relationship(back_populates="stands")
    floor_plan: Mapped[FloorPlan | None] = relationship()
