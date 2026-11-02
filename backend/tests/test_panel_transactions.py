"""Painel administrativo (F5.4): a transação é confirmada **antes** da
resposta. Um `commit` que falha desfaz tudo e vira a própria resposta, em
vez de um redirecionamento de sucesso (303) de uma operação desfeita.

Os testes passam pelo ciclo HTTP real do painel (login, CSRF, formulários,
redirecionamentos) e conferem a resposta e o estado gravado.
"""

from __future__ import annotations

from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.exc import OperationalError
from sqlalchemy.orm import Session as OrmSession
from sqlalchemy.orm import sessionmaker

from app.models import AdminUser, Edition

from .conftest import ADMIN_EMAIL, ADMIN_PASSWORD, csrf_from, csrf_of


class _Orig(Exception):
    def __init__(self, sqlstate: str) -> None:
        super().__init__(sqlstate)
        self.sqlstate = sqlstate


@pytest.fixture
def armed(app, monkeypatch) -> list[str]:
    """Fábrica de sessões cuja próxima confirmação falha enquanto houver um
    código na lista devolvida."""
    pending: list[str] = []

    class FailingSession(OrmSession):
        def commit(self) -> None:
            if pending:
                raise OperationalError("COMMIT", {}, _Orig(pending.pop()))
            super().commit()

    monkeypatch.setattr(
        app.state, "session_factory",
        sessionmaker(bind=app.state.engine, class_=FailingSession,
                     expire_on_commit=False),
    )
    return pending


@pytest.fixture
def panel(app, admin, armed) -> Iterator[TestClient]:
    """Cliente logado que devolve as respostas de erro (500) em vez de
    levantar a exceção, como um navegador veria."""
    with TestClient(app, raise_server_exceptions=False) as c:
        page = c.get("/admin/login")
        r = c.post("/admin/login", data={
            "csrf": csrf_from(page.text), "email": ADMIN_EMAIL,
            "password": ADMIN_PASSWORD,
        }, follow_redirects=False)
        assert r.status_code == 303
        yield c


def editions(app) -> list[tuple[str, str]]:
    with app.state.session_factory() as s:
        return [(e.slug, e.name) for e in s.scalars(select(Edition).order_by(Edition.id))]


def create(c: TestClient, slug: str, name: str):
    return c.post("/admin/edicoes", data={
        "csrf": csrf_of(c), "slug": slug, "name": name,
    }, follow_redirects=False)


def test_criacao_com_commit_bem_sucedido(app, panel):
    r = create(panel, "abcasa-2026", "ABCasa 2026")
    assert r.status_code == 303
    assert editions(app) == [("abcasa-2026", "ABCasa 2026")]
    destino = panel.get(r.headers["location"])
    assert destino.status_code == 200 and "ABCasa 2026" in destino.text


def test_criacao_com_commit_falho_nao_redireciona(app, panel, armed):
    """O cenário da auditoria: antes, 303 de sucesso e nada gravado."""
    csrf = csrf_of(panel)
    armed.append("XX000")
    r = panel.post("/admin/edicoes", data={
        "csrf": csrf, "slug": "abcasa-2026", "name": "ABCasa 2026",
    }, follow_redirects=False)
    assert r.status_code == 500
    assert "location" not in r.headers
    assert editions(app) == []
    # A lista não mostra a edição, nem uma mensagem de sucesso.
    lista = panel.get("/admin/edicoes")
    assert lista.status_code == 200 and "abcasa-2026" not in lista.text
    assert "Edição criada" not in lista.text


def test_alteracao_com_commit_falho_preserva_o_nome(app, panel, armed):
    create(panel, "abcasa-2026", "ABCasa 2026")
    edition_id = _id(app, "abcasa-2026")
    csrf = csrf_of(panel, f"/admin/edicoes/{edition_id}")
    armed.append("40P01")
    r = panel.post(f"/admin/edicoes/{edition_id}/nome", data={
        "csrf": csrf, "name": "Nome que não pode ficar",
    }, follow_redirects=False)
    assert r.status_code == 500
    assert editions(app) == [("abcasa-2026", "ABCasa 2026")]
    # Sem falha, a mesma alteração grava e redireciona.
    r = panel.post(f"/admin/edicoes/{edition_id}/nome", data={
        "csrf": csrf_of(panel, f"/admin/edicoes/{edition_id}"), "name": "ABCasa Novo",
    }, follow_redirects=False)
    assert r.status_code == 303
    assert editions(app) == [("abcasa-2026", "ABCasa Novo")]


def test_duplicacao_com_commit_falho_nao_cria_nada(app, panel, armed):
    create(panel, "abcasa-2026", "ABCasa 2026")
    origem = _id(app, "abcasa-2026")
    csrf = csrf_of(panel, f"/admin/edicoes/{origem}/duplicar")
    armed.append("XX000")
    r = panel.post(f"/admin/edicoes/{origem}/duplicar", data={
        "csrf": csrf, "slug": "abcasa-2027", "name": "ABCasa 2027",
    }, follow_redirects=False)
    assert r.status_code == 500
    assert editions(app) == [("abcasa-2026", "ABCasa 2026")]
    with app.state.session_factory() as s:
        from app.models import EditionRevision

        assert s.scalar(select(func.count(EditionRevision.id))) == 1


def test_login_com_commit_falho_nao_entra(app, admin, armed):
    """O login grava a data do último acesso: se a confirmação falha, não há
    sessão de administrador (o cookie não é emitido)."""
    with TestClient(app, raise_server_exceptions=False) as c:
        page = c.get("/admin/login")
        armed.append("XX000")
        r = c.post("/admin/login", data={
            "csrf": csrf_from(page.text), "email": ADMIN_EMAIL,
            "password": ADMIN_PASSWORD,
        }, follow_redirects=False)
        assert r.status_code == 500
        assert c.get("/admin/edicoes", follow_redirects=False).status_code == 303
    with app.state.session_factory() as s:
        assert s.scalar(select(AdminUser.last_login_at)) is None


def test_autenticacao_e_csrf_continuam_valendo(app, admin, panel, armed):
    """Sem CSRF: 403. Sem login: volta ao login. Nos dois casos nada é
    confirmado (a falha armada nem chega a ser usada)."""
    armed.append("XX000")
    r = panel.post("/admin/edicoes", data={"slug": "x-1", "name": "X"},
                   follow_redirects=False)
    assert r.status_code in (403, 422)
    r = panel.post("/admin/edicoes", data={"csrf": "errado", "slug": "x-1", "name": "X"},
                   follow_redirects=False)
    assert r.status_code == 403
    with TestClient(app, raise_server_exceptions=False) as anon:
        r = anon.post("/admin/edicoes", data={"csrf": "x", "slug": "x-1", "name": "X"},
                      follow_redirects=False)
        assert r.status_code == 303 and r.headers["location"] == "/admin/login"
    assert armed == ["XX000"]  # nenhuma confirmação foi tentada
    armed.clear()
    assert editions(app) == []


def test_falha_de_login_continua_contando(app, admin):
    """O login errado responde com a página (sem exceção), e o registro da
    falha (limite de tentativas) continua sendo confirmado."""
    from app.models import LoginAttempt

    with TestClient(app) as c:
        page = c.get("/admin/login")
        r = c.post("/admin/login", data={
            "csrf": csrf_from(page.text), "email": ADMIN_EMAIL,
            "password": "senha-errada-qualquer",
        })
        assert r.status_code in (200, 401)
    with app.state.session_factory() as s:
        assert s.scalar(select(func.count(LoginAttempt.id))) == 1


def _id(app, slug: str) -> int:
    with app.state.session_factory() as s:
        return s.scalar(select(Edition.id).where(Edition.slug == slug))
