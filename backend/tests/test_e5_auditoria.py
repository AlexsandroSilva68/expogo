"""Correções da auditoria E5 da F6.2.

1. **Autorização desatualizada:** as escritas da equipe travam o espaço
   primeiro e relêem o ator. Uma decisão confirmada enquanto a requisição
   esperava (suspensão do espaço, revogação do acesso principal, revogação
   ou retirada da delegação do ator) a recusa.
2. **Revogação × aceite do mesmo convite:** transição condicional; a
   resposta corresponde ao estado gravado, nas duas ordens.
3. **Emissões simultâneas para o mesmo e-mail:** em série na trava do
   espaço, mesmo sem conta ou vínculo do destinatário; o índice
   `uq_convite_pendente` é a última defesa.
4. **Administração delegada:** o responsável delega `equipe.gerir` a um
   funcionário, que acessa o portal sem virar responsável.

Os testes de concorrência só rodam no PostgreSQL descartável e são
determinísticos: a primeira transação fica aberta, o teste confirma em
`pg_locks` que a segunda está esperando, e só então a primeira confirma.
Os de regra rodam também no SQLite.
"""

from __future__ import annotations

from datetime import timedelta

import pytest
from alembic import command
from sqlalchemy import create_engine, func, select, text, update
from sqlalchemy.exc import IntegrityError

from app import exhibitor_access as access
from app import identity
from app.exhibitor_access import DELEGATION, Permission
from app.mailer import MailKind
from app.models import (
    AdminUser,
    AppUser,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipEvent,
    MembershipEventKind,
    MembershipRole,
    MembershipStatus,
    UserSession,
    utcnow,
)
from app.identity import secret_hash

from .conftest import TEST_DATABASE_URL
from .identity_support import (
    API,
    accept,
    auth,
    login,
    owner_with_portal,
    portal_login,
    staff,
    verified_account,
    world,
)
from .pg_sync import em_ordem
from .test_migrations import _config
from .test_portal_login_race import so_postgres

PUBLICAR = Permission.PUBLICACOES_PUBLICAR.value
ESTATISTICAS = Permission.ESTATISTICAS_VER.value


def team_url(space: ExhibitorSpace) -> str:
    return f"{API}/portal/exhibitors/{space.public_id}"


def _membro(db, email: str, space: ExhibitorSpace) -> ExhibitorMembership:
    db.expire_all()
    return db.scalar(
        select(ExhibitorMembership)
        .join(AppUser, AppUser.id == ExhibitorMembership.user_id)
        .where(AppUser.email == email, ExhibitorMembership.space_id == space.id)
    )


def _pendentes(db, space_id: int, email: str) -> list[ExhibitorInvitation]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == space_id,
        ExhibitorInvitation.email == email,
        ExhibitorInvitation.accepted_at.is_(None),
        ExhibitorInvitation.revoked_at.is_(None),
    )))


def _equipe(client, db, mailer):
    """Responsável com portal, um delegado com portal e um funcionário
    comum (publicar), no espaço A."""
    w = world(db)
    dono = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    staff(client, mailer, dono, w.space_a, "delegado@a.com", [DELEGATION, PUBLICAR])
    r = portal_login(client, "delegado@a.com")
    assert r.status_code == 200, r.text
    delegado = r.json()["access_token"]
    _, comum_id = staff(client, mailer, dono, w.space_a, "comum@a.com", [PUBLICAR])
    return w, dono, delegado, comum_id


# ===================================================== administração delegada


def test_delegacao_autorizada_sem_transferir_titularidade(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    # O delegado administra a equipe pelo portal.
    r = client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado))
    assert r.status_code == 200
    r = client.post(f"{team_url(w.space_a)}/invitations",
                    json={"email": "novo@a.com", "permissions": [PUBLICAR]},
                    headers=auth(delegado))
    assert r.status_code == 201, r.text
    r = client.put(f"{team_url(w.space_a)}/members/{comum_id}/permissions",
                   json={"permissions": []}, headers=auth(delegado))
    assert r.status_code == 200 and r.json()["permissions"] == []
    # Titularidade preservada: o delegado continua funcionário, e o
    # responsável ativo do espaço continua sendo um só, o mesmo.
    assert _membro(db, "delegado@a.com", w.space_a).role == MembershipRole.FUNCIONARIO
    dono_m = _membro(db, "dono@a.com", w.space_a)
    assert (dono_m.role, dono_m.status) == (MembershipRole.RESPONSAVEL, MembershipStatus.ATIVO)
    assert db.scalar(select(func.count(ExhibitorMembership.id)).where(
        ExhibitorMembership.space_id == w.space_a.id,
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL)) == 1
    ctx = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context",
                     headers=auth(login(client, "delegado@a.com"))).json()
    assert ctx["role"] == "funcionario"
    assert ctx["permissions"] == sorted([DELEGATION, PUBLICAR])


def test_funcionario_comum_nao_administra(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    # Painel dos Expositores (2026-11-14): quem publica entra no portal,
    # mas sem a delegação não administra a equipe.
    r = portal_login(client, "comum@a.com")
    assert r.status_code == 200, r.text
    r = client.get(f"{team_url(w.space_a)}/team", headers=auth(r.json()["access_token"]))
    assert r.status_code == 403 and r.json()["error"]["code"] == "forbidden"
    app_token = login(client, "comum@a.com")
    r = client.get(f"{team_url(w.space_a)}/team", headers=auth(app_token))
    assert r.status_code == 403  # sessão do app não serve para o portal


def test_sem_autoelevacao_do_delegado(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    eu = _membro(db, "delegado@a.com", w.space_a).id
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    url = team_url(w.space_a)

    def put(mid, perms):
        return client.put(f"{url}/members/{mid}/permissions",
                          json={"permissions": perms}, headers=auth(delegado))

    # O próprio vínculo: nem permissões, nem estado.
    assert put(eu, [DELEGATION, PUBLICAR, ESTATISTICAS]).json()["error"]["code"] == "self_change"
    assert client.post(f"{url}/members/{eu}/reactivate",
                       headers=auth(delegado)).json()["error"]["code"] == "self_change"
    # O acesso principal é intocável.
    assert put(dono_id, []).json()["error"]["code"] == "forbidden"
    assert client.post(f"{url}/members/{dono_id}/suspend",
                       headers=auth(delegado)).json()["error"]["code"] == "forbidden"
    # Não cria outro delegado nem concede o que não tem.
    assert put(comum_id, [DELEGATION]).json()["error"]["code"] == "permission_not_grantable"
    assert put(comum_id, [ESTATISTICAS]).json()["error"]["code"] == "permission_not_grantable"
    for perms in ([DELEGATION], [ESTATISTICAS]):
        r = client.post(f"{url}/invitations", json={"email": "x@a.com", "permissions": perms},
                        headers=auth(delegado))
        assert r.json()["error"]["code"] == "permission_not_grantable", perms
    # Nem convida o próprio e-mail.
    r = client.post(f"{url}/invitations", json={"email": "delegado@a.com", "permissions": []},
                    headers=auth(delegado))
    assert r.json()["error"]["code"] == "self_invitation"
    db.expire_all()
    assert {row.permission for row in db.get(ExhibitorMembership, eu).permission_rows} == {
        DELEGATION, PUBLICAR}


def test_delegado_nao_altera_outro_delegado_nem_seus_convites(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    _, outro_id = staff(client, mailer, dono, w.space_a, "outro@a.com", [DELEGATION])
    url = team_url(w.space_a)
    r = client.post(f"{url}/members/{outro_id}/suspend", headers=auth(delegado))
    assert r.json()["error"]["code"] == "owner_only"
    r = client.put(f"{url}/members/{outro_id}/permissions", json={"permissions": []},
                   headers=auth(delegado))
    assert r.json()["error"]["code"] == "owner_only"
    # Convite de delegado emitido pelo responsável: só ele revoga.
    inv = client.post(f"{url}/invitations",
                      json={"email": "futuro@a.com", "permissions": [DELEGATION]},
                      headers=auth(dono)).json()["invitation_id"]
    r = client.delete(f"{url}/invitations/{inv}", headers=auth(delegado))
    assert r.json()["error"]["code"] == "owner_only"
    assert client.delete(f"{url}/invitations/{inv}", headers=auth(dono)).status_code == 204


def test_revogacao_da_delegacao_encerra_o_portal(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    eu = _membro(db, "delegado@a.com", w.space_a).id
    app_token = login(client, "delegado@a.com")
    r = client.put(f"{team_url(w.space_a)}/members/{eu}/permissions",
                   json={"permissions": [PUBLICAR]}, headers=auth(dono))
    assert r.status_code == 200
    # Sem a delegação, o portal continua (ainda publica), sem a equipe.
    r = client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado))
    assert r.status_code == 403 and r.json()["error"]["code"] == "forbidden"
    # Sem nenhuma permissão, a sessão de portal cai e um novo login é recusado.
    r = client.put(f"{team_url(w.space_a)}/members/{eu}/permissions",
                   json={"permissions": []}, headers=auth(dono))
    assert r.status_code == 200
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado)).status_code == 401
    assert portal_login(client, "delegado@a.com").json()["error"]["code"] == "portal_not_allowed"
    # A sessão pessoal do app continua, só com o que ficou.
    ctx = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(app_token))
    assert ctx.status_code == 200 and ctx.json()["permissions"] == []


@pytest.mark.parametrize("acao", ["suspend", "revoke"])
def test_suspensao_ou_revogacao_do_delegado_encerra_o_portal(client, db, mailer, acao):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    eu = _membro(db, "delegado@a.com", w.space_a).id
    assert client.post(f"{team_url(w.space_a)}/members/{eu}/{acao}",
                       headers=auth(dono)).status_code == 200
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado)).status_code == 401


def test_suspensao_do_espaco_encerra_o_portal_do_delegado(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    access.suspend_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
    db.commit()
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado)).status_code == 401
    assert portal_login(client, "delegado@a.com").json()["error"]["code"] == "portal_not_allowed"


def test_delegado_isolado_entre_empresas(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    dono_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    _, mid_b = staff(client, mailer, dono_b, w.space_b, "f@b.com", [PUBLICAR])
    # Espaço da outra empresa: 404, como se não existisse.
    assert client.get(f"{team_url(w.space_b)}/team", headers=auth(delegado)).status_code == 404
    # Vínculo da outra empresa pela URL da própria: também 404, sem efeito.
    r = client.put(f"{team_url(w.space_a)}/members/{mid_b}/permissions",
                   json={"permissions": []}, headers=auth(delegado))
    assert r.status_code == 404
    db.expire_all()
    assert [p.permission for p in db.get(ExhibitorMembership, mid_b).permission_rows] == [PUBLICAR]


def test_convite_de_delegado_perde_valor_sem_a_delegacao(client, db, mailer):
    """O convite só vale enquanto quem o emitiu ainda pode concedê-lo."""
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    client.post(f"{team_url(w.space_a)}/invitations",
                json={"email": "novo@a.com", "permissions": [PUBLICAR]}, headers=auth(delegado))
    token = mailer.last(MailKind.INVITATION, "novo@a.com").token
    eu = _membro(db, "delegado@a.com", w.space_a).id
    client.put(f"{team_url(w.space_a)}/members/{eu}/permissions",
               json={"permissions": [PUBLICAR]}, headers=auth(dono))
    verified_account(client, mailer, "novo@a.com", "Novo")
    r = accept(client, login(client, "novo@a.com"), token)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    assert _membro(db, "novo@a.com", w.space_a) is None


# ================================================= revogação condicional


def test_revogar_convite_aceito_responde_conflito_sem_contradicao(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    inv_id = db.scalar(select(ExhibitorInvitation.id).where(
        ExhibitorInvitation.email == "comum@a.com"))
    r = client.delete(f"{team_url(w.space_a)}/invitations/{inv_id}", headers=auth(dono))
    assert r.status_code == 409 and r.json()["error"]["code"] == "invitation_closed"
    db.expire_all()
    inv = db.get(ExhibitorInvitation, inv_id)
    assert inv.accepted_at is not None and inv.revoked_at is None


def test_indice_um_convite_pendente_por_espaco_e_email(db):
    """Última defesa no banco: duas linhas pendentes para o mesmo espaço e
    e-mail são recusadas; uma revogada e uma pendente convivem."""
    w = world(db)

    def convite(n: int, **campos) -> ExhibitorInvitation:
        agora = utcnow()
        return ExhibitorInvitation(space_id=w.space_a.id, email="x@a.com",
                                   role=MembershipRole.FUNCIONARIO, token_hash=f"{n:064d}",
                                   created_at=agora, expires_at=agora, **campos)

    db.add(convite(1, revoked_at=utcnow()))
    db.add(convite(2))
    db.commit()
    db.add(convite(3))
    with pytest.raises(IntegrityError):
        db.commit()
    db.rollback()


def test_migracao_0013_fecha_pendentes_duplicados(tmp_path):
    """Num banco com pendentes duplicados (anteriores à correção), a 0013
    mantém só o mais recente de cada espaço e e-mail e cria o índice."""
    url = f"sqlite:///{tmp_path / 'painel.db'}"
    config = _config(url)
    command.upgrade(config, "0012_canal_do_convite")
    engine = create_engine(url)
    with engine.begin() as conn:
        for n, (space, email) in enumerate([(1, "a@x.com"), (1, "a@x.com"), (1, "a@x.com"),
                                            (1, "b@x.com"), (2, "a@x.com")], start=1):
            conn.execute(text(
                "INSERT INTO exhibitor_invitations (id, space_id, email, role, token_hash, "
                "created_at, expires_at) VALUES (:id, :s, :e, 'funcionario', :t, "
                "CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)"), {"id": n, "s": space, "e": email,
                                                           "t": f"{n:064d}"})
    engine.dispose()
    command.upgrade(config, "head")
    engine = create_engine(url)
    with engine.connect() as conn:
        pendentes = conn.execute(text(
            "SELECT id FROM exhibitor_invitations WHERE revoked_at IS NULL ORDER BY id")).scalars().all()
        assert pendentes == [3, 4, 5]
        assert conn.execute(text("SELECT count(*) FROM exhibitor_invitations")).scalar() == 5
    engine.dispose()
    command.downgrade(config, "0012_canal_do_convite")


# ========================================== concorrência (PostgreSQL)


def _ids(db, *emails):
    db.expire_all()
    return [db.scalar(select(AppUser.id).where(AppUser.email == e)) for e in emails]


def _convidar(mid: int, mailer, email: str, perms: list[str]):
    """Escrita da equipe com o ator lido **antes** de esperar a trava (o
    objeto que a rota entregaria)."""
    def f(s):
        actor = s.get(ExhibitorMembership, mid)
        _ = actor.permission_rows, actor.space, actor.user  # carregado antes
        access.invite_staff(s, mailer, actor, email, perms)
    return f


def _status(mid: int, alvo: int, status: MembershipStatus):
    def f(s):
        access.set_staff_status(s, s.get(ExhibitorMembership, mid), alvo, status)
    return f


def _permissoes(mid: int, alvo: int, perms: list[str]):
    def f(s):
        actor = s.get(ExhibitorMembership, mid)
        _ = actor.permission_rows, actor.space
        access.set_staff_permissions(s, actor, alvo, perms)
    return f


def _suspender_espaco(space_id: int, admin_id: int):
    def f(s):
        access.suspend_space(s, s.get(ExhibitorSpace, space_id), s.get(AdminUser, admin_id))
    return f


def _revogar_dono(space_id: int, admin_id: int):
    def f(s):
        access.revoke_owner(s, s.get(ExhibitorSpace, space_id), s.get(AdminUser, admin_id))
    return f


@so_postgres
def test_suspensao_do_espaco_recusa_escrita_que_esperava(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    eu = _membro(db, "delegado@a.com", w.space_a).id
    esperou, r = em_ordem(app, _suspender_espaco(w.space_a.id, w.admin.id),
                           _convidar(eu, mailer, "x@a.com", [PUBLICAR]))
    assert esperou and r == {"erro": "space_unavailable"}
    assert _pendentes(db, w.space_a.id, "x@a.com") == []


@so_postgres
def test_revogacao_do_acesso_principal_recusa_escrita_que_esperava(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    esperou, r = em_ordem(app, _revogar_dono(w.space_a.id, w.admin.id),
                           _convidar(dono_id, mailer, "x@a.com", [PUBLICAR]))
    assert esperou and r == {"erro": "not_found"}
    assert _pendentes(db, w.space_a.id, "x@a.com") == []


@so_postgres
def test_revogacao_do_delegado_confirmada_enquanto_ele_esperava(app, client, db, mailer):
    """A revogação confirma enquanto a requisição anterior do delegado
    espera a trava: ela é recusada com o estado novo."""
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    eu = _membro(db, "delegado@a.com", w.space_a).id
    esperou, r = em_ordem(app, _status(dono_id, eu, MembershipStatus.REVOGADO),
                           _permissoes(eu, comum_id, []))
    assert esperou and r == {"erro": "not_found"}
    db.expire_all()
    assert [p.permission for p in db.get(ExhibitorMembership, comum_id).permission_rows] == [PUBLICAR]


@so_postgres
def test_retirada_da_delegacao_recusa_escrita_que_esperava(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    eu = _membro(db, "delegado@a.com", w.space_a).id
    esperou, r = em_ordem(app, _permissoes(dono_id, eu, [PUBLICAR]),
                           _status(eu, comum_id, MembershipStatus.SUSPENSO))
    assert esperou and r == {"erro": "forbidden"}
    assert _membro(db, "comum@a.com", w.space_a).status == MembershipStatus.ATIVO


@so_postgres
def test_suspensao_do_delegado_recusa_escrita_que_esperava(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    eu = _membro(db, "delegado@a.com", w.space_a).id
    esperou, r = em_ordem(app, _status(dono_id, eu, MembershipStatus.SUSPENSO),
                           _convidar(eu, mailer, "x@a.com", []))
    assert esperou and r == {"erro": "membership_suspended"}
    assert _pendentes(db, w.space_a.id, "x@a.com") == []


def _aceitar(user_id: int, raw: str):
    def f(s):
        access.accept_invitation(s, s.get(AppUser, user_id), raw)
    return f


def _revogar_convite(mid: int, inv_id: int):
    def f(s):
        actor = s.get(ExhibitorMembership, mid)
        _ = actor.permission_rows, actor.space
        access.revoke_invitation(s, actor, inv_id)
    return f


def _convite_pendente(client, db, mailer, dono, w, email="novo@a.com"):
    client.post(f"{team_url(w.space_a)}/invitations",
                json={"email": email, "permissions": [PUBLICAR]}, headers=auth(dono))
    raw = mailer.last(MailKind.INVITATION, email).token
    verified_account(client, mailer, email, "Novo")
    inv_id = db.scalar(select(ExhibitorInvitation.id).where(
        ExhibitorInvitation.email == email).order_by(ExhibitorInvitation.id.desc()))
    return raw, inv_id, _ids(db, email)[0]


@so_postgres
def test_aceite_confirmado_antes_da_revogacao(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    raw, inv_id, uid = _convite_pendente(client, db, mailer, dono, w)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    esperou, r = em_ordem(app, _aceitar(uid, raw), _revogar_convite(dono_id, inv_id))
    assert esperou and r == {"erro": "invitation_closed"}
    db.expire_all()
    inv = db.get(ExhibitorInvitation, inv_id)
    assert inv.accepted_at is not None and inv.revoked_at is None
    assert _membro(db, "novo@a.com", w.space_a).status == MembershipStatus.ATIVO


@so_postgres
def test_revogacao_confirmada_antes_do_aceite(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    raw, inv_id, uid = _convite_pendente(client, db, mailer, dono, w)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    esperou, r = em_ordem(app, _revogar_convite(dono_id, inv_id), _aceitar(uid, raw))
    assert esperou and r == {"erro": "invalid_invitation"}
    db.expire_all()
    inv = db.get(ExhibitorInvitation, inv_id)
    assert inv.revoked_at is not None and inv.accepted_at is None
    assert _membro(db, "novo@a.com", w.space_a) is None


@so_postgres
@pytest.mark.parametrize(
    ("ordem", "perms_dono", "resultado", "fica"),
    [
        # Substituição legítima, nas duas ordens: o delegado pode conceder
        # tudo o que o convite do dono concede.
        ("dono_primeiro", [PUBLICAR], {"ok": True}, []),
        ("delegado_primeiro", [PUBLICAR], {"ok": True}, [PUBLICAR]),
        # Substituição protegida: o convite do dono concede o que o delegado
        # não tem; a segunda emissão (do delegado) espera e é recusada, e o
        # convite do dono fica.
        ("dono_primeiro", [PUBLICAR, ESTATISTICAS], {"erro": "owner_only"},
         sorted([PUBLICAR, ESTATISTICAS])),
    ],
)
def test_emissoes_simultaneas_sem_vinculo_do_destinatario(
    app, client, db, mailer, ordem, perms_dono, resultado, fica
):
    """Destinatário sem conta e sem vínculo, permissões diferentes: a segunda
    emissão espera a primeira (bloqueada por ela) e decide sobre o convite
    que ela deixou. Fica sempre um único pendente."""
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    dono_id = _membro(db, "dono@a.com", w.space_a).id
    eu = _membro(db, "delegado@a.com", w.space_a).id
    a = _convidar(dono_id, mailer, "sem.conta@a.com", perms_dono)
    b = _convidar(eu, mailer, "sem.conta@a.com", [])
    primeiro, segundo = (a, b) if ordem == "dono_primeiro" else (b, a)
    esperou, r = em_ordem(app, primeiro, segundo)
    assert esperou and r == resultado
    pend = _pendentes(db, w.space_a.id, "sem.conta@a.com")
    assert len(pend) == 1
    assert sorted(p.permission for p in pend[0].permission_rows) == fica


@so_postgres
def test_indice_recusa_emissao_que_escapa_da_trava(app, db):
    """Sem o serviço (inserção direta, sem a trava do espaço): o índice faz
    a segunda esperar a primeira e recusá-la depois do commit dela."""
    w = world(db)

    def inserir(n: int):
        def f(s):
            agora = utcnow()
            s.add(ExhibitorInvitation(space_id=w.space_a.id, email="x@a.com",
                                      role=MembershipRole.FUNCIONARIO, token_hash=f"{n:064d}",
                                      created_at=agora, expires_at=agora))
            s.flush()
        return f

    esperou, r = em_ordem(app, inserir(1), inserir(2))
    assert esperou and r == {"erro": "IntegrityError"}
    assert len(_pendentes(db, w.space_a.id, "x@a.com")) == 1


def test_esquema_tem_o_indice(app):
    from sqlalchemy import inspect

    indices = {i["name"]: i for i in inspect(app.state.engine).get_indexes("exhibitor_invitations")}
    assert indices["uq_convite_pendente"]["unique"]


# ============================== segunda auditoria: B. contorno por convites


def test_delegado_nao_substitui_convite_de_delegacao(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    url = team_url(w.space_a)
    protegido = client.post(f"{url}/invitations",
                            json={"email": "futuro@a.com", "permissions": [DELEGATION]},
                            headers=auth(dono)).json()["invitation_id"]
    for perms in ([PUBLICAR], []):
        r = client.post(f"{url}/invitations", json={"email": "futuro@a.com", "permissions": perms},
                        headers=auth(delegado))
        assert r.status_code == 403 and r.json()["error"]["code"] == "owner_only", perms
    pend = _pendentes(db, w.space_a.id, "futuro@a.com")
    assert [p.id for p in pend] == [protegido]
    assert [row.permission for row in pend[0].permission_rows] == [DELEGATION]
    # O responsável substitui legitimamente.
    r = client.post(f"{url}/invitations", json={"email": "futuro@a.com", "permissions": [PUBLICAR]},
                    headers=auth(dono))
    assert r.status_code == 201
    assert [p.id for p in _pendentes(db, w.space_a.id, "futuro@a.com")] == [r.json()["invitation_id"]]


def test_delegado_nao_reconvida_outro_delegado(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    _, outro_id = staff(client, mailer, dono, w.space_a, "outro@a.com", [DELEGATION, PUBLICAR])
    portal_outro = portal_login(client, "outro@a.com").json()["access_token"]
    r = client.post(f"{team_url(w.space_a)}/invitations",
                    json={"email": "outro@a.com", "permissions": [PUBLICAR]}, headers=auth(delegado))
    assert r.status_code == 403 and r.json()["error"]["code"] == "owner_only"
    assert _pendentes(db, w.space_a.id, "outro@a.com") == []
    db.expire_all()
    assert {p.permission for p in db.get(ExhibitorMembership, outro_id).permission_rows} == {
        DELEGATION, PUBLICAR}
    # A sessão de portal do outro delegado continua valendo.
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(portal_outro)).status_code == 200


def test_delegado_nao_fecha_convite_de_delegacao_alterando_o_vinculo(client, db, mailer):
    """Alterar o vínculo fecha os convites pendentes do funcionário: o
    delegado não usa isso para invalidar a promoção emitida pelo responsável."""
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    url = team_url(w.space_a)
    promocao = client.post(f"{url}/invitations",
                           json={"email": "comum@a.com", "permissions": [DELEGATION, PUBLICAR]},
                           headers=auth(dono)).json()["invitation_id"]
    for chamada in (
        lambda: client.put(f"{url}/members/{comum_id}/permissions", json={"permissions": []},
                           headers=auth(delegado)),
        lambda: client.post(f"{url}/members/{comum_id}/suspend", headers=auth(delegado)),
    ):
        r = chamada()
        assert r.status_code == 403 and r.json()["error"]["code"] == "owner_only"
    assert [p.id for p in _pendentes(db, w.space_a.id, "comum@a.com")] == [promocao]
    m = _membro(db, "comum@a.com", w.space_a)
    assert m.status == MembershipStatus.ATIVO and [p.permission for p in m.permission_rows] == [PUBLICAR]


def test_equipe_nao_substitui_convite_de_acesso_principal(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    # Convite de acesso principal pendente noutro espaço não interfere; no
    # mesmo espaço, a emissão da equipe não o substitui.
    agora = utcnow()
    db.add(ExhibitorInvitation(space_id=w.space_a.id, email="pendente@a.com",
                               role=MembershipRole.RESPONSAVEL, token_hash="f" * 64,
                               created_at=agora, expires_at=agora + timedelta(days=1),
                               issued_by_admin_id=w.admin.id))
    db.commit()
    for token in (dono, delegado):
        r = client.post(f"{team_url(w.space_a)}/invitations",
                        json={"email": "pendente@a.com", "permissions": []}, headers=auth(token))
        assert r.status_code == 409 and r.json()["error"]["code"] == "owner_invitation_pending"
    assert [p.role for p in _pendentes(db, w.space_a.id, "pendente@a.com")] == [MembershipRole.RESPONSAVEL]


def test_reconvite_legitimo_do_responsavel_retira_a_delegacao_e_o_portal(client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    app_token = login(client, "delegado@a.com")
    r = client.post(f"{team_url(w.space_a)}/invitations",
                    json={"email": "delegado@a.com", "permissions": [PUBLICAR]}, headers=auth(dono))
    assert r.status_code == 201
    raw = mailer.last(MailKind.INVITATION, "delegado@a.com").token
    assert accept(client, app_token, raw).status_code == 200
    m = _membro(db, "delegado@a.com", w.space_a)
    assert m.role == MembershipRole.FUNCIONARIO and [p.permission for p in m.permission_rows] == [PUBLICAR]
    # O ex-delegado perde a equipe; o portal continua só porque ainda publica
    # (Painel dos Expositores). A sessão pessoal do app continua.
    r = client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado))
    assert r.status_code == 403 and r.json()["error"]["code"] == "forbidden"
    ctx = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(app_token))
    assert ctx.status_code == 200 and ctx.json()["permissions"] == [PUBLICAR]


def test_aceite_recusa_convite_de_delegado_que_redefiniria_outro_delegado(client, db, mailer):
    """Defesa no aceite: mesmo que um convite assim exista (aqui gravado
    direto no banco, porque a emissão já o recusa), o aceite não deixa um
    delegado redefinir outro delegado."""
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    _, outro_id = staff(client, mailer, dono, w.space_a, "outro@a.com", [DELEGATION])
    emissor = db.scalar(select(AppUser.id).where(AppUser.email == "delegado@a.com"))
    raw = "convite-forjado-de-teste"
    agora = utcnow()
    db.add(ExhibitorInvitation(space_id=w.space_a.id, email="outro@a.com",
                               role=MembershipRole.FUNCIONARIO, token_hash=secret_hash(raw),
                               created_at=agora, expires_at=agora + timedelta(days=1),
                               issued_by_user_id=emissor))
    db.commit()
    r = accept(client, login(client, "outro@a.com"), raw)
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_invitation"
    db.expire_all()
    assert [p.permission for p in db.get(ExhibitorMembership, outro_id).permission_rows] == [DELEGATION]


def test_guarda_recusa_trava_de_conta_fora_de_ordem(db):
    a = AppUser(email="a@ordem.test", name="A", password_hash="h")
    b = AppUser(email="b@ordem.test", name="B", password_hash="h")
    db.add_all([a, b])
    db.commit()
    identity.lock_accounts(db, [b.id, a.id])  # juntas: sempre em ordem
    db.rollback()
    identity.lock_account(db, b.id)
    with pytest.raises(identity.AccountLockOrderError):
        identity.lock_account(db, a.id)
    identity.lock_account(db, b.id)  # retravar a mesma não é inversão
    db.rollback()
    identity.lock_account(db, a.id)  # transação nova: nada herdado
    db.rollback()


# =================== segunda auditoria: A. desativação × escrita (PostgreSQL)


def _desativar(user_id: int):
    def f(s):
        identity.deactivate_user(s, s.get(AppUser, user_id))
    return f


def _eventos(db, mid: int) -> list[str]:
    db.expire_all()
    return [e.kind.value for e in db.scalars(select(MembershipEvent).where(
        MembershipEvent.membership_id == mid).order_by(MembershipEvent.id))]


@so_postgres
def test_desativacao_do_ator_confirmada_antes_recusa_a_escrita(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    eu = _membro(db, "delegado@a.com", w.space_a).id
    (uid,) = _ids(db, "delegado@a.com")
    antes = _eventos(db, comum_id)
    esperou, r = em_ordem(app, _desativar(uid), _permissoes(eu, comum_id, []))
    assert esperou and r == {"erro": "not_authenticated"}
    db.expire_all()
    assert [p.permission for p in db.get(ExhibitorMembership, comum_id).permission_rows] == [PUBLICAR]
    assert _eventos(db, comum_id) == antes
    assert db.get(AppUser, uid).is_active is False
    assert db.scalar(select(func.count(UserSession.id)).where(
        UserSession.user_id == uid, UserSession.revoked_at.is_(None))) == 0


@so_postgres
def test_escrita_confirmada_antes_e_a_desativacao_espera(app, client, db, mailer):
    w, dono, delegado, comum_id = _equipe(client, db, mailer)
    eu = _membro(db, "delegado@a.com", w.space_a).id
    (uid,) = _ids(db, "delegado@a.com")
    antes = _eventos(db, comum_id)
    esperou, r = em_ordem(app, _permissoes(eu, comum_id, []), _desativar(uid))
    assert esperou and r == {"ok": True}
    db.expire_all()
    assert db.get(ExhibitorMembership, comum_id).permission_rows == []
    assert _eventos(db, comum_id) == antes + [MembershipEventKind.PERMISSOES.value]
    assert db.get(AppUser, uid).is_active is False
    assert db.scalar(select(func.count(UserSession.id)).where(
        UserSession.user_id == uid, UserSession.revoked_at.is_(None))) == 0
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(delegado)).status_code == 401


# ============ segunda auditoria: C. delegações cruzadas entre empresas


def _cruzado(client, db, mailer):
    """Ana é o acesso principal de A e delegada em B; Bruno, o de B e
    delegado em A. Devolve os vínculos e os tokens de portal."""
    w = world(db)
    ana = owner_with_portal(client, db, mailer, w, w.space_a, "ana@x.com")
    bruno = owner_with_portal(client, db, mailer, w, w.space_b, "bruno@y.com")
    for dono, space, email in ((bruno, w.space_b, "ana@x.com"), (ana, w.space_a, "bruno@y.com")):
        r = client.post(f"{team_url(space)}/invitations",
                        json={"email": email, "permissions": [DELEGATION]}, headers=auth(dono))
        assert r.status_code == 201, r.text
        aceite = accept(client, login(client, email), mailer.last(MailKind.INVITATION, email).token)
        assert aceite.status_code == 200, aceite.text
    m = {(e, s.id): _membro(db, e, s).id for e in ("ana@x.com", "bruno@y.com")
         for s in (w.space_a, w.space_b)}
    return w, ana, bruno, m


def _retirar_com_ultimo_uso(token: str, actor_mid: int, target_mid: int):
    """Como a requisição HTTP: resolve a sessão (último uso pendente), retira
    a delegação e registra o último uso no fim, antes do commit."""
    def f(s):
        assert identity.resolve_session(s, token) is not None
        actor = s.get(ExhibitorMembership, actor_mid)
        _ = actor.permission_rows, actor.space
        access.set_staff_permissions(s, actor, target_mid, [])
        identity.touch_sessions(s)
    return f


def test_delegacoes_cruzadas_por_http_respostas_coerentes(client, db, mailer):
    w, ana, bruno, m = _cruzado(client, db, mailer)
    r1 = client.put(f"{team_url(w.space_a)}/members/{m[('bruno@y.com', w.space_a.id)]}/permissions",
                    json={"permissions": []}, headers=auth(ana))
    r2 = client.put(f"{team_url(w.space_b)}/members/{m[('ana@x.com', w.space_b.id)]}/permissions",
                    json={"permissions": []}, headers=auth(bruno))
    assert (r1.status_code, r2.status_code) == (200, 200)
    # Cada um continua acesso principal do próprio espaço (portal vale), sem
    # administrar o outro.
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(ana)).status_code == 200
    assert client.get(f"{team_url(w.space_b)}/team", headers=auth(ana)).status_code == 403
    assert client.get(f"{team_url(w.space_b)}/team", headers=auth(bruno)).status_code == 200
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(bruno)).status_code == 403


@so_postgres
@pytest.mark.parametrize("ordem", ["ana_primeiro", "bruno_primeiro"])
def test_delegacoes_cruzadas_sem_ciclo_de_espera(app, client, db, mailer, ordem):
    """O cenário do ciclo: cada transação retira a delegação do outro (e
    trava a conta dele) e, no fim, registra o último uso da própria sessão
    (a própria conta). Com as contas travadas juntas e em ordem, a segunda
    transação fica bloqueada pela primeira, sem ciclo; as duas confirmam."""
    w, ana, bruno, m = _cruzado(client, db, mailer)
    db.execute(update(UserSession).values(last_used_at=None))
    db.commit()
    t_ana = _retirar_com_ultimo_uso(ana, m[("ana@x.com", w.space_a.id)], m[("bruno@y.com", w.space_a.id)])
    t_bruno = _retirar_com_ultimo_uso(bruno, m[("bruno@y.com", w.space_b.id)], m[("ana@x.com", w.space_b.id)])
    primeiro, segundo = (t_ana, t_bruno) if ordem == "ana_primeiro" else (t_bruno, t_ana)
    esperou, r = em_ordem(app, primeiro, segundo)
    assert esperou, "a segunda transação deveria esperar a primeira (contas)"
    assert r == {"ok": True}
    db.expire_all()
    assert db.get(ExhibitorMembership, m[("bruno@y.com", w.space_a.id)]).permission_rows == []
    assert db.get(ExhibitorMembership, m[("ana@x.com", w.space_b.id)]).permission_rows == []
    for email, space in (("ana@x.com", w.space_a), ("bruno@y.com", w.space_b)):
        dono = _membro(db, email, space)
        assert (dono.role, dono.status) == (MembershipRole.RESPONSAVEL, MembershipStatus.ATIVO)
    assert db.scalar(select(func.count(UserSession.id)).where(
        UserSession.last_used_at.is_not(None))) == 2
    # Portais: cada um continua no próprio espaço (acesso principal).
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(ana)).status_code == 200
    assert client.get(f"{team_url(w.space_b)}/team", headers=auth(bruno)).status_code == 200


# ================== migração 0013 no PostgreSQL descartável


@so_postgres
def test_migracao_0013_no_postgresql(app):
    """Duplicados com o mesmo instante: só o id (único) decide o mais
    recente; nada é apagado; o índice único parcial existe e recusa um
    segundo pendente."""
    from sqlalchemy import inspect
    from sqlalchemy.orm import Session as OrmSession

    from app.models import Base, Edition

    url = TEST_DATABASE_URL
    engine = create_engine(url)
    Base.metadata.drop_all(engine)
    with engine.begin() as conn:
        conn.execute(text("DROP TABLE IF EXISTS exhibitor_imports"))
        conn.execute(text("DROP TABLE IF EXISTS alembic_version"))
    config = _config(url)
    command.upgrade(config, "0012_canal_do_convite")
    with OrmSession(engine) as s:
        ed = Edition(slug="mig-0013", name="Migração")
        s.add(ed)
        s.flush()
        espacos = []
        for n in (1, 2):
            esp = ExhibitorSpace(public_id=f"{n:032d}", edition_id=ed.id, display_name=f"E{n}")
            s.add(esp)
            s.flush()
            espacos.append(esp.id)
        s.commit()
    with engine.begin() as conn:
        for n, (space, email, aceito) in enumerate([
            (espacos[0], "a@x.com", False), (espacos[0], "a@x.com", False),
            (espacos[0], "a@x.com", False), (espacos[0], "a@x.com", True),
            (espacos[0], "b@x.com", False), (espacos[1], "a@x.com", False),
        ], start=1):
            conn.execute(text(
                "INSERT INTO exhibitor_invitations (id, space_id, email, role, token_hash, "
                "created_at, expires_at, accepted_at) VALUES (:id, :s, :e, 'funcionario', :t, "
                "TIMESTAMPTZ '2026-11-01 10:00:00+00', TIMESTAMPTZ '2026-11-08 10:00:00+00', "
                ":ac)"), {"id": n, "s": space, "e": email, "t": f"{n:064d}",
                          "ac": "2026-11-02 10:00:00+00" if aceito else None})
    command.upgrade(config, "head")
    with engine.connect() as conn:
        linhas = conn.execute(text(
            "SELECT id, revoked_at IS NOT NULL, accepted_at IS NOT NULL "
            "FROM exhibitor_invitations ORDER BY id")).all()
    assert [tuple(r) for r in linhas] == [
        (1, True, False), (2, True, False), (3, False, False),  # o mais recente fica
        (4, False, True),  # o aceito não é tocado
        (5, False, False), (6, False, False),  # sem duplicado: intactos
    ]
    indice = {i["name"]: i for i in inspect(engine).get_indexes("exhibitor_invitations")}
    assert indice["uq_convite_pendente"]["unique"]
    with pytest.raises(IntegrityError), engine.begin() as conn:
        conn.execute(text(
            "INSERT INTO exhibitor_invitations (id, space_id, email, role, token_hash, "
            "created_at, expires_at) VALUES (7, :s, 'a@x.com', 'funcionario', :t, "
            "now(), now())"), {"s": espacos[0], "t": f"{7:064d}"})
    command.downgrade(config, "base")
    engine.dispose()
