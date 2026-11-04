"""Regressões das auditorias consolidadas (E5 e Fases 1–8).

- **E5-A:** convite empresarial de um emissor desativado não é aceito.
- **E5-B:** sessão revogada enquanto a operação esperava uma trava → 401,
  nada gravado (escrita da equipe e aceite).
- **E5-C:** convite que vence durante a espera pelas travas é recusado.
- **E5-D:** a guarda de ordem das contas esquece a trava solta por um
  `ROLLBACK TO SAVEPOINT` (e mantém a de um savepoint confirmado).
- **INT-B:** alteração de dados × publicação da mesma revisão, nas duas
  ordens.

As corridas só rodam no PostgreSQL descartável, com espera confirmada pelo
PID (`pg_blocking_pids`), como os demais testes de concorrência.
"""

from __future__ import annotations

import queue
import threading
import time
from datetime import timedelta

import pytest
from sqlalchemy import select, text, update
from sqlalchemy.exc import OperationalError

from app import exhibitor_access as access
from app import identity
from app import package_export as pkg
from app import publication as pub
from app.exhibitor_access import Permission
from app.exhibitors import ExhibitorInput, add_exhibitor, update_exhibitor
from app.editions import create_edition
from app.identity import secret_hash
from app.mailer import MailKind
from app.models import (
    AppUser,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipEvent,
    RevisionStatus,
    UserSession,
    utcnow,
)
from app.revision_data import RevisionDataError

from .identity_support import (
    API,
    accept,
    auth,
    login,
    owner_with_portal,
    verified_account,
    world,
)
from .pg_sync import PRAZO, em_ordem, esperando_por, pid_de, rodar_capturando
from .test_portal_login_race import so_postgres

PUBLICAR = Permission.PUBLICACOES_PUBLICAR.value
PLANTA = "assets/map/planta_abcasa_2026.png"
com_planta = pytest.mark.skipif(
    not (pkg.APP_ROOT / PLANTA).is_file(), reason="planta local ausente (fora do git)"
)


def _team(space: ExhibitorSpace) -> str:
    return f"{API}/portal/exhibitors/{space.public_id}"


def _convite(client, db, mailer, dono_token, space, email="novo@a.com"):
    """Convite de funcionário emitido pelo responsável; conta do convidado
    verificada. Devolve (token do convite, id do convite, id da conta)."""
    r = client.post(f"{_team(space)}/invitations",
                    json={"email": email, "permissions": [PUBLICAR]},
                    headers=auth(dono_token))
    assert r.status_code == 201, r.text
    raw = mailer.last(MailKind.INVITATION, email).token
    verified_account(client, mailer, email, "Novo")
    db.expire_all()
    inv = db.scalar(select(ExhibitorInvitation).where(ExhibitorInvitation.email == email)
                    .order_by(ExhibitorInvitation.id.desc()))
    uid = db.scalar(select(AppUser.id).where(AppUser.email == email))
    return raw, inv.id, uid


def _nada_consumido(db, inv_id: int, email: str, space_id: int) -> None:
    db.expire_all()
    inv = db.get(ExhibitorInvitation, inv_id)
    assert inv.accepted_at is None and inv.accepted_by_user_id is None
    membro = db.scalar(select(ExhibitorMembership).join(AppUser, AppUser.id == ExhibitorMembership.user_id).where(
        AppUser.email == email, ExhibitorMembership.space_id == space_id))
    assert membro is None
    assert db.scalar(select(MembershipEvent).where(MembershipEvent.invitation_id == inv_id)) is None


def _desativar(email: str):
    def f(s):
        identity.deactivate_user(s, s.scalar(select(AppUser).where(AppUser.email == email)))
    return f


def _aceitar(uid: int, raw: str):
    def f(s):
        access.accept_invitation(s, s.get(AppUser, uid), raw)
    return f


# ================================================================= E5-A


def test_convite_de_emissor_desativado_nao_e_aceito(client, db, mailer):
    w = world(db)
    dono = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    raw, inv_id, _ = _convite(client, db, mailer, dono, w.space_a)
    # Emissor desativado e a desativação confirmada.
    _desativar("dono@a.com")(db)
    db.commit()
    r = accept(client, login(client, "novo@a.com"), raw)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    _nada_consumido(db, inv_id, "novo@a.com", w.space_a.id)


@so_postgres
def test_desativacao_do_emissor_durante_o_aceite(app, client, db, mailer):
    w = world(db)
    dono = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    raw, inv_id, uid = _convite(client, db, mailer, dono, w.space_a)
    esperou, r = em_ordem(app, _desativar("dono@a.com"), _aceitar(uid, raw))
    assert esperou and r == {"erro": "invalid_invitation"}
    _nada_consumido(db, inv_id, "novo@a.com", w.space_a.id)


def test_convite_do_administrador_continua_aceito(client, db, mailer):
    """O convite do acesso principal (emitido pelo administrador global)
    segue a regra dele: sem emissor-conta a revalidar."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    db.expire_all()
    membro = db.scalar(select(ExhibitorMembership).join(AppUser, AppUser.id == ExhibitorMembership.user_id).where(AppUser.email == "dono@a.com"))
    assert membro is not None and membro.granted_by_admin_id == w.admin.id


# ================================================================= E5-B


def _bloqueados_por(app, pid: int) -> bool:
    with app.state.engine.connect() as conn:
        return bool(conn.execute(text(
            "SELECT count(*) FROM pg_stat_activity WHERE CAST(:p AS integer) = ANY(pg_blocking_pids(pid))"
        ), {"p": pid}).scalar())


def _requisicao_que_espera(app, client, space_id: int, revogar_token: str, chamada):
    """Segura a trava do espaço; a requisição [chamada] roda numa thread e
    espera por ela; com a espera confirmada, outra conexão revoga a sessão
    de [revogar_token] e confirma; só então o espaço é solto."""
    s1 = app.state.session_factory()
    resposta: dict = {}
    try:
        p1 = pid_de(s1)
        s1.execute(select(ExhibitorSpace.id).where(ExhibitorSpace.id == space_id)
                   .with_for_update(key_share=True))
        t = threading.Thread(target=lambda: resposta.setdefault("r", chamada()))
        t.start()
        fim = time.monotonic() + PRAZO
        while not _bloqueados_por(app, p1) and time.monotonic() < fim:
            time.sleep(0.02)
        assert _bloqueados_por(app, p1), "a requisição não esperou a trava do espaço"
        s2 = app.state.session_factory()
        try:
            record = s2.scalar(select(UserSession).where(
                UserSession.token_hash == secret_hash(revogar_token)))
            identity.revoke_session(s2, record, "teste_e5b")
            s2.commit()
        finally:
            s2.close()
        s1.commit()
    finally:
        s1.close()
    t.join(30)
    assert not t.is_alive()
    return resposta["r"]


@so_postgres
def test_sessao_revogada_durante_a_espera_recusa_a_escrita(app, client, db, mailer):
    w = world(db)
    dono = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    r = _requisicao_que_espera(
        app, client, w.space_a.id, dono,
        lambda: client.post(f"{_team(w.space_a)}/invitations",
                            json={"email": "x@a.com", "permissions": [PUBLICAR]},
                            headers=auth(dono)),
    )
    assert r.status_code == 401, r.text
    db.expire_all()
    assert db.scalar(select(ExhibitorInvitation).where(ExhibitorInvitation.email == "x@a.com")) is None


@so_postgres
def test_sessao_revogada_durante_a_espera_recusa_o_aceite(app, client, db, mailer):
    w = world(db)
    dono = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    raw, inv_id, _ = _convite(client, db, mailer, dono, w.space_a)
    token = login(client, "novo@a.com")
    r = _requisicao_que_espera(app, client, w.space_a.id, token,
                               lambda: accept(client, token, raw))
    assert r.status_code == 401, r.text
    _nada_consumido(db, inv_id, "novo@a.com", w.space_a.id)


def test_logout_e_renovacao_nao_sao_recusados_pela_propria_revogacao(client, db, mailer):
    verified_account(client, mailer, "c@a.com", "C")
    token = login(client, "c@a.com")
    r = client.post(f"{API}/auth/session/refresh", headers=auth(token))
    assert r.status_code == 200, r.text
    novo = r.json()["access_token"]
    assert client.post(f"{API}/auth/logout", headers=auth(novo)).status_code == 204


# ================================================================= E5-C


@so_postgres
def test_convite_que_vence_durante_a_espera_e_recusado(app, client, db, mailer):
    w = world(db)
    dono = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    raw, inv_id, uid = _convite(client, db, mailer, dono, w.space_a)
    vence = utcnow() + timedelta(seconds=1.5)
    db.execute(update(ExhibitorInvitation).where(ExhibitorInvitation.id == inv_id)
               .values(expires_at=vence))
    db.commit()
    s1 = app.state.session_factory()
    resultado: dict = {}
    pids: queue.Queue[int] = queue.Queue()
    try:
        p1 = pid_de(s1)
        s1.execute(select(ExhibitorSpace.id).where(ExhibitorSpace.id == w.space_a.id)
                   .with_for_update(key_share=True))
        t = threading.Thread(target=rodar_capturando,
                             args=(app, _aceitar(uid, raw), resultado, pids))
        t.start()
        assert esperando_por(app, pids.get(timeout=PRAZO), p1, viva=t.is_alive)
        # O convite vence enquanto o aceite espera.
        time.sleep(max(0.0, (vence - utcnow()).total_seconds()) + 0.3)
        s1.commit()
    finally:
        s1.close()
    t.join(30)
    assert resultado == {"erro": "invalid_invitation"}
    _nada_consumido(db, inv_id, "novo@a.com", w.space_a.id)


# ================================================================= E5-D


@so_postgres
def test_trava_solta_pelo_rollback_do_savepoint_e_esquecida(app, client, db, mailer):
    for email in ("menor@a.com", "maior@a.com"):
        verified_account(client, mailer, email, "X")
    menor, maior = sorted(db.scalars(select(AppUser.id).where(
        AppUser.email.in_(["menor@a.com", "maior@a.com"]))).all())

    def livre(user_id: int) -> bool:
        with app.state.engine.connect() as conn:
            try:
                conn.execute(text("SELECT id FROM app_users WHERE id = :i FOR NO KEY UPDATE NOWAIT"),
                             {"i": user_id})
                return True
            except OperationalError:
                return False
            finally:
                conn.rollback()

    s = app.state.session_factory()
    try:
        s.execute(text("SELECT 1"))
        with pytest.raises(RuntimeError):
            with s.begin_nested():
                identity.lock_account(s, maior)
                raise RuntimeError("desfaz o savepoint")
        assert livre(maior), "o PostgreSQL solta a trava no ROLLBACK TO SAVEPOINT"
        identity.lock_account(s, menor)  # antes: AccountLockOrderError
        # Savepoint confirmado: a trava continua, e a guarda também.
        with s.begin_nested():
            identity.lock_account(s, maior)
        assert not livre(maior)
        s.rollback()
        s.execute(text("SELECT 1"))
        with s.begin_nested():
            identity.lock_account(s, maior)
        with pytest.raises(identity.AccountLockOrderError):
            identity.lock_account(s, menor)
    finally:
        s.rollback()
        s.close()


# ================================================================= INT-B


@pytest.fixture
def revisao_exportada(app, db, admin):
    """abcasa-2026: revisão 1 publicada; revisão 2 com o EXP001 num estande
    completo, exportada (pronta para publicar)."""
    from .exportar_para_app import NO_EXP001, complete_stand, embedded_package, publish

    storage = app.state.plan_storage
    edition = create_edition(db, slug="abcasa-2026", name="ABCasa 2026", created_by=admin)
    rev1 = edition.revisions[0]
    pkg.register_package_source(db, storage, rev1, embedded_package(), created_by=admin)
    publish(db, storage, rev1)
    rev2 = pub.create_revision(db, edition, created_by=None)
    complete_stand(db, storage, rev2, code="EXP001", node_id=NO_EXP001)
    exp = add_exhibitor(db, rev2, ExhibitorInput(
        name="3UD PLASTIC NOVO", external_code="EXP001", stand_codes=("A-1",)))
    exportado = pkg.export_package(db, storage, rev2, created_by=None)
    db.commit()
    return rev2.id, exportado.id, exp.id


def _publicar(app, rev_id: int, export_id: int):
    def f(s):
        pub.publish_revision(s, app.state.plan_storage, s.get(EditionRevision, rev_id),
                             export_id, published_by=None)
    return f


def _renomear(rev_id: int, exp_id: int, nome: str):
    def f(s):
        revision = s.get(EditionRevision, rev_id)
        update_exhibitor(s, revision, s.get(Exhibitor, exp_id), ExhibitorInput(
            name=nome, external_code="EXP001", stand_codes=("A-1",)))
    return f


@com_planta
@so_postgres
def test_alteracao_que_espera_a_publicacao_e_recusada(app, db, revisao_exportada):
    rev_id, export_id, exp_id = revisao_exportada
    esperou, r = em_ordem(app, _publicar(app, rev_id, export_id),
                          _renomear(rev_id, exp_id, "OUTRO NOME"))
    assert esperou and r == {"erro": "RevisionDataError"}
    db.expire_all()
    assert db.get(EditionRevision, rev_id).status == RevisionStatus.PUBLICADA
    assert db.get(Exhibitor, exp_id).name == "3UD PLASTIC NOVO"


@com_planta
@so_postgres
def test_publicacao_que_espera_a_alteracao_e_recusada(app, db, revisao_exportada):
    rev_id, export_id, exp_id = revisao_exportada
    esperou, r = em_ordem(app, _renomear(rev_id, exp_id, "OUTRO NOME"),
                          _publicar(app, rev_id, export_id))
    assert esperou and r == {"erro": "PublicationError"}
    db.expire_all()
    assert db.get(EditionRevision, rev_id).status == RevisionStatus.RASCUNHO
    assert db.get(Exhibitor, exp_id).name == "OUTRO NOME"


@com_planta
def test_revisao_publicada_recusa_alteracao_sequencial(app, db, revisao_exportada):
    rev_id, export_id, exp_id = revisao_exportada
    _publicar(app, rev_id, export_id)(db)
    db.commit()
    with pytest.raises(RevisionDataError):
        _renomear(rev_id, exp_id, "OUTRO NOME")(db)
