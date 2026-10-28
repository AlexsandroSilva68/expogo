"""Modelo de dados do painel.

Hierarquia (ADR-F53-001, D1 e D4):

- **Edição** (`editions`): uma realização da feira, identificada por um
  `slug` imutável (o `editionId` do app, ex.: ``abcasa-2026``).
- **Revisão** (`edition_revisions`): uma versão dos dados de uma edição, com
  `package_version` inteiro e crescente.

**Os dados espaciais e cadastrais pertencem à revisão, não ao sistema.**
Plantas, estandes e expositores (e, no futuro, o grafo) têm uma chave
estrangeira para `edition_revisions.id`. Assim cada edição tem dados
independentes, e duplicar uma edição copia as linhas da revisão de origem
para uma revisão nova, sem tocar na original.
"""

from __future__ import annotations

import enum
from datetime import UTC, datetime

from sqlalchemy import (
    Column,
    Boolean,
    DateTime,
    Enum,
    Float,
    ForeignKey,
    Integer,
    JSON,
    String,
    Table,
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
    exhibitors: Mapped[list[Exhibitor]] = relationship(
        back_populates="revision", order_by="Exhibitor.name"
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
    #: Posição na planta (`floor_plan`), em fração da largura e da altura da
    #: imagem: 0 a 1, origem no canto superior esquerdo, y para baixo. Não
    #: depende do tamanho da tela nem do zoom; o pixel é `pos_x * width`.
    #: Ambos nulos = estande ainda não posicionado.
    pos_x: Mapped[float | None] = mapped_column(Float, default=None)
    pos_y: Mapped[float | None] = mapped_column(Float, default=None)
    #: Nó de chegada (APROXIMACAO) na cópia do grafo da revisão, escolhido
    #: pelo administrador. É uma referência ao id do nó: o grafo não muda.
    arrival_node_id: Mapped[str | None] = mapped_column(String(120), default=None)
    #: O estande mudou de lugar depois da escolha do nó de chegada: o nó é
    #: mantido, mas precisa ser revisto (escolhido de novo ou confirmado)
    #: antes da publicação.
    arrival_needs_review: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )

    revision: Mapped[EditionRevision] = relationship(back_populates="stands")
    floor_plan: Mapped[FloorPlan | None] = relationship()
    exhibitors: Mapped[list[Exhibitor]] = relationship(
        secondary="exhibitor_stands",
        back_populates="stands",
        order_by="Exhibitor.name",
    )


#: Vínculo expositor ↔ estande (muitos para muitos, sempre da mesma revisão:
#: a regra é garantida pelo serviço `app/exhibitors.py`).
exhibitor_stands = Table(
    "exhibitor_stands",
    Base.metadata,
    Column(
        "exhibitor_id", ForeignKey("exhibitors.id"), primary_key=True
    ),
    Column("stand_id", ForeignKey("stands.id"), primary_key=True),
)


class ImportStatus(enum.StrEnum):
    PENDENTE = "pendente"
    APLICADA = "aplicada"


class ImportKind(enum.StrEnum):
    """O que a planilha cadastra (também é o trecho do endereço)."""

    EXPOSITORES = "expositores"
    ESTANDES = "estandes"


class SpreadsheetImport(Base):
    """Planilha de expositores ou de estandes enviada para uma revisão.

    Guarda as linhas lidas (já como texto) até a confirmação; aplicada, fica
    como registro do que foi importado, com o resumo.
    """

    __tablename__ = "spreadsheet_imports"

    id: Mapped[int] = mapped_column(primary_key=True)
    kind: Mapped[ImportKind] = mapped_column(
        Enum(ImportKind, native_enum=False, length=20,
             values_callable=lambda e: [m.value for m in e]),
        default=ImportKind.EXPOSITORES,
    )
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    created_by_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    filename: Mapped[str] = mapped_column(String(255))
    file_format: Mapped[str] = mapped_column(String(8))
    headers: Mapped[list] = mapped_column(JSON)
    rows: Mapped[list] = mapped_column(JSON)
    status: Mapped[ImportStatus] = mapped_column(
        Enum(ImportStatus, native_enum=False, length=20,
             values_callable=lambda e: [m.value for m in e]),
        default=ImportStatus.PENDENTE,
    )
    summary: Mapped[dict | None] = mapped_column(JSON, default=None)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    applied_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )


class ExhibitorSource(enum.StrEnum):
    """De onde veio o cadastro: o painel ou (no futuro) uma planilha."""

    MANUAL = "manual"
    PLANILHA = "planilha"


class Exhibitor(Base):
    """Expositor de uma revisão."""

    __tablename__ = "exhibitors"
    __table_args__ = (
        UniqueConstraint(
            "revision_id", "external_code", name="uq_exhibitor_external_code"
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    name: Mapped[str] = mapped_column(String(150))
    category: Mapped[str | None] = mapped_column(String(80), default=None)
    #: Código do expositor na planilha do organizador (ex.: "EXP001"),
    #: único na revisão quando informado. É a chave pela qual a futura
    #: importação atualiza um cadastro existente em vez de duplicá-lo.
    external_code: Mapped[str | None] = mapped_column(String(32), default=None)
    source: Mapped[ExhibitorSource] = mapped_column(
        Enum(ExhibitorSource, native_enum=False, length=20,
             values_callable=lambda e: [m.value for m in e]),
        default=ExhibitorSource.MANUAL,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )

    revision: Mapped[EditionRevision] = relationship(
        back_populates="exhibitors"
    )
    stands: Mapped[list[Stand]] = relationship(
        secondary=exhibitor_stands,
        back_populates="exhibitors",
        order_by="Stand.code",
    )


class GraphCopy(Base):
    """Cópia **somente leitura** do grafo de navegação de uma revisão.

    Feita a partir dos CSVs da base espacial (`nos.csv`, `arestas.csv` e,
    se houver, `arestas_geometria.csv`), com o hash de cada arquivo. Serve
    para ver o grafo sobre a planta e alinhar os dois; o painel nunca altera
    nós, arestas ou coordenadas, e o app continua usando os próprios
    arquivos. As coordenadas ficam como no CSV: imagem, +y para baixo.
    """

    __tablename__ = "graph_copies"

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), unique=True
    )
    created_by_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    #: {"nos.csv": {"sha256": ..., "bytes": ...}, ...}
    source_files: Mapped[dict] = mapped_column(JSON)
    node_count: Mapped[int] = mapped_column(Integer)
    edge_count: Mapped[int] = mapped_column(Integer)
    #: [[id, tipo, rotulo, x, y], ...]
    nodes: Mapped[list] = mapped_column(JSON)
    #: [[id, origem, destino, peso, tipo, via, sentido], ...]. Cópias feitas
    #: antes da validação de rotas têm só os 5 primeiros campos.
    edges: Mapped[list] = mapped_column(JSON)
    #: {id_aresta: [[x, y], ...]} — pontos intermediários, em ordem.
    geometry: Mapped[dict] = mapped_column(JSON)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )


class AlignmentPoint(Base):
    """Ponto de referência do alinhamento planta ↔ grafo: o nó `node_id`
    da cópia do grafo fica, na imagem da planta, em (`plan_x`, `plan_y`) —
    fração da largura e da altura, como a posição dos estandes."""

    __tablename__ = "alignment_points"
    __table_args__ = (
        UniqueConstraint("floor_plan_id", "node_id", name="uq_alignment_node"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    floor_plan_id: Mapped[int] = mapped_column(
        ForeignKey("floor_plans.id"), index=True
    )
    node_id: Mapped[str] = mapped_column(String(120))
    plan_x: Mapped[float] = mapped_column(Float)
    plan_y: Mapped[float] = mapped_column(Float)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
