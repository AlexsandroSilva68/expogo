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
from datetime import UTC, date, datetime

from sqlalchemy import (
    CheckConstraint,
    Column,
    Boolean,
    Date,
    DateTime,
    Enum,
    Float,
    ForeignKey,
    Index,
    Integer,
    JSON,
    String,
    Table,
    Text,
    UniqueConstraint,
    text,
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
    __table_args__ = (
        # No máximo uma edição padrão do aplicativo (Painel Administrativo).
        Index("uq_edicao_padrao", "is_default", unique=True,
              sqlite_where=text("is_default"), postgresql_where=text("is_default")),
        # Datas da feira coerentes (fluxo de acessos dos expositores).
        CheckConstraint(
            "fair_starts_on IS NULL OR fair_ends_on IS NULL "
            "OR fair_ends_on >= fair_starts_on",
            name="ck_edicao_datas_feira",
        ),
    )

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
    #: A edição que o aplicativo abre por padrão. Só uma edição com revisão
    #: publicada pode ser a padrão; a troca é explícita e auditada
    #: (`app/edition_admin.py`).
    is_default: Mapped[bool] = mapped_column(Boolean, default=False)
    #: Primeiro e último dia da feira (datas locais, America/Sao_Paulo).
    #: `None` até o administrador cadastrar: nunca inventadas. O último dia
    #: define a validade padrão dos acessos (`app/access_validity.py`).
    fair_starts_on: Mapped[date | None] = mapped_column(Date, default=None)
    fair_ends_on: Mapped[date | None] = mapped_column(Date, default=None)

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
        # ADR-F53-001, Fase 7: no máximo uma revisão publicada e uma em
        # preparação por edição, garantido também pelo banco.
        Index("uq_revisao_publicada", "edition_id", unique=True,
              sqlite_where=text("status = 'publicada'"),
              postgresql_where=text("status = 'publicada'")),
        Index("uq_revisao_em_preparacao", "edition_id", unique=True,
              sqlite_where=text("status = 'rascunho'"),
              postgresql_where=text("status = 'rascunho'")),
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


class PackageSource(Base):
    """Pacote espacial **de origem** de uma revisão (ADR-F53-001, Fase 6).

    Um pacote certificado completo (manifesto, 6 CSVs e planta), guardado
    byte a byte no armazenamento endereçado pelo conteúdo; aqui ficam só o
    inventário e a identidade. É a base de toda exportação da revisão: o
    painel aplica sobre ele apenas as alterações autorizadas, sem
    reconstruir nada a partir da cópia do grafo.
    """

    __tablename__ = "package_sources"

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), unique=True
    )
    created_by_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    #: `editionId` e `packageVersion` do manifesto de origem.
    edition_slug: Mapped[str] = mapped_column(String(64))
    package_version: Mapped[int] = mapped_column(Integer)
    #: SHA-256 do manifesto (`packageHash`).
    package_hash: Mapped[str] = mapped_column(String(64))
    #: {caminho publicado: {"sha256": ..., "bytes": ...}}
    files: Mapped[dict] = mapped_column(JSON)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )


class PackageExport(Base):
    """Pacote exportado e certificado de uma revisão (Fase 6), guardado
    para uso posterior pela publicação. Imutável: cada exportação é uma
    linha nova."""

    __tablename__ = "package_exports"

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    created_by_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    package_version: Mapped[int] = mapped_column(Integer)
    package_hash: Mapped[str] = mapped_column(String(64))
    files: Mapped[dict] = mapped_column(JSON)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    #: Preenchido só no pacote **publicado** da revisão (Fase 7): o que foi
    #: montado no momento da publicação, com `publicadoEm` desse dia.
    published_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )


class IdChangeKind(enum.StrEnum):
    RETIRADO = "retirado"
    REATIVADO = "reativado"


class RevisionIdChange(Base):
    """Mudança no histórico de ids de lugar registrada numa revisão (D3,
    Fase 7): a retirada de um id que saiu da base espacial, ou a reativação
    (com justificativa) de um id retirado numa revisão publicada. O
    histórico acumulado vem do pacote publicado anterior; aqui ficam só as
    mudanças desta revisão."""

    __tablename__ = "revision_id_changes"
    __table_args__ = (
        UniqueConstraint("revision_id", "place_id", name="uq_id_change"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    place_id: Mapped[str] = mapped_column(String(32))
    kind: Mapped[IdChangeKind] = mapped_column(
        Enum(IdChangeKind, native_enum=False, length=20,
             values_callable=lambda e: [m.value for m in e]),
    )
    justification: Mapped[str | None] = mapped_column(Text, default=None)
    created_by_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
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


# =========================================================== identidade (F6.1)
#
# Usuários externos (compradores, responsáveis e funcionários dos
# expositores), separados de `admin_users`: o administrador do ExpoGo
# continua só com a autenticação do painel. Ver `app/identity.py`,
# `app/exhibitor_access.py`, `app/authz.py` e docs/ExpoGo_F61_Identidade.md.


def _enum(cls: type[enum.StrEnum]) -> Enum:
    return Enum(cls, native_enum=False, length=20,
                values_callable=lambda e: [m.value for m in e])


class AppUser(Base):
    """Conta pessoal no ExpoGo. Todo usuário é comprador; os vínculos com
    expositores ficam em `exhibitor_memberships`."""

    __tablename__ = "app_users"

    id: Mapped[int] = mapped_column(primary_key=True)
    #: Normalizado (minúsculas, sem espaços nas pontas) e único.
    email: Mapped[str] = mapped_column(String(254), unique=True)
    name: Mapped[str] = mapped_column(String(120))
    #: Nome exibido publicamente (opcional).
    public_name: Mapped[str | None] = mapped_column(String(60), default=None)
    #: Hash Argon2id (`app/security.py`). A senha em texto nunca é guardada.
    password_hash: Mapped[str] = mapped_column(String(255))
    #: `None` enquanto o e-mail não foi verificado.
    email_verified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    is_active: Mapped[bool] = mapped_column(default=True)
    #: Geração das credenciais. Sobe a cada redefinição de senha,
    #: revogação global ou desativação. Uma sessão só é emitida se a
    #: geração lida junto com a senha ainda for a atual (conferida com a
    #: linha travada), e só vale enquanto a geração dela for a da conta.
    auth_generation: Mapped[int] = mapped_column(
        Integer, default=0, server_default="0"
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )
    password_changed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )


class SessionPurpose(enum.StrEnum):
    """Finalidade da sessão: o app (pessoal) ou o Portal do Expositor."""

    MOBILE = "mobile"
    PORTAL = "portal"


#: Condição dos índices parciais (mesmo texto no SQLite e no PostgreSQL).
_PORTAL_ATIVA = "purpose = 'portal' AND revoked_at IS NULL"
_RESPONSAVEL_ATIVO = "role = 'responsavel' AND status = 'ativo'"


class UserSession(Base):
    """Sessão revogável. O token é opaco e só o SHA-256 dele fica no banco.

    No Portal do Expositor, no máximo **uma** sessão ativa por conta
    (índice parcial `uq_portal_session_ativa`); as sessões do app não têm
    esse limite.
    """

    __tablename__ = "user_sessions"
    __table_args__ = (
        Index(
            "uq_portal_session_ativa",
            "user_id",
            unique=True,
            sqlite_where=text(_PORTAL_ATIVA),
            postgresql_where=text(_PORTAL_ATIVA),
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"), index=True)
    purpose: Mapped[SessionPurpose] = mapped_column(_enum(SessionPurpose))
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    #: `AppUser.auth_generation` no momento da emissão.
    auth_generation: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    last_used_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: Motivo da revogação (logout, renovada, nova_sessao_portal, ...).
    revoked_reason: Mapped[str | None] = mapped_column(String(40), default=None)
    #: Sessão que esta substituiu numa renovação.
    rotated_from_id: Mapped[int | None] = mapped_column(
        ForeignKey("user_sessions.id"), default=None
    )

    user: Mapped[AppUser] = relationship()


class TokenPurpose(enum.StrEnum):
    VERIFY_EMAIL = "verificar_email"
    RESET_PASSWORD = "redefinir_senha"


class UserToken(Base):
    """Token de uso único (verificação de e-mail, recuperação de senha).
    Só o SHA-256 fica no banco; o consumo é atômico."""

    __tablename__ = "user_tokens"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"), index=True)
    purpose: Mapped[TokenPurpose] = mapped_column(_enum(TokenPurpose))
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    consumed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: Invalidado sem uso (um token novo da mesma finalidade foi emitido,
    #: ou a senha foi redefinida).
    revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )


class SpaceStatus(enum.StrEnum):
    PENDENTE = "pendente"
    ATIVO = "ativo"
    SUSPENSO = "suspenso"


class ExhibitorSpace(Base):
    """Identidade **estável** de um expositor dentro de uma edição.

    `exhibitors` pertence a uma revisão e muda de id quando ela é copiada;
    o espaço não. A autorização usa sempre o espaço, nunca `Exhibitor.id`.
    Só o administrador cria, habilita ou suspende um espaço.
    """

    __tablename__ = "exhibitor_spaces"

    id: Mapped[int] = mapped_column(primary_key=True)
    #: Identificador público, aleatório (não enumerável), usado na API.
    public_id: Mapped[str] = mapped_column(String(32), unique=True)
    edition_id: Mapped[int] = mapped_column(
        ForeignKey("editions.id"), index=True
    )
    display_name: Mapped[str] = mapped_column(String(150))
    status: Mapped[SpaceStatus] = mapped_column(
        _enum(SpaceStatus), default=SpaceStatus.PENDENTE
    )
    created_by_admin_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    enabled_by_admin_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    enabled_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    suspended_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: Fim da validade do acesso empresarial nesta edição: instante UTC
    #: **exclusivo** (vale enquanto agora < access_ends_at). `None`: sem
    #: expiração automática (edição sem datas ou espaço antigo). Ver
    #: `app/access_validity.py`.
    access_ends_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: E-mail de contato da empresa: para onde vai o convite de acesso
    #: principal (manual ou pela planilha de contatos). `None`: ainda não
    #: informado; nunca deduzido.
    contact_email: Mapped[str | None] = mapped_column(String(254), default=None)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )

    edition: Mapped[Edition] = relationship()


class ExhibitorSpaceLink(Base):
    """Associação explícita, feita pelo administrador, entre o espaço e o
    cadastro do expositor numa revisão. Nunca inferida por nome ou código.
    Copiada junto com a revisão, para o expositor copiado correspondente,
    só dentro da mesma edição (`app/exhibitor_access.copy_space_links`)."""

    __tablename__ = "exhibitor_space_links"
    __table_args__ = (
        UniqueConstraint("space_id", "revision_id", name="uq_space_link_revision"),
        UniqueConstraint("exhibitor_id", name="uq_space_link_exhibitor"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    space_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_spaces.id"), index=True
    )
    revision_id: Mapped[int] = mapped_column(
        ForeignKey("edition_revisions.id"), index=True
    )
    exhibitor_id: Mapped[int] = mapped_column(ForeignKey("exhibitors.id"))
    created_by_admin_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    #: Associação da revisão de origem, quando esta veio de uma cópia.
    copied_from_id: Mapped[int | None] = mapped_column(
        ForeignKey("exhibitor_space_links.id"), default=None
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )


class MembershipRole(enum.StrEnum):
    #: Acesso administrativo principal da empresa (Portal do Expositor).
    RESPONSAVEL = "responsavel"
    #: Conta pessoal de um funcionário autorizado (publica pelo app).
    FUNCIONARIO = "funcionario"


class MembershipStatus(enum.StrEnum):
    ATIVO = "ativo"
    SUSPENSO = "suspenso"
    #: Definitivo: voltar exige um convite novo. A linha é mantida
    #: (histórico).
    REVOGADO = "revogado"


class ExhibitorMembership(Base):
    """Vínculo de uma conta com um espaço de expositor.

    Um usuário pode ter vínculos com vários espaços, independentes entre
    si. Cada espaço tem no máximo **um** responsável ativo
    (`uq_space_responsavel_ativo`).
    """

    __tablename__ = "exhibitor_memberships"
    __table_args__ = (
        UniqueConstraint("user_id", "space_id", name="uq_membership_user_space"),
        Index(
            "uq_space_responsavel_ativo",
            "space_id",
            unique=True,
            sqlite_where=text(_RESPONSAVEL_ATIVO),
            postgresql_where=text(_RESPONSAVEL_ATIVO),
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"), index=True)
    space_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_spaces.id"), index=True
    )
    role: Mapped[MembershipRole] = mapped_column(_enum(MembershipRole))
    status: Mapped[MembershipStatus] = mapped_column(
        _enum(MembershipStatus), default=MembershipStatus.ATIVO
    )
    granted_by_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("app_users.id"), default=None
    )
    granted_by_admin_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    #: Convite que criou ou reativou este vínculo.
    invitation_id: Mapped[int | None] = mapped_column(
        ForeignKey("exhibitor_invitations.id"), default=None
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )
    #: Última suspensão e última revogação. Não são apagadas quando o
    #: vínculo volta (o histórico completo está em
    #: `exhibitor_membership_events`).
    suspended_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )

    user: Mapped[AppUser] = relationship(foreign_keys=[user_id])
    space: Mapped[ExhibitorSpace] = relationship()
    permission_rows: Mapped[list[MembershipPermission]] = relationship(
        cascade="all, delete-orphan", order_by="MembershipPermission.permission"
    )


class MembershipPermission(Base):
    """Permissão concedida a um funcionário (o responsável tem todas pelo
    papel; ver `app/exhibitor_access.py`)."""

    __tablename__ = "exhibitor_membership_permissions"

    membership_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_memberships.id"), primary_key=True
    )
    permission: Mapped[str] = mapped_column(String(40), primary_key=True)


class MembershipEventKind(enum.StrEnum):
    CONCEDIDO = "concedido"
    PERMISSOES = "permissoes_alteradas"
    SUSPENSO = "suspenso"
    REATIVADO = "reativado"
    REVOGADO = "revogado"


class MembershipEvent(Base):
    """Histórico de um vínculo: concessão (com o convite), mudanças de
    permissão, suspensões, reativações e revogações. Só acrescenta."""

    __tablename__ = "exhibitor_membership_events"

    id: Mapped[int] = mapped_column(primary_key=True)
    membership_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_memberships.id"), index=True
    )
    kind: Mapped[MembershipEventKind] = mapped_column(_enum(MembershipEventKind))
    #: Permissões em vigor depois do evento, separadas por vírgula.
    permissions: Mapped[str] = mapped_column(String(200), default="")
    actor_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("app_users.id"), default=None
    )
    actor_admin_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    invitation_id: Mapped[int | None] = mapped_column(
        ForeignKey("exhibitor_invitations.id"), default=None
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )


#: Convite ainda pendente (nem aceito, nem revogado; expirado ainda conta).
_CONVITE_PENDENTE = "accepted_at IS NULL AND revoked_at IS NULL"


class ExhibitorInvitation(Base):
    """Convite de uso único para um e-mail definido. Só o SHA-256 do token
    fica no banco; a aceitação é atômica.

    No máximo **um** convite pendente por espaço e e-mail
    (`uq_convite_pendente`, F6.2/E5): a emissão revoga o anterior sob a
    trava do espaço, e o índice é a última defesa contra duas emissões
    simultâneas."""

    __tablename__ = "exhibitor_invitations"
    __table_args__ = (
        Index(
            "uq_convite_pendente",
            "space_id",
            "email",
            unique=True,
            sqlite_where=text(_CONVITE_PENDENTE),
            postgresql_where=text(_CONVITE_PENDENTE),
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    space_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_spaces.id"), index=True
    )
    #: Destinatário, normalizado. Só a conta verificada com este e-mail
    #: pode aceitar.
    email: Mapped[str] = mapped_column(String(254), index=True)
    role: Mapped[MembershipRole] = mapped_column(_enum(MembershipRole))
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    issued_by_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("app_users.id"), default=None
    )
    issued_by_admin_id: Mapped[int | None] = mapped_column(
        ForeignKey("admin_users.id"), default=None
    )
    accepted_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    accepted_by_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("app_users.id"), default=None
    )
    revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: Como o código chegou ao destinatário: `email` (enviado pelo
    #: provedor) ou `manual` (mostrado a quem emitiu, para repasse). Só o
    #: aceite de um convite **por e-mail** confirma o e-mail da conta.
    #: `None` em convites antigos: tratado como manual.
    delivery: Mapped[str | None] = mapped_column(String(20), default=None)

    space: Mapped[ExhibitorSpace] = relationship()
    permission_rows: Mapped[list[InvitationPermission]] = relationship(
        cascade="all, delete-orphan", order_by="InvitationPermission.permission"
    )


class InvitationPermission(Base):
    __tablename__ = "exhibitor_invitation_permissions"

    invitation_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_invitations.id"), primary_key=True
    )
    permission: Mapped[str] = mapped_column(String(40), primary_key=True)


class AuthAttempt(Base):
    """Tentativa recente de login, recuperação, reenvio ou cadastro de
    usuários externos (ver `app/account_throttle.py`). Separada de
    `login_attempts`, que é só do painel."""

    __tablename__ = "account_auth_attempts"

    id: Mapped[int] = mapped_column(primary_key=True)
    #: Tipo (ex.: ``login_email``, ``login_ip``, ``reset_email``).
    kind: Mapped[str] = mapped_column(String(20), index=True)
    #: E-mail normalizado ou IP, conforme o tipo.
    key: Mapped[str] = mapped_column(String(254), index=True)
    attempted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), index=True
    )


# ========================================================= F6.2 / E1: histórico


class SpaceEventKind(enum.StrEnum):
    """Ações administrativas sobre um espaço de expositor."""

    CRIADO = "criado"
    ASSOCIADO = "associado"
    DESASSOCIADO = "desassociado"
    HABILITADO = "habilitado"
    SUSPENSO = "suspenso"
    REABILITADO = "reabilitado"
    CONVITE_EMITIDO = "convite_emitido"
    CONVITE_REEMITIDO = "convite_reemitido"
    CONVITE_REVOGADO = "convite_revogado"
    ACESSO_REVOGADO = "acesso_revogado"
    VALIDADE_DEFINIDA = "validade_definida"


class ExhibitorSpaceEvent(Base):
    """Histórico administrativo de um espaço: só acrescenta, sempre com o
    administrador que agiu, gravado na mesma transação da ação.

    Guarda o mínimo para auditoria: nunca tokens, senhas ou segredos. O
    cadastro do expositor é guardado por id **e** por nome e código (sem
    chave estrangeira), porque um cadastro desassociado pode ser removido
    depois, e o histórico precisa continuar legível.
    """

    __tablename__ = "exhibitor_space_events"

    id: Mapped[int] = mapped_column(primary_key=True)
    space_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_spaces.id"), index=True
    )
    kind: Mapped[SpaceEventKind] = mapped_column(_enum(SpaceEventKind))
    admin_id: Mapped[int] = mapped_column(ForeignKey("admin_users.id"))
    revision_id: Mapped[int | None] = mapped_column(
        ForeignKey("edition_revisions.id"), default=None
    )
    #: Cadastro associado/desassociado (sem chave estrangeira, ver acima).
    exhibitor_id: Mapped[int | None] = mapped_column(Integer, default=None)
    exhibitor_name: Mapped[str | None] = mapped_column(String(150), default=None)
    exhibitor_code: Mapped[str | None] = mapped_column(String(32), default=None)
    invitation_id: Mapped[int | None] = mapped_column(
        ForeignKey("exhibitor_invitations.id"), default=None
    )
    membership_id: Mapped[int | None] = mapped_column(
        ForeignKey("exhibitor_memberships.id"), default=None
    )
    #: E-mail do convite ou do acesso principal (visível ao administrador
    #: global, decisão D7 da F6.2).
    email: Mapped[str | None] = mapped_column(String(254), default=None)
    #: Validade definida (evento `validade_definida`): o novo instante de
    #: término, ou `None` quando a validade foi retirada.
    access_ends_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: Canal de entrega do convite (`manual` ou `email`), nos eventos de
    #: emissão (F6.2 / E2, decisão D-B).
    delivery: Mapped[str | None] = mapped_column(
        Enum("manual", "email", name="deliverychannel", native_enum=False,
             length=20),
        default=None,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )


# ============================================ Painel dos Expositores: conteúdo


class PublicationStatus(enum.StrEnum):
    RASCUNHO = "rascunho"
    PUBLICADA = "publicada"
    RETIRADA = "retirada"


class Publication(Base):
    """Publicação de um expositor para o feed do comprador.

    Pertence ao **espaço** (identidade estável do expositor na edição),
    nunca a `Exhibitor.id`, que muda a cada revisão. A edição é a do
    espaço, gravada também aqui para as consultas do feed. A exclusão é
    lógica (`deleted_at`): a publicação some de todas as listagens, as
    imagens são apagadas e o histórico continua legível.
    """

    __tablename__ = "publications"

    id: Mapped[int] = mapped_column(primary_key=True)
    #: Identificador público, aleatório (não enumerável), usado nas URLs.
    public_id: Mapped[str] = mapped_column(String(32), unique=True)
    space_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_spaces.id"), index=True
    )
    edition_id: Mapped[int] = mapped_column(ForeignKey("editions.id"), index=True)
    title: Mapped[str] = mapped_column(String(120))
    body: Mapped[str] = mapped_column(Text, default="")
    status: Mapped[PublicationStatus] = mapped_column(
        _enum(PublicationStatus), default=PublicationStatus.RASCUNHO
    )
    #: Vínculo de quem criou (para a permissão de editar só as próprias).
    author_membership_id: Mapped[int] = mapped_column(
        ForeignKey("exhibitor_memberships.id")
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )
    published_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None, index=True
    )
    withdrawn_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    deleted_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    #: Moderação administrativa: retirada pelo administrador. Enquanto
    #: preenchido, o expositor não consegue publicá-la de novo; só o
    #: administrador libera (`app/moderation.py`).
    moderated_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )
    moderation_reason: Mapped[str | None] = mapped_column(Text, default=None)

    space: Mapped[ExhibitorSpace] = relationship()
    author: Mapped[ExhibitorMembership] = relationship()
    images: Mapped[list[PublicationImage]] = relationship(
        back_populates="publication", order_by="PublicationImage.position",
        cascade="all, delete-orphan",
    )


class PublicationImage(Base):
    """Imagem de uma publicação. O arquivo fica fora do banco, endereçado
    pelo SHA-256 do conteúdo; aqui só os metadados conferidos no envio."""

    __tablename__ = "publication_images"

    id: Mapped[int] = mapped_column(primary_key=True)
    publication_id: Mapped[int] = mapped_column(
        ForeignKey("publications.id"), index=True
    )
    position: Mapped[int] = mapped_column(Integer, default=0)
    sha256: Mapped[str] = mapped_column(String(64))
    content_type: Mapped[str] = mapped_column(String(20))
    byte_size: Mapped[int] = mapped_column(Integer)
    width: Mapped[int] = mapped_column(Integer)
    height: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )

    publication: Mapped[Publication] = relationship(back_populates="images")


class PublicationEventKind(enum.StrEnum):
    CRIADA = "criada"
    EDITADA = "editada"
    PUBLICADA = "publicada"
    RETIRADA = "retirada"
    EXCLUIDA = "excluida"


class PublicationEvent(Base):
    """Histórico de uma publicação: só acrescenta."""

    __tablename__ = "publication_events"

    id: Mapped[int] = mapped_column(primary_key=True)
    publication_id: Mapped[int] = mapped_column(
        ForeignKey("publications.id"), index=True
    )
    kind: Mapped[PublicationEventKind] = mapped_column(_enum(PublicationEventKind))
    actor_user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )

    actor: Mapped[AppUser] = relationship()


class PublicationLike(Base):
    """Curtida de um comprador autenticado (sessão do app). Uma por conta e
    publicação: a chave primária impede a duplicidade."""

    __tablename__ = "publication_likes"

    publication_id: Mapped[int] = mapped_column(
        ForeignKey("publications.id"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"), primary_key=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, index=True
    )
    #: Tipo da reação (`curtir`, `amei`, `quero_ver`, `parabens`, `uau`):
    #: uma por conta e publicação, trocável. As curtidas antigas são
    #: `curtir`. Todas contam como curtida nos indicadores.
    kind: Mapped[str] = mapped_column(String(20), default="curtir",
                                      server_default="curtir")


class PublicationSave(Base):
    """Publicação salva por uma conta do app ("Salvos", como nas redes).
    Só a própria conta vê; não entra em nenhum indicador."""

    __tablename__ = "publication_saves"

    publication_id: Mapped[int] = mapped_column(
        ForeignKey("publications.id"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"), primary_key=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, index=True
    )


class PublicationComment(Base):
    """Comentário de um comprador autenticado. A exclusão é lógica."""

    __tablename__ = "publication_comments"

    id: Mapped[int] = mapped_column(primary_key=True)
    publication_id: Mapped[int] = mapped_column(
        ForeignKey("publications.id"), index=True
    )
    user_id: Mapped[int] = mapped_column(ForeignKey("app_users.id"))
    body: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, index=True
    )
    deleted_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None
    )

    user: Mapped[AppUser] = relationship()


# ============================================ Painel dos Expositores: métricas


class MetricKind(enum.StrEnum):
    """Eventos de interesse registrados pelo app, por expositor.

    `chegada_confirmada` é o toque em "Cheguei aqui" no checkpoint final:
    uma confirmação do visitante, **não** prova de presença física.
    `visita_marcada` é a marcação manual na lista de visitas, sem relação
    com a navegação.
    """

    ROTA_SOLICITADA = "rota_solicitada"
    NAVEGACAO_INICIADA = "navegacao_iniciada"
    CHEGADA_CONFIRMADA = "chegada_confirmada"
    VISITA_MARCADA = "visita_marcada"
    VISITA_DESMARCADA = "visita_desmarcada"
    FAVORITO_ADICIONADO = "favorito_adicionado"
    FAVORITO_REMOVIDO = "favorito_removido"


class MetricEvent(Base):
    """Evento recebido do app. `event_id` é gerado no aparelho e único:
    reenviar o mesmo lote (offline, nova tentativa) não duplica nada."""

    __tablename__ = "metric_events"
    __table_args__ = (
        Index("ix_metric_events_space_kind_time", "space_id", "kind", "occurred_at"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    event_id: Mapped[str] = mapped_column(String(36), unique=True)
    kind: Mapped[MetricKind] = mapped_column(_enum(MetricKind))
    edition_id: Mapped[int] = mapped_column(ForeignKey("editions.id"))
    space_id: Mapped[int] = mapped_column(ForeignKey("exhibitor_spaces.id"))
    #: Código do expositor no pacote (ex.: EXP201), como o app o conhece.
    exhibitor_code: Mapped[str] = mapped_column(String(32))
    #: Publicação de origem (ex.: "Como chegar" a partir do feed), se houver.
    publication_id: Mapped[int | None] = mapped_column(
        ForeignKey("publications.id"), default=None, index=True
    )
    #: Jornada de navegação (UUID gerado no aparelho ao iniciar a rota):
    #: liga `navegacao_iniciada` e `chegada_confirmada` da mesma rota, para
    #: a taxa de conclusão (auditoria do painel, P2). Opcional.
    journey_id: Mapped[str | None] = mapped_column(String(36), default=None, index=True)
    #: Momento original no aparelho (UTC) e momento de recebimento.
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    received_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )


# ============================================ Painel Administrativo


class PublicationModeration(Base):
    """Histórico de moderação de uma publicação: só acrescenta."""

    __tablename__ = "publication_moderations"

    id: Mapped[int] = mapped_column(primary_key=True)
    publication_id: Mapped[int] = mapped_column(
        ForeignKey("publications.id"), index=True
    )
    #: ``retirada`` (tirada do feed) ou ``liberada`` (pode voltar ao feed).
    action: Mapped[str] = mapped_column(String(20))
    reason: Mapped[str] = mapped_column(Text)
    admin_id: Mapped[int] = mapped_column(ForeignKey("admin_users.id"))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow
    )

    admin: Mapped[AdminUser] = relationship()


class AdminAuditEvent(Base):
    """Trilha das operações administrativas relevantes (quem, quando, o
    quê): revisões, publicação, restauração, edição padrão, duplicação e
    moderação. Só acrescenta; nunca guarda segredos."""

    __tablename__ = "admin_audit_events"

    id: Mapped[int] = mapped_column(primary_key=True)
    admin_id: Mapped[int | None] = mapped_column(ForeignKey("admin_users.id"), default=None)
    edition_id: Mapped[int | None] = mapped_column(
        ForeignKey("editions.id"), default=None, index=True
    )
    revision_id: Mapped[int | None] = mapped_column(
        ForeignKey("edition_revisions.id"), default=None
    )
    action: Mapped[str] = mapped_column(String(40))
    summary: Mapped[str] = mapped_column(Text)
    details: Mapped[dict | None] = mapped_column(JSON, default=None)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, index=True
    )

    admin: Mapped[AdminUser | None] = relationship()
