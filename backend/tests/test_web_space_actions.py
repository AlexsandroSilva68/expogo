"""F6.2 / E4.1: criação de espaços e associações pelo painel.

Pelo ciclo HTTP real do painel (login, CSRF, formulários, redirecionamento
com mensagem): autenticação, CSRF, isolamento entre edições, revisão
atual e editável (D7), confirmação no servidor (D6), criação e associação
na mesma transação (D5) e o tratamento comum de erros (`_attempt`): nada
feito pela metade é confirmado, a transação é confirmada antes da resposta
e conflitos de concorrência viram mensagem, sem esconder erros de
programação.
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, OperationalError

from app import editions
from app import exhibitor_access as access
from app.models import (
    EditionRevision,
    EditionStatus,
    Exhibitor,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    RevisionStatus,
    SpaceEventKind,
    SpaceStatus,
)

from .conftest import csrf_of
from .identity_support import world
from .test_panel_transactions import _Orig, armed, panel  # noqa: F401 (fixtures)
from .test_web_spaces import url


def post(c, path, **data):
    if "csrf" not in data:
        data["csrf"] = csrf_of(c)
    return c.post(path, data=data, follow_redirects=False)


def mensagem(c, r) -> str:
    """O texto da página para onde a ação redirecionou (com a mensagem)."""
    assert r.status_code == 303, r.status_code
    return c.get(r.headers["location"]).text


def espacos(db) -> list[str]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpace.display_name).order_by(ExhibitorSpace.id)))


def eventos(db, space_id) -> list[SpaceEventKind]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpaceEvent.kind).where(
        ExhibitorSpaceEvent.space_id == space_id).order_by(ExhibitorSpaceEvent.id)))


def livre(db, w, name="LIVRE", revision=None) -> Exhibitor:
    cadastro = Exhibitor(revision_id=(revision or w.edition.revisions[0]).id,
                         name=name, external_code=name[:8])
    db.add(cadastro)
    db.commit()
    return cadastro


def links(db, space_id) -> list[int]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpaceLink.exhibitor_id).where(
        ExhibitorSpaceLink.space_id == space_id)))


# ================================================== autenticação e CSRF


def rotas(w, cadastro_id: int = 0):
    detalhe = url(w.edition, w.space_a.public_id)
    return [
        (url(w.edition), {"display_name": "Nova"}),
        (f"{detalhe}/associar", {"exhibitor_id": str(cadastro_id)}),
        (f"{detalhe}/desassociar", {"revision_id": str(w.edition.revisions[0].id),
                                    "confirmar": "sim"}),
    ]


def test_exige_administrador_logado(client, db):
    w = world(db)
    for path, data in rotas(w):
        r = client.post(path, data={"csrf": "x", **data}, follow_redirects=False)
        assert (r.status_code, r.headers["location"]) == (303, "/admin/login"), path
    assert espacos(db) == ["Empresa A", "Empresa B"]
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


def test_csrf_ausente_ou_invalido_nao_grava(logged, db):
    w = world(db)
    cadastro = livre(db, w)
    for path, data in rotas(w, cadastro.id):
        assert logged.post(path, data=data).status_code == 422, path  # ausente
        r = logged.post(path, data={"csrf": "invalido", **data})
        assert r.status_code == 403, path
    assert espacos(db) == ["Empresa A", "Empresa B"]
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


# ============================================================ criação


def test_cria_espaco_pendente_sem_associacao(logged, db):
    w = world(db)
    r = post(logged, url(w.edition), display_name="  Nova   Empresa ")
    pagina = mensagem(logged, r)
    assert "Espaço criado (pendente): Nova Empresa." in pagina
    novo = db.scalar(select(ExhibitorSpace).where(ExhibitorSpace.display_name == "Nova Empresa"))
    assert r.headers["location"] == url(w.edition, novo.public_id)
    assert novo.status == SpaceStatus.PENDENTE and novo.edition_id == w.edition.id
    assert eventos(db, novo.id) == [SpaceEventKind.CRIADO]
    assert links(db, novo.id) == []


def test_nome_obrigatorio_e_limite(logged, db):
    w = world(db)
    for nome in ("", "   ", "x" * 151):
        r = post(logged, url(w.edition), display_name=nome)
        assert r.headers["location"] == url(w.edition)
        assert "Informe o nome do expositor." in mensagem(logged, r)
    assert espacos(db) == ["Empresa A", "Empresa B"]
    post(logged, url(w.edition), display_name="x" * 150)
    assert espacos(db)[-1] == "x" * 150


def test_cria_e_associa_na_mesma_transacao(logged, db):
    w = world(db)
    cadastro = livre(db, w)
    r = post(logged, url(w.edition), display_name="Livre", exhibitor_id=str(cadastro.id))
    assert "Espaço criado (pendente) e associado ao cadastro LIVRE." in mensagem(logged, r)
    novo = db.scalar(select(ExhibitorSpace).where(ExhibitorSpace.display_name == "Livre"))
    assert links(db, novo.id) == [cadastro.id]
    assert eventos(db, novo.id) == [SpaceEventKind.CRIADO, SpaceEventKind.ASSOCIADO]


@pytest.mark.parametrize("caso", ["ja_associado", "outra_edicao", "invalido", "inexistente"])
def test_falha_na_associacao_desfaz_a_criacao(logged, db, caso):
    w = world(db)
    if caso == "ja_associado":
        escolha, texto = str(w.exhibitor_a.id), "Este cadastro já está associado a um espaço."
    elif caso == "outra_edicao":
        outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
        db.commit()
        escolha = str(livre(db, w, "DE OUTRA", outra.revisions[0]).id)
        texto = "O cadastro escolhido não é da revisão atual desta edição."
    elif caso == "invalido":
        escolha, texto = "abc", "Escolha um cadastro."
    else:
        escolha, texto = "999999", "O cadastro escolhido não é da revisão atual desta edição."
    eventos_antes = db.scalar(select(func.count(ExhibitorSpaceEvent.id)))
    r = post(logged, url(w.edition), display_name="Nova", exhibitor_id=escolha)
    assert r.headers["location"] == url(w.edition)
    assert texto in mensagem(logged, r)
    # A criação, feita antes da associação, também foi desfeita.
    assert espacos(db) == ["Empresa A", "Empresa B"]
    assert db.scalar(select(func.count(ExhibitorSpaceEvent.id))) == eventos_antes


# ============================================================ associação


def test_associa_cadastro_da_revisao_atual(logged, db):
    w = world(db)
    novo = access.create_space(db, w.edition, "Nova", w.admin)
    cadastro = livre(db, w)
    detalhe = url(w.edition, novo.public_id)
    pagina = logged.get(detalhe).text
    assert f"{detalhe}/associar" in pagina and "LIVRE" in pagina
    r = post(logged, f"{detalhe}/associar", exhibitor_id=str(cadastro.id))
    assert "Cadastro associado: LIVRE." in mensagem(logged, r)
    assert links(db, novo.id) == [cadastro.id]


def test_associacao_duplicada(logged, db):
    w = world(db)
    cadastro = livre(db, w)
    detalhe = url(w.edition, w.space_a.public_id)
    r = post(logged, f"{detalhe}/associar", exhibitor_id=str(cadastro.id))
    assert "O espaço já tem um cadastro associado nesta revisão." in mensagem(logged, r)
    novo = access.create_space(db, w.edition, "Nova", w.admin)
    db.commit()
    r = post(logged, f"{url(w.edition, novo.public_id)}/associar",
             exhibitor_id=str(w.exhibitor_b.id))
    assert "Este cadastro já está associado a um espaço." in mensagem(logged, r)
    assert links(db, w.space_a.id) == [w.exhibitor_a.id] and links(db, novo.id) == []


def test_cadastro_de_revisao_anterior_ou_de_outra_edicao(logged, db):
    w = world(db)
    novo = access.create_space(db, w.edition, "Nova", w.admin)
    antigo = livre(db, w, "ANTIGO")
    # Fase 7: a revisão nova parte sempre da publicada.
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.flush()
    db.add(EditionRevision(edition_id=w.edition.id, package_version=2))
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    db.commit()
    de_outra = livre(db, w, "DE OUTRA", outra.revisions[0])
    for cadastro in (antigo, de_outra):
        r = post(logged, f"{url(w.edition, novo.public_id)}/associar",
                 exhibitor_id=str(cadastro.id))
        assert "O cadastro escolhido não é da revisão atual desta edição." in mensagem(logged, r)
    assert links(db, novo.id) == []


def test_revisao_nao_editavel(logged, db):
    w = world(db)
    cadastro = livre(db, w)
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.commit()
    lista = logged.get(url(w.edition)).text
    assert "A revisão atual não está em edição: o espaço é criado sem associação." in lista
    assert 'name="exhibitor_id"' not in lista
    # Escolha forjada: o serviço da E1 recusa, e a criação é desfeita.
    r = post(logged, url(w.edition), display_name="Nova", exhibitor_id=str(cadastro.id))
    assert "Esta revisão não pode ser alterada" in mensagem(logged, r)
    assert espacos(db) == ["Empresa A", "Empresa B"]
    # Sem associação, a criação continua possível.
    post(logged, url(w.edition), display_name="Nova")
    assert espacos(db)[-1] == "Nova"
    detalhe = url(w.edition, w.space_a.public_id)
    pagina = logged.get(detalhe).text
    assert "as associações não podem ser alteradas" in pagina
    assert f"{detalhe}/desassociar" not in pagina
    r = post(logged, f"{detalhe}/desassociar",
             revision_id=str(w.edition.revisions[0].id), confirmar="sim")
    assert "Esta revisão não pode ser alterada" in mensagem(logged, r)
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


# ============================================================ desassociação


def test_desassociar_exige_confirmacao(logged, db):
    w = world(db)
    detalhe = url(w.edition, w.space_a.public_id)
    rev = str(w.edition.revisions[0].id)
    assert f"{detalhe}/desassociar" in logged.get(detalhe).text
    for confirmar in ("", "nao"):
        r = post(logged, f"{detalhe}/desassociar", revision_id=rev, confirmar=confirmar)
        assert "Confirme a operação marcando a caixa de confirmação." in mensagem(logged, r)
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]
    r = post(logged, f"{detalhe}/desassociar", revision_id=rev, confirmar="sim")
    assert "Associação desfeita: EMPRESA A." in mensagem(logged, r)
    assert links(db, w.space_a.id) == []
    assert eventos(db, w.space_a.id)[-1] == SpaceEventKind.DESASSOCIADO


def test_desassociar_so_na_revisao_atual_e_associacao_copiada(logged, db):
    """A associação da revisão 1 foi copiada para a 2: a da revisão 1 não é
    desfeita (D7 e a regra `link_copied` da E1); a da revisão 2, sim."""
    w = world(db)
    rev1 = w.edition.revisions[0]
    # Fase 7: a revisão nova parte sempre da publicada.
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.flush()
    rev2 = EditionRevision(edition_id=w.edition.id, package_version=2)
    db.add(rev2)
    db.flush()
    copia = Exhibitor(revision_id=rev2.id, name="EMPRESA A", external_code="EXP001")
    db.add(copia)
    db.flush()
    original = db.scalar(select(ExhibitorSpaceLink).where(
        ExhibitorSpaceLink.space_id == w.space_a.id))
    db.add(ExhibitorSpaceLink(space_id=w.space_a.id, revision_id=rev2.id,
                              exhibitor_id=copia.id, copied_from_id=original.id))
    db.commit()
    detalhe = url(w.edition, w.space_a.public_id)
    for revisao in (str(rev1.id), "abc", "999999"):
        r = post(logged, f"{detalhe}/desassociar", revision_id=revisao, confirmar="sim")
        pagina = mensagem(logged, r)
        assert ("Só a associação da revisão atual pode ser desfeita no painel." in pagina
                or "Escolha a revisão." in pagina)
    assert sorted(links(db, w.space_a.id)) == sorted([w.exhibitor_a.id, copia.id])
    r = post(logged, f"{detalhe}/desassociar", revision_id=str(rev2.id), confirmar="sim")
    assert "Associação desfeita" in mensagem(logged, r)
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


def test_associacao_copiada_recusada_pelo_servico(logged, db, monkeypatch):
    """Se a associação atual já tiver cópia, o erro da E1 (`link_copied`)
    chega como mensagem e nada muda."""
    w = world(db)
    detalhe = url(w.edition, w.space_a.public_id)

    def copiada(*args, **kwargs):
        raise access.AccessError(409, "link_copied", "Esta associação já foi copiada.")

    monkeypatch.setattr(access, "unlink_exhibitor", copiada)
    r = post(logged, f"{detalhe}/desassociar",
             revision_id=str(w.edition.revisions[0].id), confirmar="sim")
    assert "Esta associação já foi copiada." in mensagem(logged, r)
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


# ================================================== isolamento e arquivamento


def test_isolamento_entre_edicoes(logged, db):
    w = world(db)
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    db.commit()
    alheio = f"{url(outra, w.space_a.public_id)}"
    assert post(logged, f"{alheio}/associar", exhibitor_id="1").status_code == 404
    assert post(logged, f"{alheio}/desassociar", revision_id="1",
                confirmar="sim").status_code == 404
    assert post(logged, "/admin/edicoes/999999/acessos", display_name="X").status_code == 404
    # Criar pela outra edição associando um cadastro desta: recusado.
    r = post(logged, url(outra), display_name="X", exhibitor_id=str(livre(db, w).id))
    assert "não é da revisão atual desta edição" in mensagem(logged, r)
    assert db.scalar(select(func.count(ExhibitorSpace.id)).where(
        ExhibitorSpace.edition_id == outra.id)) == 0
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


def test_edicao_arquivada_sem_formularios_e_recusada(logged, db):
    w = world(db)
    cadastro = livre(db, w)
    w.edition.status = EditionStatus.ARQUIVADA
    db.commit()
    detalhe = url(w.edition, w.space_a.public_id)
    for pagina in (logged.get(url(w.edition)).text, logged.get(detalhe).text):
        corpo = pagina.split("<h1>", 1)[1]
        assert "Somente leitura: esta edição está arquivada" in corpo
        assert 'method="post"' not in corpo
    arquivada = "A edição está arquivada: os expositores dela são só para consulta."
    for path, data in ((url(w.edition), {"display_name": "Nova"}),
                       (f"{detalhe}/associar", {"exhibitor_id": str(cadastro.id)}),
                       (f"{detalhe}/desassociar", {"revision_id": str(w.edition.revisions[0].id),
                                                   "confirmar": "sim"})):
        assert arquivada in mensagem(logged, post(logged, path, **data)), path
    assert espacos(db) == ["Empresa A", "Empresa B"]
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


# ============================================== commit, rollback e conflitos


def test_falha_de_commit_nao_confirma_nem_responde_sucesso(app, db, panel, armed):
    w = world(db)
    cadastro = livre(db, w)
    token = csrf_of(panel)  # antes de armar: o GET também confirma
    armed.append("XX000")  # erro inesperado do banco: continua sendo erro
    r = post(panel, url(w.edition), csrf=token, display_name="Nova",
             exhibitor_id=str(cadastro.id))
    assert r.status_code == 500
    assert espacos(db) == ["Empresa A", "Empresa B"]
    assert links(db, w.space_a.id) == [w.exhibitor_a.id]


@pytest.mark.parametrize("sqlstate", ["40P01", "40001", "55P03"])
def test_conflito_transacional_no_commit_vira_mensagem(app, db, panel, armed, sqlstate):
    w = world(db)
    cadastro = livre(db, w)
    token = csrf_of(panel)
    armed.append(sqlstate)
    r = post(panel, url(w.edition), csrf=token, display_name="Nova",
             exhibitor_id=str(cadastro.id))
    assert r.headers["location"] == url(w.edition)
    assert "Nada foi gravado; tente novamente." in mensagem(panel, r)
    assert espacos(db) == ["Empresa A", "Empresa B"]


@pytest.mark.parametrize("falha,esperado", [
    (OperationalError("SELECT", {}, _Orig("40P01")), 303),   # deadlock
    (OperationalError("SELECT", {}, _Orig("40001")), 303),   # serialização
    (IntegrityError("INSERT", {}, _Orig("23505")), 303),     # unicidade
    (IntegrityError("INSERT", {}, _Orig("23502")), 500),     # NOT NULL: programação
    (OperationalError("SELECT", {}, _Orig("XX000")), 500),   # inesperado
    (RuntimeError("erro de programação"), 500),
])
def test_erro_no_meio_da_operacao_desfaz_o_que_ja_foi_feito(
        app, db, panel, monkeypatch, falha, esperado):
    """O espaço é criado e a associação falha: a criação também é desfeita,
    e só conflitos reconhecidos viram mensagem."""
    w = world(db)
    cadastro = livre(db, w)

    def falhar(*args, **kwargs):
        raise falha

    monkeypatch.setattr(access, "link_exhibitor", falhar)
    eventos_antes = db.scalar(select(func.count(ExhibitorSpaceEvent.id)))
    r = post(panel, url(w.edition), display_name="Nova", exhibitor_id=str(cadastro.id))
    assert r.status_code == esperado
    if esperado == 303:
        assert "Nada foi gravado; tente novamente." in mensagem(panel, r)
    assert espacos(db) == ["Empresa A", "Empresa B"]
    assert db.scalar(select(func.count(ExhibitorSpaceEvent.id))) == eventos_antes
