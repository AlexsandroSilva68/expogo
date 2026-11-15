"""Menu do painel: cinco áreas fixas, iguais em todas as páginas, e a
edição em trabalho para o seletor do topo.

- **Edições:** só escolher (ou criar) a feira em trabalho.
- **Dashboard:** métricas e gráficos da feira em trabalho.
- **Configurar feira:** visão geral, preparação (planta, grafo,
  alinhamento, rotas), publicação (pacote, certificação, publicar) e
  histórico da feira em trabalho.
- **Expositores:** cadastros, gestão (estandes, posições e chegadas) e
  convites/acessos das empresas, na feira em trabalho.
- **Moderação do feed:** global, com filtro por edição.

A área ativa vem só do endereço da página. Desenhar o menu não consulta
grafo, rotas nem alinhamento (antes, cada página recalculava tudo isso só
para as contagens do menu). A edição em trabalho é **só contexto de
navegação**: cada rota continua recebendo e conferindo o `edition_id` da
URL, e nada aqui autoriza ou isola dados.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import Edition, EditionRevision, EditionStatus, RevisionStatus

#: Áreas do menu, na ordem.
EDICOES, DASHBOARD, CONFIGURAR, EXPOSITORES, MODERACAO = (
    "edicoes", "dashboard", "configurar", "expositores", "moderacao")
#: Nome antigo de Dashboard (o endereço `/admin/indicadores` continua valendo).
INDICADORES = DASHBOARD

_EXPOSITORES = re.compile(
    r"^/admin/expositores"
    r"|^/admin/edicoes/\d+/(acessos|expositores)(/|$)"
    r"|^/admin/edicoes/\d+/revisoes/\d+/(expositores|estandes|sugestoes-posicoes)(/|$)"
    r"|^/admin/edicoes/\d+/revisoes/\d+/plantas/\d+/(posicionar|posicoes|chegada)(/|$)"
)
_DASHBOARD = re.compile(
    r"^/admin/(dashboard|indicadores)|^/admin/edicoes/\d+/painel(/|$)")
#: A lista de edições e a criação de uma edição nova; o resto de
#: `/admin/edicoes/...` é configuração da feira (ou expositores).
_EDICOES = re.compile(r"^/admin/edicoes/?$|^/admin/edicoes/nova$")


@dataclass
class NavItem:
    key: str
    label: str
    icon: str
    url: str
    active: bool = False


@dataclass
class EditionSummary:
    """A edição em trabalho, já resolvida (sem consultas no template)."""

    id: int
    name: str
    status: EditionStatus
    is_default: bool
    #: Número da revisão publicada (a do aplicativo) e da em preparação.
    published: int | None
    draft: int | None


@dataclass
class EditionChoice:
    id: int
    name: str
    status: EditionStatus


@dataclass
class Sidebar:
    section: str
    items: list[NavItem]
    edition: EditionSummary | None = None
    choices: list[EditionChoice] = field(default_factory=list)


def section_of(path: str) -> str:
    """A área do menu de uma página, pelo endereço."""
    if path.startswith("/admin/moderacao"):
        return MODERACAO
    if _DASHBOARD.search(path):
        return DASHBOARD
    if _EXPOSITORES.search(path):
        return EXPOSITORES
    if _EDICOES.search(path) or not path.startswith("/admin/"):
        return EDICOES
    if path.startswith(("/admin/edicoes/", "/admin/configurar")):
        return CONFIGURAR
    return EDICOES


def summarize(edition: Edition) -> EditionSummary:
    published = next((r.package_version for r in edition.revisions
                      if r.status == RevisionStatus.PUBLICADA), None)
    draft = next((r.package_version for r in edition.revisions
                  if r.status == RevisionStatus.RASCUNHO), None)
    return EditionSummary(edition.id, edition.name, edition.status,
                          edition.is_default, published, draft)


def context_edition(context: dict) -> Edition | None:
    """A edição da página, se ela tiver uma (direto ou pela revisão)."""
    edition = context.get("edition")
    if isinstance(edition, Edition):
        return edition
    revision = context.get("revision")
    if isinstance(revision, EditionRevision):
        return revision.edition
    return None


def choices(session: Session) -> list[EditionChoice]:
    """As edições para o seletor (uma consulta leve, só colunas)."""
    rows = session.execute(
        select(Edition.id, Edition.name, Edition.status).order_by(Edition.id.desc())
    ).all()
    return [EditionChoice(*row) for row in rows]


def build_sidebar(path: str, edition: Edition | None,
                  options: list[EditionChoice]) -> Sidebar:
    section = section_of(path)
    items = [
        NavItem(EDICOES, "Edições", "list", "/admin/edicoes"),
        NavItem(DASHBOARD, "Dashboard", "target", "/admin/dashboard"),
        NavItem(CONFIGURAR, "Configurar feira", "settings", "/admin/configurar"),
        NavItem(EXPOSITORES, "Expositores", "store", "/admin/expositores"),
        NavItem(MODERACAO, "Moderação do feed", "flag", "/admin/moderacao"),
    ]
    for item in items:
        item.active = item.key == section
    return Sidebar(section, items, summarize(edition) if edition else None, options)


def section_url(section: str, edition_id: int) -> str:
    """Para onde o seletor leva ao trocar de edição, na mesma área."""
    return {
        EDICOES: "/admin/dashboard",
        DASHBOARD: "/admin/dashboard",
        "indicadores": "/admin/dashboard",
        EXPOSITORES: "/admin/expositores",
        MODERACAO: f"/admin/moderacao?edicao={edition_id}",
    }.get(section, f"/admin/edicoes/{edition_id}")
