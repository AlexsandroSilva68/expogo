"""F6.2 / E4.1 e E4.2: concorrência da criação de espaços (D4) e das
ações do painel.

Só no PostgreSQL descartável: o SQLite serializa as escritas e não
reproduz a disputa real. O que se confere é o **estado final**.

- **Criação × arquivamento, nas duas ordens**, de forma determinística:
  a primeira transação faz a sua parte e fica aberta; a segunda roda em
  outra thread, e o teste confirma (em `pg_locks`) que ela está esperando
  a trava antes de deixar a primeira confirmar.
- **Duas criações com o mesmo cadastro pelo painel**: um espaço só é
  criado; o outro pedido é desfeito por inteiro (sem espaço órfão).
"""

from __future__ import annotations

import threading
import time
from contextlib import ExitStack

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select, text

from app import editions
from app import exhibitor_access as access
from app.access_errors import AccessError
from app.models import (
    AdminUser,
    Edition,
    EditionStatus,
    Exhibitor,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    SpaceEventKind,
    SpaceStatus,
)

from .conftest import ADMIN_EMAIL, ADMIN_PASSWORD, TEST_DATABASE_URL, csrf_from, csrf_of
from .identity_support import world

pytestmark = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"),
    reason="concorrência real só no PostgreSQL descartável",
)


def _esperando_trava(app, prazo: float = 10.0) -> bool:
    """Se alguma transação está parada esperando uma trava."""
    fim = time.monotonic() + prazo
    while time.monotonic() < fim:
        with app.state.engine.connect() as conn:
            if conn.execute(text("SELECT count(*) FROM pg_locks WHERE NOT granted")).scalar():
                return True
        time.sleep(0.02)
    return False


def _em_ordem(app, primeiro, segundo) -> tuple[bool, dict]:
    """[primeiro] roda e segura a transação aberta; [segundo] roda em outra
    thread. Depois de ver [segundo] esperando a trava, [primeiro] confirma.
    Devolve se houve espera e o resultado de [segundo]."""
    resultado: dict = {}

    def rodar() -> None:
        s2 = app.state.session_factory()
        try:
            segundo(s2)
            s2.commit()
            resultado["ok"] = True
        except AccessError as e:
            s2.rollback()
            resultado["erro"] = e.code
        except Exception as e:  # noqa: BLE001 — registra qualquer outra falha
            s2.rollback()
            resultado["erro"] = type(e).__name__
        finally:
            s2.close()

    s1 = app.state.session_factory()
    try:
        primeiro(s1)
        t = threading.Thread(target=rodar)
        t.start()
        esperou = _esperando_trava(app)
        s1.commit()
    finally:
        s1.close()
    t.join(30)
    assert not t.is_alive(), "a segunda transação não terminou"
    return esperou, resultado


def _edicao(db, slug: str) -> tuple[int, int]:
    admin = db.scalar(select(AdminUser).where(AdminUser.email == "adm-d4@x.com"))
    if admin is None:
        from app.admins import create_admin

        admin = create_admin(db, "adm-d4@x.com", "senha-de-admin-forte")
    edicao = editions.create_edition(db, slug=slug, name="D4", created_by=admin)
    db.commit()
    return edicao.id, admin.id


def _criar(nome, eid, aid):
    def f(s):
        access.create_space(s, s.get(Edition, eid), nome, s.get(AdminUser, aid))
    return f


def _arquivar(eid):
    def f(s):
        editions.change_status(s, s.get(Edition, eid), EditionStatus.ARQUIVADA)
    return f


def _espacos(db, eid) -> list[str]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorSpace.display_name).where(
        ExhibitorSpace.edition_id == eid)))


def test_d4_criacao_antes_do_arquivamento(app, db):
    """A criação trava a edição primeiro: o arquivamento espera e acontece
    depois. O espaço existe, criado antes de a edição ficar arquivada."""
    eid, aid = _edicao(db, "d4-antes")
    esperou, resultado = _em_ordem(app, _criar("Antes", eid, aid), _arquivar(eid))
    assert esperou, "o arquivamento deveria esperar a criação"
    assert resultado == {"ok": True}
    assert _espacos(db, eid) == ["Antes"]
    assert db.get(Edition, eid).status == EditionStatus.ARQUIVADA


def test_d4_arquivamento_antes_da_criacao(app, db):
    """O arquivamento grava primeiro: a criação espera, relê a edição já
    arquivada e é recusada. Antes da D4, a chave estrangeira (`FOR KEY
    SHARE`) não esperava, e o espaço nascia na edição arquivada."""
    eid, aid = _edicao(db, "d4-depois")
    esperou, resultado = _em_ordem(app, _arquivar(eid), _criar("Depois", eid, aid))
    assert esperou, "a criação deveria esperar o arquivamento"
    assert resultado == {"erro": "edition_archived"}
    assert _espacos(db, eid) == []
    assert db.get(Edition, eid).status == EditionStatus.ARQUIVADA


def _logado(stack: ExitStack, app) -> TestClient:
    c = stack.enter_context(TestClient(app))
    page = c.get("/admin/login")
    r = c.post("/admin/login", data={"csrf": csrf_from(page.text), "email": ADMIN_EMAIL,
                                     "password": ADMIN_PASSWORD}, follow_redirects=False)
    assert r.status_code == 303
    return c


def test_duas_criacoes_com_o_mesmo_cadastro_pelo_painel(app, db, admin):
    """Dois administradores criam, ao mesmo tempo, um espaço associado ao
    mesmo cadastro: um vence; o outro pedido é desfeito por inteiro,
    inclusive a criação do espaço (nenhum espaço sem associação sobra)."""
    w = world(db)
    rev_id, eid = w.edition.revisions[0].id, w.edition.id
    lista = f"/admin/edicoes/{eid}/acessos"
    with ExitStack() as stack:
        clientes = [_logado(stack, app) for _ in range(2)]
        tokens = [csrf_of(c) for c in clientes]
        for rodada in range(5):
            cadastro = Exhibitor(revision_id=rev_id, name=f"DISPUTA {rodada}")
            db.add(cadastro)
            db.commit()
            barreira = threading.Barrier(2)
            respostas: list[str] = [""] * 2

            def criar(i, cid=cadastro.id, rodada=rodada):
                barreira.wait()
                try:
                    r = clientes[i].post(
                        lista,
                        data={"csrf": tokens[i], "display_name": f"R{rodada}-{i}",
                              "exhibitor_id": str(cid)},
                        follow_redirects=False,
                    )
                    respostas[i] = r.headers.get("location", str(r.status_code))
                except Exception as e:  # noqa: BLE001 — o erro aparece na asserção
                    respostas[i] = repr(e)

            threads = [threading.Thread(target=criar, args=(i,)) for i in range(2)]
            for t in threads:
                t.start()
            for t in threads:
                t.join(30)
            assert sorted(r == lista for r in respostas) == [False, True], respostas
            db.expire_all()
            criados = [n for n in _espacos(db, eid) if n.startswith(f"R{rodada}-")]
            assert len(criados) == 1, criados
            assert db.scalar(select(func.count(ExhibitorSpaceLink.id)).where(
                ExhibitorSpaceLink.exhibitor_id == cadastro.id)) == 1


# ================================================== E4.2: suspensão


def test_e42_suspensao_e_habilitacao_simultaneas(app, db, mailer):
    """Um administrador suspende e outro habilita ao mesmo tempo: as duas
    ações ficam em série (trava do espaço). O estado final é sempre o da
    última ação registrada no histórico, sem erro."""
    from .test_identity_concurrency import RODADAS, race

    w = world(db)
    aid = w.admin.id
    for rodada in range(RODADAS):
        espaco = access.create_space(db, w.edition, f"E42-{rodada}", w.admin)
        access.enable_space(db, espaco, w.admin)
        db.commit()
        sid = espaco.id

        def work(session, i, sid=sid):
            space = session.get(ExhibitorSpace, sid)
            admin_ = session.get(AdminUser, aid)
            if i == 0:
                access.suspend_space(session, space, admin_)
            else:
                access.enable_space(session, space, admin_)

        ok, errors = race(app, work, 2)
        assert (ok, errors) == (2, []), errors
        db.expire_all()
        status = db.get(ExhibitorSpace, sid).status
        ultimo = db.scalar(select(ExhibitorSpaceEvent.kind).where(
            ExhibitorSpaceEvent.space_id == sid).order_by(ExhibitorSpaceEvent.id.desc()).limit(1))
        # Habilitar antes: nada muda (já ativo) e a suspensão vale.
        # Suspender antes: a habilitação reabilita.
        assert (status, ultimo) in {
            (SpaceStatus.SUSPENSO, SpaceEventKind.SUSPENSO),
            (SpaceStatus.ATIVO, SpaceEventKind.REABILITADO),
        }, (status, ultimo)


def test_e42_suspensao_e_convite_simultaneos(app, db, mailer):
    """Suspender × emitir o convite de acesso principal: ou o convite sai
    antes (e o espaço é suspenso depois, com o convite pendente, que só
    volta a valer se o espaço for reabilitado), ou a emissão encontra o
    espaço suspenso e é recusada. Nunca um convite emitido depois da
    suspensão."""
    from .test_identity_concurrency import RODADAS, race

    w = world(db)
    aid = w.admin.id
    for rodada in range(RODADAS):
        espaco = access.create_space(db, w.edition, f"C42-{rodada}", w.admin)
        access.enable_space(db, espaco, w.admin)
        db.commit()
        sid = espaco.id

        def work(session, i, sid=sid, rodada=rodada):
            space = session.get(ExhibitorSpace, sid)
            admin_ = session.get(AdminUser, aid)
            if i == 0:
                access.suspend_space(session, space, admin_)
            else:
                access.invite_owner(session, mailer, space, f"c{rodada}@x.com", admin_)

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"space_suspended"}, errors
        db.expire_all()
        kinds = list(db.scalars(select(ExhibitorSpaceEvent.kind).where(
            ExhibitorSpaceEvent.space_id == sid).order_by(ExhibitorSpaceEvent.id)))
        assert db.get(ExhibitorSpace, sid).status == SpaceStatus.SUSPENSO
        if errors:
            assert SpaceEventKind.CONVITE_EMITIDO not in kinds
        else:
            assert kinds.index(SpaceEventKind.CONVITE_EMITIDO) < kinds.index(SpaceEventKind.SUSPENSO)
