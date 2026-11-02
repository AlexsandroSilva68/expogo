"""Concorrência (F6.1): aceite do mesmo convite, consumo do mesmo token,
dois acessos principais e logins simultâneos no portal.

Só no PostgreSQL descartável (`docker-compose.test.yml`): o SQLite
serializa as escritas e não reproduz a disputa real entre transações.
"""

from __future__ import annotations

import threading
from collections.abc import Callable

import pytest
from sqlalchemy import func, select

from app import exhibitor_access as access
from app import identity
from app.access_errors import AccessError
from app.mailer import MailKind
from app.models import (
    AppUser,
    ExhibitorMembership,
    MembershipRole,
    MembershipStatus,
    SessionPurpose,
    UserSession,
    utcnow,
)

from .conftest import TEST_DATABASE_URL
from .identity_support import invite_owner, world

pytestmark = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"),
    reason="concorrência real só no PostgreSQL descartável",
)

TENTATIVAS = 8


def race(app, work: Callable, n: int = TENTATIVAS) -> tuple[int, list[str]]:
    """Roda [work] em [n] transações simultâneas. Devolve quantas
    confirmaram e os códigos de erro das outras."""
    barrier = threading.Barrier(n)
    ok = 0
    errors: list[str] = []
    lock = threading.Lock()

    def run(i: int) -> None:
        nonlocal ok
        session = app.state.session_factory()
        try:
            barrier.wait()
            work(session, i)
            session.commit()
            with lock:
                ok += 1
        except AccessError as e:
            session.rollback()
            with lock:
                errors.append(e.code)
        except Exception as e:  # noqa: BLE001 — registra qualquer outra falha
            session.rollback()
            with lock:
                errors.append(type(e).__name__)
        finally:
            session.close()

    threads = [threading.Thread(target=run, args=(i,)) for i in range(n)]
    for t in threads:
        t.start()
    for t in threads:
        t.join(30)
    return ok, errors


def _verified(db, email: str) -> AppUser:
    user = AppUser(email=email, name="X", password_hash="h", email_verified_at=utcnow())
    db.add(user)
    db.commit()
    return user


def _auth(session, user_id: int) -> identity.Authentication:
    user = session.get(AppUser, user_id)
    return identity.Authentication(user, user.auth_generation)


def test_mesmo_convite_aceito_uma_vez(app, db, mailer):
    w = world(db)
    user = _verified(db, "dono@a.com")
    token = invite_owner(db, mailer, w, w.space_a, "dono@a.com")

    def work(session, _):
        access.accept_invitation(session, session.get(AppUser, user.id), token)

    ok, errors = race(app, work)
    assert ok == 1
    assert errors == ["invalid_invitation"] * (TENTATIVAS - 1)


def test_dois_acessos_principais_simultaneos(app, db, mailer):
    """Dois convites de acesso principal pendentes (e-mails diferentes)
    aceitos ao mesmo tempo: só um vira responsável.

    Desde a F6.2 / E1 (decisão D3), a emissão deixa um só convite pendente
    por espaço, então este estado não se alcança pelos serviços. Os dois
    convites são montados direto no banco (como dados anteriores à D3), para
    continuar provando a última defesa: o índice parcial
    `uq_space_responsavel_ativo`.
    """
    from app.identity import secret_hash
    from app.models import ExhibitorInvitation

    w = world(db)
    users = [_verified(db, f"dono{i}@a.com") for i in range(2)]
    tokens = [f"convite-legado-{i}" for i in range(2)]
    for u, token in zip(users, tokens):
        db.add(ExhibitorInvitation(
            space_id=w.space_a.id, email=u.email, role=MembershipRole.RESPONSAVEL,
            token_hash=secret_hash(token), issued_by_admin_id=w.admin.id,
            expires_at=utcnow() + access.INVITATION_TTL,
        ))
    db.commit()

    def work(session, i):
        access.accept_invitation(session, session.get(AppUser, users[i].id), tokens[i])

    ok, errors = race(app, work, 2)
    assert ok == 1 and errors == ["owner_exists"]
    db.expire_all()
    assert db.scalar(select(func.count(ExhibitorMembership.id)).where(
        ExhibitorMembership.space_id == w.space_a.id,
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
        ExhibitorMembership.status == MembershipStatus.ATIVO)) == 1


def test_mesmo_link_de_recuperacao_usado_uma_vez(app, db, mailer):
    user = _verified(db, "r@x.com")
    identity.request_password_reset(db, mailer, user.email)
    db.commit()
    token = mailer.last(MailKind.RESET_PASSWORD).token

    def work(session, i):
        identity.reset_password(session, token, f"senha-nova-forte-{i}")

    ok, errors = race(app, work)
    assert ok == 1
    assert errors == ["invalid_token"] * (TENTATIVAS - 1)


def test_logins_simultaneos_no_portal_deixam_uma_sessao(app, db):
    user = _verified(db, "dono@a.com")

    def work(session, _):
        identity.create_session(session, _auth(session, user.id),
                                SessionPurpose.PORTAL)

    ok, errors = race(app, work)
    assert ok == TENTATIVAS and errors == []  # cada login revoga o anterior
    db.expire_all()
    assert db.scalar(select(func.count(UserSession.id)).where(
        UserSession.user_id == user.id,
        UserSession.purpose == SessionPurpose.PORTAL,
        UserSession.revoked_at.is_(None))) == 1


def test_renovacoes_simultaneas_da_mesma_sessao(app, db):
    user = _verified(db, "c@x.com")
    _, record = identity.create_session(db, _auth(db, user.id), SessionPurpose.MOBILE)
    db.commit()

    def work(session, _):
        identity.rotate_session(session, session.get(UserSession, record.id))

    ok, errors = race(app, work)
    assert ok == 1
    assert errors == ["not_authenticated"] * (TENTATIVAS - 1)


RODADAS = 10


def test_aceite_de_convite_antigo_concorrente_com_revogacao(app, db, mailer):
    """Funcionário ativo, convite novo pendente, e ao mesmo tempo: o aceite
    desse convite e a revogação do vínculo. Em todas as rodadas o vínculo
    termina revogado (a revogação nunca é desfeita pelo aceite)."""
    w = world(db)
    owner = _verified(db, "dono@a.com")
    access.accept_invitation(db, owner, invite_owner(db, mailer, w, w.space_a, "dono@a.com"))
    db.commit()
    for rodada in range(RODADAS):
        email = f"f{rodada}@a.com"
        staff_user = _verified(db, email)
        actor = db.scalar(select(ExhibitorMembership).where(
            ExhibitorMembership.user_id == owner.id))
        access.invite_staff(db, mailer, actor, email, ["publicacoes.publicar"])
        db.commit()
        access.accept_invitation(db, staff_user, mailer.last(MailKind.INVITATION, email).token)
        db.commit()
        access.invite_staff(db, mailer, actor, email, ["publicacoes.publicar"])
        db.commit()
        old_token = mailer.last(MailKind.INVITATION, email).token
        mid = db.scalar(select(ExhibitorMembership.id).where(
            ExhibitorMembership.user_id == staff_user.id))

        def work(session, i, staff_id=staff_user.id, token=old_token, mid=mid):
            if i == 0:
                access.accept_invitation(session, session.get(AppUser, staff_id), token)
            else:
                actor_s = session.scalar(select(ExhibitorMembership).where(
                    ExhibitorMembership.user_id == owner.id))
                access.set_staff_status(session, actor_s, mid, MembershipStatus.REVOGADO)

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"invalid_invitation"}, errors
        db.expire_all()
        assert db.get(ExhibitorMembership, mid).status == MembershipStatus.REVOGADO, rodada


def test_login_concorrente_com_redefinicao_de_senha(app, db, mailer):
    """A senha antiga confere; ao mesmo tempo, a senha é redefinida; depois
    o login tenta emitir a sessão. Nenhuma sessão emitida com a senha antiga
    vale depois da redefinição."""
    for rodada in range(RODADAS):
        email = f"c{rodada}@x.com"
        user = AppUser(email=email, name="X", password_hash=identity.hash_password(
            "senha-antiga-forte"), email_verified_at=utcnow())
        db.add(user)
        db.commit()
        identity.request_password_reset(db, mailer, email)
        db.commit()
        reset_token = mailer.last(MailKind.RESET_PASSWORD, email).token
        emitted: list[str] = []
        barrier = threading.Barrier(2)

        def work(session, i, email=email, reset_token=reset_token):
            if i == 0:
                auth = identity.authenticate(session, email, "senha-antiga-forte", "1.1.1.1")
                barrier.wait()
                raw, _ = identity.create_session(session, auth, SessionPurpose.MOBILE)
                emitted.append(raw)
            else:
                barrier.wait()
                identity.reset_password(session, reset_token, "senha-nova-bem-forte")

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"authentication_expired"}, errors
        with app.state.session_factory() as s:
            for raw in emitted:
                assert identity.resolve_session(s, raw) is None, rodada


# ======================================== 2ª auditoria: permissões e travas


def _owner_and_staff(db, mailer, w, email):
    """Responsável ativo no espaço A, funcionário com `publicacoes.publicar`
    e um convite novo, pendente, para ele. Devolve (owner_id, staff_id,
    membership_id, token do convite pendente)."""
    owner = db.scalar(select(AppUser).where(AppUser.email == "dono@a.com"))
    if owner is None:
        owner = _verified(db, "dono@a.com")
        access.accept_invitation(db, owner, invite_owner(db, mailer, w, w.space_a, "dono@a.com"))
        db.commit()
    staff_user = _verified(db, email)
    actor = db.scalar(select(ExhibitorMembership).where(ExhibitorMembership.user_id == owner.id))
    access.invite_staff(db, mailer, actor, email, ["publicacoes.publicar"])
    db.commit()
    access.accept_invitation(db, staff_user, mailer.last(MailKind.INVITATION, email).token)
    db.commit()
    access.invite_staff(db, mailer, actor, email, ["publicacoes.publicar"])
    db.commit()
    mid = db.scalar(select(ExhibitorMembership.id).where(
        ExhibitorMembership.user_id == staff_user.id))
    return owner.id, staff_user.id, mid, mailer.last(MailKind.INVITATION, email).token


def test_aceite_de_convite_antigo_concorrente_com_retirada_de_permissao(app, db, mailer):
    """Ao mesmo tempo: o aceite do convite antigo (com a permissão) e a
    retirada da permissão. Em todas as rodadas, a permissão termina
    retirada."""
    w = world(db)
    for rodada in range(RODADAS):
        owner_id, staff_id, mid, old_token = _owner_and_staff(db, mailer, w, f"p{rodada}@a.com")

        def work(session, i, staff_id=staff_id, token=old_token, mid=mid, owner_id=owner_id):
            if i == 0:
                access.accept_invitation(session, session.get(AppUser, staff_id), token)
            else:
                actor = session.scalar(select(ExhibitorMembership).where(
                    ExhibitorMembership.user_id == owner_id))
                access.set_staff_permissions(session, actor, mid, [])

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"invalid_invitation"}, errors
        db.expire_all()
        vinculo = db.get(ExhibitorMembership, mid)
        assert access.effective_permissions(vinculo) == frozenset(), rodada


def _session_of(db, email):
    user = _verified(db, email)
    raw, record = identity.create_session(db, _auth(db, user.id), SessionPurpose.MOBILE)
    db.commit()
    return user, raw, record.id


def _no_valid_old_sessions(app, user_id, raws):
    """Depois da disputa, nenhuma sessão da conta vale: nem a original, nem
    uma renovada. Conferido pelo token e por todas as linhas da conta."""
    with app.state.session_factory() as s:
        for raw in raws:
            assert identity.resolve_session(s, raw) is None
        current = s.get(AppUser, user_id)
        validas = [
            r for r in s.scalars(select(UserSession).where(UserSession.user_id == user_id))
            if r.revoked_at is None and current.is_active
            and r.auth_generation == current.auth_generation
        ]
        assert validas == []


@pytest.mark.parametrize("disputa", ["redefinicao", "revogacao_global", "desativacao"])
def test_renovacao_concorrente_com_invalidacao(app, db, mailer, disputa):
    for rodada in range(RODADAS):
        email = f"{disputa}{rodada}@x.com"
        user, raw, sid = _session_of(db, email)
        reset_token = None
        if disputa == "redefinicao":
            identity.request_password_reset(db, mailer, email)
            db.commit()
            reset_token = mailer.last(MailKind.RESET_PASSWORD, email).token
        emitted: list[str] = []

        def work(session, i, uid=user.id, raw=raw, reset_token=reset_token):
            if i == 0:
                # O caminho da API: resolver a sessão e renovar.
                record = identity.resolve_session(session, raw)
                if record is None:
                    raise AccessError(401, "not_authenticated", "x")
                new_raw, _ = identity.rotate_session(session, record)
                emitted.append(new_raw)
            elif disputa == "redefinicao":
                identity.reset_password(session, reset_token, "senha-nova-bem-forte")
            elif disputa == "revogacao_global":
                identity.invalidate_credentials(session, uid, "revogacao_global")
            else:
                identity.deactivate_user(session, session.get(AppUser, uid))

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"not_authenticated", "authentication_expired"}, errors
        assert ok >= 1, errors  # a invalidação sempre conclui
        _no_valid_old_sessions(app, user.id, [raw, *emitted])


# ------------------------------------------- ordem determinística das travas


def _waiting_queries(app) -> list[str]:
    """Consultas de outras conexões esperando por trava neste banco."""
    with app.state.engine.connect() as conn:
        return [
            q for (q,) in conn.exec_driver_sql(
                "SELECT query FROM pg_stat_activity "
                "WHERE wait_event_type = 'Lock' AND datname = current_database() "
                "AND pid <> pg_backend_pid()"
            )
        ]


def _start(app, fn):
    out: dict = {}

    def run():
        s = app.state.session_factory()
        try:
            out["value"] = fn(s)
            s.commit()
            out["result"] = "ok"
        except AccessError as e:
            s.rollback()
            out["result"] = e.code
        except Exception as e:  # noqa: BLE001
            s.rollback()
            out["result"] = type(e).__name__
        finally:
            s.close()

    t = threading.Thread(target=run)
    t.start()
    return t, out


def _wait_blocked(app, t, seconds: float = 5.0) -> list[str]:
    import time

    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        waiting = _waiting_queries(app)
        if waiting or not t.is_alive():
            return waiting
        time.sleep(0.05)
    return _waiting_queries(app)


def test_resolver_a_sessao_nao_segura_trava(app, db, mailer):
    """Uma requisição que só resolveu a sessão não trava nada: a redefinição
    de senha conclui sem esperar, e a renovação posterior é recusada."""
    user, raw, _ = _session_of(db, "a@x.com")
    identity.request_password_reset(db, mailer, "a@x.com")
    db.commit()
    reset_token = mailer.last(MailKind.RESET_PASSWORD, "a@x.com").token
    requisicao = app.state.session_factory()
    assert identity.resolve_session(requisicao, raw) is not None  # transação aberta
    t, out = _start(app, lambda s: identity.reset_password(s, reset_token, "senha-nova-bem-forte"))
    t.join(5)
    assert not t.is_alive() and out["result"] == "ok"
    with pytest.raises(AccessError) as e:
        identity.rotate_session(requisicao, requisicao.get(UserSession, _sid(requisicao, raw)))
    assert e.value.code in {"not_authenticated", "authentication_expired"}
    requisicao.rollback()
    requisicao.close()


def _sid(session, raw):
    return session.scalar(select(UserSession.id).where(
        UserSession.token_hash == identity.secret_hash(raw)))


@pytest.mark.parametrize("primeiro", ["renovacao", "redefinicao", "ultimo_uso"])
def test_a_espera_e_sempre_na_trava_da_conta(app, db, mailer, primeiro):
    """Quem chega depois espera na trava da **conta** (`app_users`), nunca
    numa sessão: a ordem conta → sessões é a mesma nos dois lados, sem
    espera circular. Estado final conferido."""
    user, raw, sid = _session_of(db, f"{primeiro}@x.com")
    identity.request_password_reset(db, mailer, user.email)
    db.commit()
    reset_token = mailer.last(MailKind.RESET_PASSWORD, user.email).token
    holder = app.state.session_factory()
    renewed = None
    if primeiro == "renovacao":
        renewed, _ = identity.rotate_session(holder, holder.get(UserSession, sid))
        t, out = _start(app, lambda s: identity.reset_password(s, reset_token, "senha-nova-bem-forte"))
    elif primeiro == "redefinicao":
        identity.reset_password(holder, reset_token, "senha-nova-bem-forte")

        def renew(s):
            record = identity.resolve_session(s, raw)
            if record is None:
                raise AccessError(401, "not_authenticated", "x")
            return identity.rotate_session(s, record)[0]

        t, out = _start(app, renew)
    else:
        # Fim de uma requisição comum: registra o último uso.
        assert identity.resolve_session(holder, raw) is not None
        identity.touch_sessions(holder)
        t, out = _start(app, lambda s: identity.reset_password(s, reset_token, "senha-nova-bem-forte"))
    waiting = _wait_blocked(app, t)
    assert t.is_alive(), "a segunda transação deveria estar esperando"
    assert len(waiting) == 1, waiting
    assert "FROM app_users" in waiting[0] and "FOR NO KEY UPDATE" in waiting[0], waiting
    holder.commit()
    holder.close()
    t.join(10)
    assert not t.is_alive()
    if primeiro == "redefinicao":
        assert out["result"] in {"not_authenticated", "authentication_expired"}
    else:
        assert out["result"] == "ok"
    # Nenhuma sessão anterior à redefinição vale no fim.
    tokens = [raw, renewed, out.get("value")]
    _no_valid_old_sessions(app, user.id, [t for t in tokens if isinstance(t, str)])


def test_duas_requisicoes_do_responsavel_com_evento_e_ultimo_uso(app, db, mailer):
    """Duas requisições simultâneas do mesmo responsável: cada uma grava um
    evento (chave estrangeira para a conta dele, `FOR KEY SHARE`) e no fim
    registra o último uso (trava da conta). Com `FOR UPDATE` na conta as
    duas esperariam uma pela outra (deadlock); com `FOR NO KEY UPDATE`,
    ambas concluem."""
    w = world(db)
    staff_ids = []
    for i in range(2):
        owner_id, _, mid, _ = _owner_and_staff(db, mailer, w, f"k{i}@a.com")
        staff_ids.append(mid)
    owner = db.get(AppUser, owner_id)
    raw, _ = identity.create_session(db, _auth(db, owner.id), SessionPurpose.PORTAL)
    db.commit()
    for rodada in range(RODADAS):
        perms = [] if rodada % 2 else ["publicacoes.publicar"]

        def work(session, i, perms=perms):
            identity.resolve_session(session, raw)
            # Força o registro de último uso nesta rodada.
            session.info.setdefault("expogo_touch_sessions", {})[
                _sid(session, raw)] = owner_id
            actor = session.scalar(select(ExhibitorMembership).where(
                ExhibitorMembership.user_id == owner_id))
            access.set_staff_permissions(session, actor, staff_ids[i], perms)
            identity.touch_sessions(session)

        ok, errors = race(app, work, 2)
        assert (ok, errors) == (2, []), (rodada, errors)
    db.expire_all()
    for mid in staff_ids:
        esperado = frozenset() if (RODADAS - 1) % 2 else frozenset({"publicacoes.publicar"})
        assert access.effective_permissions(db.get(ExhibitorMembership, mid)) == esperado


# ======================== 4ª auditoria: tokens de recuperação (conta → tokens)


def _account_with_links(db, email, n):
    """Conta com uma sessão do app e [n] links de recuperação válidos
    (montados direto no banco: a emissão em série deixa só um)."""
    from app.models import TokenPurpose, UserToken

    user = AppUser(email=email, name="X", password_hash=identity.hash_password(
        "senha-antiga-forte"), email_verified_at=utcnow())
    db.add(user)
    db.commit()
    raw, _ = identity.create_session(db, _auth(db, user.id), SessionPurpose.MOBILE)
    links = [f"{email}-link-{i}" for i in range(n)]
    for link in links:
        db.add(UserToken(user_id=user.id, purpose=TokenPurpose.RESET_PASSWORD,
                         token_hash=identity.secret_hash(link),
                         expires_at=utcnow() + identity.RESET_PASSWORD_TTL))
    db.commit()
    return user.id, raw, links


def _links_validos(app, user_id):
    from app.models import TokenPurpose, UserToken

    with app.state.session_factory() as s:
        return s.scalar(select(func.count(UserToken.id)).where(
            UserToken.user_id == user_id,
            UserToken.purpose == TokenPurpose.RESET_PASSWORD,
            UserToken.consumed_at.is_(None), UserToken.revoked_at.is_(None),
            UserToken.expires_at > utcnow()))


def test_redefinicoes_simultaneas_com_links_diferentes(app, db):
    """Vários links válidos da mesma conta usados ao mesmo tempo: uma
    redefinição vence, as outras falham com `invalid_token`, sem deadlock.
    No fim: geração +1, senha do vencedor, nenhuma sessão antiga e nenhum
    link restante."""
    for rodada in range(RODADAS):
        uid, raw, links = _account_with_links(db, f"r{rodada}@x.com", 4)
        antes = db.get(AppUser, uid).auth_generation

        def work(session, i, links=links):
            identity.reset_password(session, links[i], f"senha-nova-forte-{i}")

        ok, errors = race(app, work, len(links))
        assert ok == 1 and errors == ["invalid_token"] * (len(links) - 1), errors
        db.expire_all()
        user = db.get(AppUser, uid)
        assert user.auth_generation == antes + 1
        vencedor = [i for i in range(len(links))
                    if identity.verify_password(user.password_hash, f"senha-nova-forte-{i}")]
        assert len(vencedor) == 1
        assert _links_validos(app, uid) == 0
        _no_valid_old_sessions(app, uid, [raw])


def test_emissao_concorrente_com_redefinicao(app, db, mailer):
    """Pedido de link novo × redefinição com o link atual. Sem deadlock; o
    resultado é coerente com a ordem em que a trava da conta foi obtida."""
    for rodada in range(RODADAS):
        email = f"e{rodada}@x.com"
        uid, raw, links = _account_with_links(db, email, 1)
        antes = db.get(AppUser, uid).auth_generation

        def work(session, i, email=email, link=links[0]):
            if i == 0:
                identity.request_password_reset(session, mailer, email)
            else:
                identity.reset_password(session, link, "senha-nova-bem-forte")

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"invalid_token"}, errors
        db.expire_all()
        user = db.get(AppUser, uid)
        if errors:  # a emissão veio antes e revogou o link usado
            assert user.auth_generation == antes
            assert _links_validos(app, uid) == 1
        else:  # a redefinição veio antes; o link novo foi emitido depois
            assert user.auth_generation == antes + 1
            assert _links_validos(app, uid) == 1
            _no_valid_old_sessions(app, uid, [raw])


@pytest.mark.parametrize("primeiro", ["redefinicao", "emissao"])
def test_tokens_esperam_na_trava_da_conta(app, db, mailer, primeiro):
    """Quem chega depois espera na trava da conta (`app_users`), não num
    token: a ordem conta → tokens vale para emissão e consumo."""
    email = f"t-{primeiro}@x.com"
    uid, raw, links = _account_with_links(db, email, 2)
    holder = app.state.session_factory()
    if primeiro == "redefinicao":
        identity.reset_password(holder, links[0], "senha-nova-bem-forte")
    else:
        identity.request_password_reset(holder, mailer, email)
    t, out = _start(app, lambda s: identity.reset_password(s, links[1], "outra-senha-bem-forte"))
    waiting = _wait_blocked(app, t)
    assert t.is_alive(), "a segunda transação deveria estar esperando"
    assert len(waiting) == 1, waiting
    assert "FROM app_users" in waiting[0] and "FOR NO KEY UPDATE" in waiting[0], waiting
    holder.commit()
    holder.close()
    t.join(10)
    assert not t.is_alive()
    # As duas fecham os links anteriores: o segundo link não vale mais.
    assert out["result"] == "invalid_token"
    db.expire_all()
    user = db.get(AppUser, uid)
    assert user.auth_generation == (1 if primeiro == "redefinicao" else 0)
    assert _links_validos(app, uid) == (0 if primeiro == "redefinicao" else 1)
