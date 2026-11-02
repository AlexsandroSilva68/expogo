"""Regressões das duas falhas da auditoria da F6.1.

1. Um convite antigo não pode devolver um vínculo suspenso ou revogado.
2. Uma autenticação feita antes da redefinição de senha (ou da revogação
   global, ou da desativação) não pode emitir sessão depois dela.

Aqui ficam as sequências determinísticas (rodam também no SQLite). As
disputas reais entre transações estão em `test_identity_concurrency.py`
(só no PostgreSQL descartável).
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select

from app import exhibitor_access as access
from app import identity
from app.access_errors import AccessError
from app.exhibitor_access import Permission
from app.mailer import MailKind
from app.models import (
    AppUser,
    ExhibitorInvitation,
    ExhibitorMembership,
    MembershipEventKind,
    MembershipRole,
    MembershipStatus,
    SessionPurpose,
    UserSession,
)

from .identity_support import (
    API,
    PASSWORD,
    accept,
    auth,
    invite_owner,
    login,
    owner_with_portal,
    portal_login,
    staff,
    verified_account,
    world,
)

PUBLICAR = Permission.PUBLICACOES_PUBLICAR.value


def team_url(space) -> str:
    return f"{API}/portal/exhibitors/{space.public_id}"


def invite(client, portal, space, email, permissions):
    r = client.post(f"{team_url(space)}/invitations",
                    json={"email": email, "permissions": permissions},
                    headers=auth(portal))
    assert r.status_code == 201, r.text
    return r.json()["invitation_id"]


def ctx(client, token, space):
    return client.get(f"{API}/exhibitors/{space.public_id}/context", headers=auth(token))


# ====================================== 1. convite antigo × vínculo revogado


@pytest.fixture
def cenario(client, db, mailer):
    """Funcionário ativo com `publicacoes.publicar` e um convite novo,
    pendente, para o mesmo e-mail (emitido enquanto o vínculo estava
    ativo)."""
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, mid = staff(client, mailer, portal, w.space_a, "f@a.com", [PUBLICAR])
    invitation_id = invite(client, portal, w.space_a, "f@a.com", [PUBLICAR])
    old_token = mailer.last(MailKind.INVITATION, "f@a.com").token
    return w, portal, token, mid, invitation_id, old_token


@pytest.mark.parametrize("acao, estado", [("revoke", "revogado"), ("suspend", "suspenso")])
def test_suspender_ou_revogar_fecha_os_convites_pendentes(client, db, cenario, acao, estado):
    w, portal, token, mid, invitation_id, old_token = cenario
    r = client.post(f"{team_url(w.space_a)}/members/{mid}/{acao}", headers=auth(portal))
    assert r.json()["status"] == estado
    db.expire_all()
    assert db.get(ExhibitorInvitation, invitation_id).revoked_at is not None


@pytest.mark.parametrize("acao, codigo", [("revoke", 404), ("suspend", 403)])
def test_convite_antigo_nao_devolve_o_acesso(client, db, cenario, acao, codigo):
    w, portal, token, mid, _, old_token = cenario
    client.post(f"{team_url(w.space_a)}/members/{mid}/{acao}", headers=auth(portal))
    r = accept(client, token, old_token)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    assert ctx(client, token, w.space_a).status_code == codigo
    db.expire_all()
    vinculo = db.get(ExhibitorMembership, mid)
    assert vinculo.status != MembershipStatus.ATIVO
    assert [row.permission for row in vinculo.permission_rows] == [PUBLICAR]


def test_convite_anterior_a_revogacao_e_recusado_mesmo_se_reaberto(client, db, cenario):
    """Defesa adicional: mesmo que o convite antigo não tivesse sido fechado
    (simulado reabrindo-o direto no banco), ele foi emitido antes da
    revogação e não devolve o acesso."""
    w, portal, token, mid, invitation_id, old_token = cenario
    client.post(f"{team_url(w.space_a)}/members/{mid}/revoke", headers=auth(portal))
    db.execute(
        ExhibitorInvitation.__table__.update()
        .where(ExhibitorInvitation.id == invitation_id)
        .values(revoked_at=None)
    )
    db.commit()
    assert accept(client, token, old_token).json()["error"]["code"] == "invalid_invitation"
    db.expire_all()
    assert db.get(ExhibitorMembership, mid).status == MembershipStatus.REVOGADO


def test_nova_autorizacao_depois_da_revogacao(client, db, mailer, cenario):
    """Só um convite emitido depois da revogação devolve o vínculo, com
    exatamente as permissões dele (nada implícito)."""
    w, portal, token, mid, _, _ = cenario
    client.post(f"{team_url(w.space_a)}/members/{mid}/revoke", headers=auth(portal))
    invite(client, portal, w.space_a, "f@a.com", [])
    assert accept(client, token, mailer.last(MailKind.INVITATION, "f@a.com").token).status_code == 200
    assert ctx(client, token, w.space_a).json()["permissions"] == []
    db.expire_all()
    assert db.get(ExhibitorMembership, mid).status == MembershipStatus.ATIVO


def test_reativacao_deliberada_depois_da_suspensao(client, db, cenario):
    w, portal, token, mid, _, old_token = cenario
    client.post(f"{team_url(w.space_a)}/members/{mid}/suspend", headers=auth(portal))
    client.post(f"{team_url(w.space_a)}/members/{mid}/reactivate", headers=auth(portal))
    assert ctx(client, token, w.space_a).status_code == 200
    # O convite antigo continua fechado.
    assert accept(client, token, old_token).status_code == 400


def test_historico_da_revogacao_preservado(client, db, mailer, cenario):
    w, portal, token, mid, _, _ = cenario
    client.post(f"{team_url(w.space_a)}/members/{mid}/suspend", headers=auth(portal))
    client.post(f"{team_url(w.space_a)}/members/{mid}/reactivate", headers=auth(portal))
    client.post(f"{team_url(w.space_a)}/members/{mid}/revoke", headers=auth(portal))
    invite(client, portal, w.space_a, "f@a.com", [])
    accept(client, token, mailer.last(MailKind.INVITATION, "f@a.com").token)
    db.expire_all()
    vinculo = db.get(ExhibitorMembership, mid)
    eventos = access.membership_history(db, vinculo)
    assert [e.kind for e in eventos] == [
        MembershipEventKind.CONCEDIDO,
        MembershipEventKind.SUSPENSO,
        MembershipEventKind.REATIVADO,
        MembershipEventKind.REVOGADO,
        MembershipEventKind.CONCEDIDO,
    ]
    assert eventos[0].permissions == PUBLICAR and eventos[-1].permissions == ""
    assert eventos[0].invitation_id != eventos[-1].invitation_id
    # As datas da última suspensão e revogação continuam no vínculo.
    assert vinculo.revoked_at is not None and vinculo.suspended_at is not None


def test_revogacao_em_um_expositor_nao_mexe_no_outro(client, db, mailer):
    w = world(db)
    portal_a = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    portal_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    token, mid_a = staff(client, mailer, portal_a, w.space_a, "f@x.com", [PUBLICAR])
    invite(client, portal_b, w.space_b, "f@x.com", [PUBLICAR])
    convite_b = mailer.last(MailKind.INVITATION, "f@x.com").token
    client.post(f"{team_url(w.space_a)}/members/{mid_a}/revoke", headers=auth(portal_a))
    # O convite pendente do outro expositor continua valendo.
    assert accept(client, token, convite_b).status_code == 200
    assert ctx(client, token, w.space_b).json()["permissions"] == [PUBLICAR]
    assert ctx(client, token, w.space_a).status_code == 404


def test_revogar_o_acesso_principal_fecha_o_convite_pendente(client, db, mailer):
    """Um convite pendente para o mesmo e-mail, emitido antes da revogação
    (montado direto no banco: com o acesso ativo, o painel não emite outro),
    é fechado e não devolve o acesso; um convite posterior devolve."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    db.add(ExhibitorInvitation(
        space_id=w.space_a.id, email="dono@a.com", role=MembershipRole.RESPONSAVEL,
        token_hash=identity.secret_hash("convite-antigo"),
        expires_at=access.utcnow() + access.INVITATION_TTL,
    ))
    db.commit()
    access.revoke_owner(db, w.space_a, w.admin)
    db.commit()
    t = login(client, "dono@a.com")
    assert accept(client, t, "convite-antigo").json()["error"]["code"] == "invalid_invitation"
    dono = db.scalar(select(ExhibitorMembership).where(
        ExhibitorMembership.space_id == w.space_a.id))
    assert [e.kind for e in access.membership_history(db, dono)] == [
        MembershipEventKind.CONCEDIDO, MembershipEventKind.REVOGADO]
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    db.commit()
    novo = mailer.last(MailKind.INVITATION, "dono@a.com").token
    assert accept(client, t, novo).status_code == 200


# ============================= 2. autenticação anterior × troca de senha


def _sessions(app):
    return app.state.session_factory


def _reset(app, mailer, email: str, new_password: str) -> None:
    with _sessions(app)() as s:
        identity.request_password_reset(s, mailer, email)
        s.commit()
    token = mailer.last(MailKind.RESET_PASSWORD, email).token
    with _sessions(app)() as s:
        identity.reset_password(s, token, new_password)
        s.commit()


def test_autenticacao_antiga_nao_emite_sessao_depois_da_redefinicao(app, client, mailer):
    verified_account(client, mailer, "c@x.com")
    login_session = _sessions(app)()
    autenticado = identity.authenticate(login_session, "c@x.com", PASSWORD, "1.1.1.1")
    login_session.commit()  # a senha antiga conferiu; a sessão ainda não existe
    _reset(app, mailer, "c@x.com", "senha-nova-bem-forte")
    with pytest.raises(AccessError) as e:
        identity.create_session(login_session, autenticado, SessionPurpose.MOBILE)
    assert (e.value.status, e.value.code) == (401, "authentication_expired")
    login_session.rollback()
    login_session.close()
    with _sessions(app)() as s:
        assert s.scalar(select(UserSession)) is None
    # A senha nova entra normalmente.
    token = login(client, "c@x.com", "senha-nova-bem-forte")
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 200


@pytest.mark.parametrize("invalida", ["revoke-all", "deactivate"])
def test_autenticacao_antiga_invalidada_por_revogacao_global_ou_desativacao(
    app, client, mailer, invalida
):
    verified_account(client, mailer, "c@x.com")
    outra = login(client, "c@x.com")
    login_session = _sessions(app)()
    autenticado = identity.authenticate(login_session, "c@x.com", PASSWORD, "1.1.1.1")
    login_session.commit()
    if invalida == "revoke-all":
        assert client.post(f"{API}/auth/sessions/revoke-all", headers=auth(outra)).status_code == 204
    else:
        with _sessions(app)() as s:
            identity.deactivate_user(s, s.scalar(select(AppUser)))
            s.commit()
    with pytest.raises(AccessError) as e:
        identity.create_session(login_session, autenticado, SessionPurpose.PORTAL)
    assert e.value.code == "authentication_expired"
    login_session.close()


def test_redefinicao_revoga_sessoes_mobile_e_de_portal(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    app_token = login(client, "dono@a.com")
    client.post(f"{API}/auth/password/forgot", json={"email": "dono@a.com"})
    token = mailer.last(MailKind.RESET_PASSWORD).token
    nova = "senha-nova-bem-forte"
    assert client.post(f"{API}/auth/password/reset",
                       json={"token": token, "new_password": nova}).status_code == 204
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 401
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(portal)).status_code == 401
    # Depois: login no portal com a senha nova; continua uma sessão de
    # portal só, e um login no app não derruba o portal.
    novo_portal = portal_login(client, "dono@a.com", nova).json()["access_token"]
    login(client, "dono@a.com", nova)
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(novo_portal)).status_code == 200
    segundo = portal_login(client, "dono@a.com", nova).json()["access_token"]
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(novo_portal)).status_code == 401
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(segundo)).status_code == 200


def test_sessao_de_geracao_antiga_nao_vale_mesmo_sem_revogacao(client, db, mailer):
    """A geração protege além da revogação: uma sessão de geração antiga,
    mesmo com a revogação desfeita direto no banco, é recusada."""
    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")
    client.post(f"{API}/auth/password/forgot", json={"email": "c@x.com"})
    client.post(f"{API}/auth/password/reset",
                json={"token": mailer.last(MailKind.RESET_PASSWORD).token,
                      "new_password": "senha-nova-bem-forte"})
    db.execute(UserSession.__table__.update().values(revoked_at=None, revoked_reason=None))
    db.commit()
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401
    user = db.scalar(select(AppUser))
    db.refresh(user)
    assert user.auth_generation == 1


def test_conflito_na_emissao_falha_com_seguranca(app, client, mailer, monkeypatch):
    """Conflito no banco ao gravar a sessão: 409, nada é emitido e a
    transação segue utilizável."""
    verified_account(client, mailer, "c@x.com")
    existente = login(client, "c@x.com")
    repetido = identity.secret_hash(existente)
    monkeypatch.setattr(identity, "new_secret", lambda: ("x", repetido))
    with _sessions(app)() as s:
        autenticado = identity.authenticate(s, "c@x.com", PASSWORD, "1.1.1.1")
        with pytest.raises(AccessError) as e:
            identity.create_session(s, autenticado, SessionPurpose.MOBILE)
        assert (e.value.status, e.value.code) == (409, "concurrent_change")
        assert s.scalar(select(AppUser.email)) == "c@x.com"  # transação viva
        s.rollback()
    with _sessions(app)() as s:
        assert len(s.scalars(select(UserSession)).all()) == 1


def test_renovacao_depois_da_redefinicao_falha(client, mailer):
    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")
    client.post(f"{API}/auth/password/forgot", json={"email": "c@x.com"})
    client.post(f"{API}/auth/password/reset",
                json={"token": mailer.last(MailKind.RESET_PASSWORD).token,
                      "new_password": "senha-nova-bem-forte"})
    assert client.post(f"{API}/auth/session/refresh", headers=auth(token)).status_code == 401


# ====================== 3. convite antigo × permissão retirada (2ª auditoria)


def _set_perms(client, portal, space, mid, permissions):
    r = client.put(f"{team_url(space)}/members/{mid}/permissions",
                   json={"permissions": permissions}, headers=auth(portal))
    assert r.status_code == 200, r.text
    return r


def test_retirar_permissao_fecha_o_convite_pendente(client, db, cenario):
    w, portal, token, mid, invitation_id, old_token = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    db.expire_all()
    assert db.get(ExhibitorInvitation, invitation_id).revoked_at is not None


def test_convite_antigo_nao_devolve_permissao_retirada(client, db, cenario):
    w, portal, token, mid, _, old_token = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    r = accept(client, token, old_token)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    assert ctx(client, token, w.space_a).json()["permissions"] == []
    db.expire_all()
    assert db.get(ExhibitorMembership, mid).permission_rows == []


def test_convite_antigo_reaberto_a_forca_nao_devolve_permissao(client, db, cenario):
    """Defesa adicional: convite anterior à última decisão registrada."""
    w, portal, token, mid, invitation_id, old_token = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    db.execute(ExhibitorInvitation.__table__.update()
               .where(ExhibitorInvitation.id == invitation_id).values(revoked_at=None))
    db.commit()
    assert accept(client, token, old_token).json()["error"]["code"] == "invalid_invitation"
    assert ctx(client, token, w.space_a).json()["permissions"] == []


def test_nova_concessao_depois_da_retirada(client, db, mailer, cenario):
    w, portal, token, mid, _, _ = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    invite(client, portal, w.space_a, "f@a.com", [PUBLICAR])
    novo = mailer.last(MailKind.INVITATION, "f@a.com").token
    assert accept(client, token, novo).status_code == 200
    assert ctx(client, token, w.space_a).json()["permissions"] == [PUBLICAR]
    # A concessão direta, pelo próprio responsável, também vale.
    _set_perms(client, portal, w.space_a, mid, [])
    _set_perms(client, portal, w.space_a, mid, [PUBLICAR])
    assert ctx(client, token, w.space_a).json()["permissions"] == [PUBLICAR]


def test_reativacao_tambem_fecha_convites_pendentes(client, db, mailer, cenario):
    """Convite emitido durante a suspensão e a reativação deliberada depois:
    a reativação é a decisão mais recente, e o convite pendente fecha."""
    w, portal, token, mid, _, _ = cenario
    client.post(f"{team_url(w.space_a)}/members/{mid}/suspend", headers=auth(portal))
    invite_id = invite(client, portal, w.space_a, "f@a.com", [])
    pendente = mailer.last(MailKind.INVITATION, "f@a.com").token
    client.post(f"{team_url(w.space_a)}/members/{mid}/reactivate", headers=auth(portal))
    db.expire_all()
    assert db.get(ExhibitorInvitation, invite_id).revoked_at is not None
    assert accept(client, token, pendente).status_code == 400
    assert ctx(client, token, w.space_a).json()["permissions"] == [PUBLICAR]


def test_retirada_em_um_expositor_preserva_o_outro(client, db, mailer):
    w = world(db)
    portal_a = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    portal_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    token, mid_a = staff(client, mailer, portal_a, w.space_a, "f@x.com", [PUBLICAR])
    invite(client, portal_b, w.space_b, "f@x.com", [PUBLICAR])
    convite_b = mailer.last(MailKind.INVITATION, "f@x.com").token
    # Outro destinatário no mesmo espaço: o convite dele não é tocado.
    outro_id = invite(client, portal_a, w.space_a, "outro@a.com", [PUBLICAR])
    _set_perms(client, portal_a, w.space_a, mid_a, [])
    db.expire_all()
    assert db.get(ExhibitorInvitation, outro_id).revoked_at is None
    assert accept(client, token, convite_b).status_code == 200
    assert ctx(client, token, w.space_b).json()["permissions"] == [PUBLICAR]
    assert ctx(client, token, w.space_a).json()["permissions"] == []


def test_historico_das_permissoes(client, db, mailer, cenario):
    w, portal, token, mid, _, old_token = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    accept(client, token, old_token)  # recusado: não entra no histórico
    invite(client, portal, w.space_a, "f@a.com", [PUBLICAR])
    accept(client, token, mailer.last(MailKind.INVITATION, "f@a.com").token)
    db.expire_all()
    eventos = access.membership_history(db, db.get(ExhibitorMembership, mid))
    assert [(e.kind, e.permissions) for e in eventos] == [
        (MembershipEventKind.CONCEDIDO, PUBLICAR),
        (MembershipEventKind.PERMISSOES, ""),
        (MembershipEventKind.CONCEDIDO, PUBLICAR),
    ]


def test_sem_autoelevacao_pelo_convite(client, db, mailer, cenario):
    """O funcionário não recupera a permissão por conta própria: nem com o
    convite antigo, nem com o convite de outra pessoa, nem pelo portal."""
    w, portal, token, mid, _, old_token = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    invite(client, portal, w.space_a, "colega@a.com", [PUBLICAR])
    do_colega = mailer.last(MailKind.INVITATION, "colega@a.com").token
    assert accept(client, token, old_token).status_code == 400
    assert accept(client, token, do_colega).status_code == 403
    r = client.put(f"{team_url(w.space_a)}/members/{mid}/permissions",
                   json={"permissions": [PUBLICAR]}, headers=auth(token))
    assert r.status_code == 403
    assert ctx(client, token, w.space_a).json()["permissions"] == []


# ===================== 4. ordem das travas: conta → sessões (2ª auditoria)


def test_resolver_a_sessao_nao_grava_nada(app, client, mailer):
    """Resolver a sessão só lê; o último uso é gravado no fim da requisição,
    depois da trava da conta."""
    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")
    with _sessions(app)() as s:
        record = identity.resolve_session(s, token)
        assert record is not None
        assert not s.dirty and not s.new
        assert record.last_used_at is None
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 200
    with _sessions(app)() as s:
        assert s.scalar(select(UserSession.last_used_at)) is not None


def test_conflito_transacional_do_banco_vira_409(client, mailer, monkeypatch):
    """Deadlock ou falha de serialização: 409 `concurrent_change`, com a
    transação desfeita. Outros erros do banco não são mascarados."""
    from sqlalchemy.exc import OperationalError

    from app import api_auth

    class Conflito(Exception):
        sqlstate = "40P01"

    class Outro(Exception):
        sqlstate = "23502"

    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")

    def explode(orig):
        def fn(*args, **kwargs):
            raise OperationalError("UPDATE ...", {}, orig)
        return fn

    monkeypatch.setattr(api_auth.identity, "revoke_session", explode(Conflito()))
    r = client.post(f"{API}/auth/logout", headers=auth(token))
    assert r.status_code == 409 and r.json()["error"]["code"] == "concurrent_change"
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 200
    monkeypatch.setattr(api_auth.identity, "revoke_session", explode(Outro()))
    with pytest.raises(OperationalError):
        client.post(f"{API}/auth/logout", headers=auth(token))


# ============== 5. confirmação antes da resposta (4ª auditoria): FastAPI real


class _Orig(Exception):
    """Erro de driver com código do PostgreSQL (`sqlstate`)."""

    def __init__(self, sqlstate: str) -> None:
        super().__init__(sqlstate)
        self.sqlstate = sqlstate


def _failing_commits(app, monkeypatch):
    """Troca a fábrica de sessões da API por uma cuja próxima confirmação
    falha com o `sqlstate` armado. Devolve a função que arma a falha."""
    from sqlalchemy.exc import OperationalError
    from sqlalchemy.orm import Session as OrmSession
    from sqlalchemy.orm import sessionmaker

    armed: list[str] = []

    class FailingSession(OrmSession):
        def commit(self) -> None:
            if armed:
                raise OperationalError("COMMIT", {}, _Orig(armed.pop()))
            super().commit()

    monkeypatch.setattr(
        app.state, "session_factory",
        sessionmaker(bind=app.state.engine, class_=FailingSession,
                     expire_on_commit=False),
    )
    return armed.append


def _generation(app, email):
    with app.state.engine.connect() as conn:
        return conn.execute(
            select(AppUser.auth_generation).where(AppUser.email == email)
        ).scalar_one()


def test_revogacao_global_com_commit_falho_nao_responde_204(app, client, mailer, monkeypatch):
    """O cenário da auditoria: antes, 204 seguido de rollback. Agora a
    resposta é a própria falha, e o estado bate com ela."""
    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")
    antes = _generation(app, "c@x.com")
    arm = _failing_commits(app, monkeypatch)
    arm("40P01")
    r = client.post(f"{API}/auth/sessions/revoke-all", headers=auth(token))
    assert r.status_code == 409 and r.json()["error"]["code"] == "concurrent_change"
    assert _generation(app, "c@x.com") == antes
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 200
    # Sem falha: 204, e aí sim o token deixa de valer.
    assert client.post(f"{API}/auth/sessions/revoke-all", headers=auth(token)).status_code == 204
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401
    assert _generation(app, "c@x.com") == antes + 1


def test_falha_inesperada_no_commit_e_500_sem_mudar_o_estado(app, mailer, monkeypatch):
    from fastapi.testclient import TestClient

    with TestClient(app, raise_server_exceptions=False) as client:
        verified_account(client, mailer, "c@x.com")
        token = login(client, "c@x.com")
        arm = _failing_commits(app, monkeypatch)
        arm("23502")  # não é conflito transacional: não vira 409
        r = client.post(f"{API}/auth/logout", headers=auth(token))
        assert r.status_code == 500
        assert client.get(f"{API}/me", headers=auth(token)).status_code == 200


def test_falha_no_registro_de_ultimo_uso_vira_a_resposta(app, client, mailer, monkeypatch):
    from sqlalchemy.exc import OperationalError

    from app import api_common

    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")

    def falha(session):
        raise OperationalError("UPDATE user_sessions", {}, _Orig("40P01"))

    monkeypatch.setattr(api_common, "touch_sessions", falha)
    r = client.get(f"{API}/me", headers=auth(token))
    assert r.status_code == 409 and r.json()["error"]["code"] == "concurrent_change"
    monkeypatch.undo()
    with app.state.session_factory() as s:
        assert s.scalar(select(UserSession.last_used_at)) is None


def test_permissoes_com_commit_falho(app, client, db, monkeypatch, cenario):
    w, portal, token, mid, _, _ = cenario
    arm = _failing_commits(app, monkeypatch)
    arm("40001")
    r = client.put(f"{team_url(w.space_a)}/members/{mid}/permissions",
                   json={"permissions": []}, headers=auth(portal))
    assert r.status_code == 409
    db.expire_all()
    vinculo = db.get(ExhibitorMembership, mid)
    assert [p.permission for p in vinculo.permission_rows] == [PUBLICAR]
    assert [e.kind for e in access.membership_history(db, vinculo)] == [
        MembershipEventKind.CONCEDIDO]
    # O convite pendente não foi fechado (nada ficou pela metade).
    assert db.scalar(select(func.count(ExhibitorInvitation.id)).where(
        ExhibitorInvitation.email == "f@a.com",
        ExhibitorInvitation.accepted_at.is_(None),
        ExhibitorInvitation.revoked_at.is_(None))) == 1


def test_aceite_de_convite_com_commit_falho(app, client, db, mailer, monkeypatch):
    w = world(db)
    verified_account(client, mailer, "dono@a.com")
    t = login(client, "dono@a.com")
    convite = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    arm = _failing_commits(app, monkeypatch)
    arm("40P01")
    r = accept(client, t, convite)
    assert r.status_code == 409
    db.expire_all()
    assert db.scalar(select(ExhibitorInvitation)).accepted_at is None
    assert db.scalar(select(func.count(ExhibitorMembership.id))) == 0
    # O mesmo convite continua utilizável.
    assert accept(client, t, convite).status_code == 200


def test_operacoes_bem_sucedidas_continuam_gravando(app, client, db, mailer, cenario):
    w, portal, token, mid, invitation_id, old_token = cenario
    _set_perms(client, portal, w.space_a, mid, [])
    db.expire_all()
    assert db.get(ExhibitorMembership, mid).permission_rows == []
    assert client.post(f"{API}/auth/logout", headers=auth(token)).status_code == 204
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401


# ===================== 6. tokens de recuperação: conta → tokens (4ª auditoria)


def test_dois_tokens_validos_um_redefine_e_o_outro_e_invalidado(app, client, db, mailer):
    """Dois links válidos da mesma conta (montados direto no banco: a
    emissão em série não deixa isso acontecer). O primeiro redefine; o
    segundo fica inválido; sessões e geração conferidas."""
    from app.models import TokenPurpose, UserToken

    verified_account(client, mailer, "c@x.com")
    token = login(client, "c@x.com")
    user = db.scalar(select(AppUser))
    for raw in ("link-a", "link-b"):
        db.add(UserToken(user_id=user.id, purpose=TokenPurpose.RESET_PASSWORD,
                         token_hash=identity.secret_hash(raw),
                         expires_at=access.utcnow() + identity.RESET_PASSWORD_TTL))
    db.commit()
    antes = _generation(app, "c@x.com")
    r = client.post(f"{API}/auth/password/reset",
                    json={"token": "link-a", "new_password": "senha-nova-bem-forte"})
    assert r.status_code == 204
    r = client.post(f"{API}/auth/password/reset",
                    json={"token": "link-b", "new_password": "outra-senha-bem-forte"})
    assert r.status_code == 400
    assert _generation(app, "c@x.com") == antes + 1
    assert client.get(f"{API}/me", headers=auth(token)).status_code == 401
    login(client, "c@x.com", "senha-nova-bem-forte")


def test_emissao_em_serie_deixa_um_link_valido(client, db, mailer):
    from app.models import TokenPurpose, UserToken

    verified_account(client, mailer, "c@x.com")
    for _ in range(3):
        client.post(f"{API}/auth/password/forgot", json={"email": "c@x.com"})
    validos = db.scalars(select(UserToken).where(
        UserToken.purpose == TokenPurpose.RESET_PASSWORD,
        UserToken.consumed_at.is_(None), UserToken.revoked_at.is_(None))).all()
    assert len(validos) == 1
    assert validos[0].token_hash == identity.secret_hash(
        mailer.last(MailKind.RESET_PASSWORD).token)
