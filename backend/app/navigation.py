"""Menu do painel: grupos fixos, iguais em todas as páginas, e a edição em
trabalho para o seletor do alto do menu.

- **Visão geral:** Dashboard da feira em trabalho.
- **Feira:** Edições (escolher ou criar a feira), Dados da feira, Atualizar
  dados (planta, grafo, alinhamento, rotas), Publicar no app (pacote,
  certificação, publicação) e Histórico.
- **Expositores:** Cadastro (lista, manual e planilha), Convites e acessos
  e Estandes (estandes, posições, chegadas, sugestões).
- **Conteúdo:** Publicações (moderação do feed).

O item ativo vem só do endereço da página: desenhar o menu não consulta
grafo, rotas nem alinhamento. A edição em trabalho é **só contexto de
navegação**: cada rota continua recebendo e conferindo o `edition_id` da
URL, e nada aqui autoriza ou isola dados.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import Edition, EditionRevision, EditionStatus, RevisionStatus

#: Itens do menu (também as "seções" do seletor de edição).
(DASHBOARD, EDICOES, DADOS, ATUALIZAR, PUBLICAR, HISTORICO,
 CADASTRO, CONVITES, ESTANDES, PUBLICACOES) = (
    "dashboard", "edicoes", "dados", "atualizar", "publicar", "historico",
    "cadastro", "convites", "estandes", "publicacoes")

#: Nomes antigos de seção, ainda aceitos pelo seletor (`?secao=`).
_ALIASES = {
    "indicadores": DASHBOARD,
    "configurar": DADOS,
    "expositores": CADASTRO,
    "moderacao": PUBLICACOES,
}

_E = r"^/admin/edicoes/\d+"
_R = _E + r"/revisoes/\d+"
#: Ordem importa: o primeiro padrão que casar define o item ativo.
_RULES: list[tuple[str, re.Pattern[str]]] = [
    (PUBLICACOES, re.compile(r"^/admin/moderacao")),
    (DASHBOARD, re.compile(r"^/admin/(dashboard|indicadores)|" + _E + r"/painel(/|$)")),
    (CONVITES, re.compile(r"^/admin/convites|" + _E + r"/acessos(/|$)")),
    (ESTANDES, re.compile(
        r"^/admin/estandes|" + _E + r"/expositores/gerenciar|"
        + _R + r"/(estandes|sugestoes-posicoes)(/|$)|"
        + _R + r"/plantas/\d+/(posicionar|posicoes|chegada)(/|$)")),
    (CADASTRO, re.compile(r"^/admin/expositores|" + _E + r"/cadastros(/|$)|"
                          + _R + r"/expositores(/|$)")),
    (PUBLICAR, re.compile(r"^/admin/publicar|" + _R + r"/pacote(/|$)")),
    (HISTORICO, re.compile(
        r"^/admin/historico|" + _E + r"/(historico|duplicar)(/|$)|"
        + _R + r"/diferencas(/|$)")),
    (ATUALIZAR, re.compile(
        r"^/admin/atualizar|" + _E + r"/preparar(/|$)|"
        + _R + r"/(plantas|grafo|alinhamento|rotas|importar)")),
    (EDICOES, re.compile(r"^/admin/edicoes/?$|^/admin/edicoes/nova$")),
    (DADOS, re.compile(r"^/admin/configurar|" + _E + r"(/|$)")),
]


@dataclass
class NavItem:
    key: str
    label: str
    icon: str
    url: str
    active: bool = False


@dataclass
class NavGroup:
    title: str
    items: list[NavItem]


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
    groups: list[NavGroup]
    edition: EditionSummary | None = None
    choices: list[EditionChoice] = field(default_factory=list)

    @property
    def items(self) -> list[NavItem]:
        """Todos os itens, na ordem do menu."""
        return [item for group in self.groups for item in group.items]


def section_of(path: str) -> str:
    """O item do menu de uma página, pelo endereço."""
    for key, rule in _RULES:
        if rule.search(path):
            return key
    return DASHBOARD if path.startswith("/admin") else EDICOES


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
    groups = [
        NavGroup("Visão geral", [
            NavItem(DASHBOARD, "Dashboard", "target", "/admin/dashboard"),
        ]),
        NavGroup("Feira", [
            NavItem(EDICOES, "Edições", "list", "/admin/edicoes"),
            NavItem(DADOS, "Dados da feira", "settings", "/admin/configurar"),
            NavItem(ATUALIZAR, "Atualizar dados", "map", "/admin/atualizar"),
            NavItem(PUBLICAR, "Publicar no app", "upload", "/admin/publicar"),
            NavItem(HISTORICO, "Histórico", "history", "/admin/historico"),
        ]),
        NavGroup("Expositores", [
            NavItem(CADASTRO, "Cadastros", "store", "/admin/expositores"),
            NavItem(CONVITES, "Convites e acessos", "mail", "/admin/convites"),
            NavItem(ESTANDES, "Estandes", "grid", "/admin/estandes"),
        ]),
        NavGroup("Conteúdo", [
            NavItem(PUBLICACOES, "Publicações", "flag", "/admin/moderacao"),
        ]),
    ]
    for group in groups:
        for item in group.items:
            item.active = item.key == section
    return Sidebar(section, groups, summarize(edition) if edition else None, options)


def section_url(section: str, edition_id: int) -> str:
    """Para onde o seletor leva ao trocar de edição, no mesmo item."""
    section = _ALIASES.get(section, section)
    return {
        DASHBOARD: "/admin/dashboard",
        EDICOES: "/admin/dashboard",
        DADOS: f"/admin/edicoes/{edition_id}",
        ATUALIZAR: "/admin/atualizar",
        PUBLICAR: "/admin/publicar",
        HISTORICO: "/admin/historico",
        CADASTRO: "/admin/expositores",
        CONVITES: "/admin/convites",
        ESTANDES: "/admin/estandes",
        PUBLICACOES: f"/admin/moderacao?edicao={edition_id}",
    }.get(section, "/admin/dashboard")
