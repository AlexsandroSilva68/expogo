"""Espaços dos expositores (F6.1): identidade estável entre revisões,
convites, sessão única no portal, gestão da equipe e autorização
(isolamento entre empresas, suspensões, autoelevação)."""

from __future__ import annotations

import pytest
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app import editions
from app import exhibitor_access as access
from app.access_errors import AccessError
from app.authz import Principal, exhibitor_context
from app.exhibitor_access import Permission
from app.mailer import MailKind
from app.models import (
    RevisionStatus,
    AppUser,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpaceLink,
    MembershipRole,
    MembershipStatus,
    SessionPurpose,
    UserSession,
)
from app.revision_data import copy_revision_data

from .identity_support import (
    API,
    accept,
    auth,
    expire,
    invite_owner,
    linked_space,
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


# ================================================== identidade estável


def test_associacao_copiada_para_o_expositor_correspondente(db):
    """Nova revisão da mesma edição: cada espaço fica com a cópia do
    **seu** cadastro, mesmo com nomes iguais e ordem diferente."""
    w = world(db)
    rev1 = w.edition.revisions[0]
    # Homônimo do A, sem associação: não pode receber o vínculo do A.
    homonimo = Exhibitor(revision_id=rev1.id, name="EMPRESA A", external_code="EXP900")
    db.add(homonimo)
    db.flush()
    # Fase 7: a revisão nova parte sempre da publicada.
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.flush()
    rev2 = EditionRevision(edition_id=w.edition.id, package_version=2,
                           source_revision_id=rev1.id)
    db.add(rev2)
    db.flush()
    db.refresh(rev1)
    copy_revision_data(db, rev1, rev2)
    db.commit()

    copia_a = access.linked_exhibitor(db, w.space_a, rev2)
    copia_b = access.linked_exhibitor(db, w.space_b, rev2)
    assert copia_a.id not in (w.exhibitor_a.id, homonimo.id)
    assert (copia_a.revision_id, copia_a.external_code) == (rev2.id, "EXP001")
    assert (copia_b.revision_id, copia_b.external_code) == (rev2.id, "EXP002")
    copia_homonimo = db.scalar(
        select(Exhibitor).where(Exhibitor.revision_id == rev2.id,
                                Exhibitor.external_code == "EXP900")
    )
    assert db.scalar(
        select(ExhibitorSpaceLink).where(ExhibitorSpaceLink.exhibitor_id == copia_homonimo.id)
    ) is None
    # Origem intocada, e a cópia aponta para a associação de origem.
    assert access.linked_exhibitor(db, w.space_a, rev1).id == w.exhibitor_a.id
    link2 = db.scalar(select(ExhibitorSpaceLink).where(
        ExhibitorSpaceLink.revision_id == rev2.id,
        ExhibitorSpaceLink.space_id == w.space_a.id))
    origem = db.get(ExhibitorSpaceLink, link2.copied_from_id)
    assert (origem.revision_id, origem.exhibitor_id) == (rev1.id, w.exhibitor_a.id)


def test_cadastro_sem_codigo_tambem_e_copiado_pela_correspondencia(db):
    """A correspondência é a da cópia, não o código nem o nome."""
    w = world(db)
    rev1 = w.edition.revisions[0]
    sem_codigo = Exhibitor(revision_id=rev1.id, name="EMPRESA A")
    db.add(sem_codigo)
    db.flush()
    space_c = access.create_space(db, w.edition, "Empresa C", w.admin)
    access.link_exhibitor(db, space_c, sem_codigo, w.admin)
    # Fase 7: a revisão nova parte sempre da publicada.
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.flush()
    rev2 = EditionRevision(edition_id=w.edition.id, package_version=2)
    db.add(rev2)
    db.flush()
    db.refresh(rev1)
    copy_revision_data(db, rev1, rev2)
    copia = access.linked_exhibitor(db, space_c, rev2)
    assert copia.external_code is None and copia.revision_id == rev2.id
    assert copia.id != access.linked_exhibitor(db, w.space_a, rev2).id


def test_falha_na_correspondencia_desfaz_a_copia_inteira(db):
    w = world(db)
    rev1 = w.edition.revisions[0]
    # Fase 7: a revisão nova parte sempre da publicada.
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.flush()
    rev2 = EditionRevision(edition_id=w.edition.id, package_version=2)
    db.add(rev2)
    db.flush()
    with pytest.raises(RuntimeError):
        access.copy_space_links(db, rev1, rev2, {w.exhibitor_a.id: w.exhibitor_a.id})


def test_duplicar_edicao_nao_leva_vinculos_para_outra_edicao(db):
    w = world(db)
    nova = editions.duplicate_edition(db, w.edition, slug="abcasa-2027",
                                      name="ABCasa 2027", created_by=w.admin)
    db.commit()
    rev_nova = nova.revisions[0]
    assert db.scalar(select(func.count(Exhibitor.id)).where(
        Exhibitor.revision_id == rev_nova.id)) == 2
    assert db.scalar(select(func.count(ExhibitorSpaceLink.id)).where(
        ExhibitorSpaceLink.revision_id == rev_nova.id)) == 0


def test_associacao_controlada_pelo_administrador(db):
    w = world(db)
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    de_outra = Exhibitor(revision_id=outra.revisions[0].id, name="EMPRESA A")
    db.add(de_outra)
    db.flush()
    with pytest.raises(AccessError) as e:
        access.link_exhibitor(db, w.space_a, de_outra, w.admin)
    assert e.value.code == "edition_mismatch"
    with pytest.raises(AccessError) as e:
        access.link_exhibitor(db, w.space_b, w.exhibitor_a, w.admin)
    assert e.value.code == "exhibitor_already_linked"
    novo = Exhibitor(revision_id=w.edition.revisions[0].id, name="Outro")
    db.add(novo)
    db.flush()
    with pytest.raises(AccessError) as e:
        access.link_exhibitor(db, w.space_a, novo, w.admin)
    assert e.value.code == "space_already_linked"


def test_unicidade_no_banco(db):
    w = world(db)
    db.add(ExhibitorSpaceLink(space_id=w.space_b.id, revision_id=w.edition.revisions[0].id,
                              exhibitor_id=w.exhibitor_a.id))
    with pytest.raises(IntegrityError):
        db.flush()
    db.rollback()


# ======================================================== convites


def test_convite_do_responsavel_valido(client, db, mailer):
    w = world(db)
    token = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    ctx = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token))
    assert ctx.status_code == 200
    assert ctx.json()["role"] == "responsavel"
    assert set(ctx.json()["permissions"]) == {p.value for p in Permission}
    inv = db.scalar(select(ExhibitorInvitation))
    assert inv.issued_by_admin_id == w.admin.id and inv.accepted_at is not None


def test_convite_expirado_revogado_e_ja_usado(client, db, mailer):
    w = world(db)
    verified_account(client, mailer, "dono@a.com")
    t = login(client, "dono@a.com")
    convite = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    expire(db, ExhibitorInvitation)
    assert accept(client, t, convite).json()["error"]["code"] == "invalid_invitation"

    convite = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    db.query(ExhibitorInvitation).filter(ExhibitorInvitation.accepted_at.is_(None),
                                         ExhibitorInvitation.revoked_at.is_(None)).update(
        {"revoked_at": access.utcnow()})
    db.commit()
    assert accept(client, t, convite).status_code == 400

    convite = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    assert accept(client, t, convite).status_code == 200
    assert accept(client, t, convite).status_code == 400  # já usado


def test_convite_aceito_pela_conta_errada(client, db, mailer):
    w = world(db)
    convite = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    verified_account(client, mailer, "intruso@x.com")
    t = login(client, "intruso@x.com")
    r = accept(client, t, convite)
    assert r.status_code == 403
    assert r.json()["error"]["code"] == "invitation_for_other_account"
    # O convite continua valendo para a destinatária.
    verified_account(client, mailer, "dono@a.com")
    assert accept(client, login(client, "dono@a.com"), convite).status_code == 200


def test_novo_convite_invalida_o_anterior(client, db, mailer):
    w = world(db)
    primeiro = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    segundo = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    verified_account(client, mailer, "dono@a.com")
    t = login(client, "dono@a.com")
    assert accept(client, t, primeiro).status_code == 400
    assert accept(client, t, segundo).status_code == 200


def test_um_unico_acesso_principal_por_expositor(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    with pytest.raises(AccessError) as e:
        access.invite_owner(db, mailer, w.space_a, "outro@a.com", w.admin)
    assert e.value.code == "owner_exists"
    # No banco: um segundo responsável ativo viola o índice parcial.
    verified_account(client, mailer, "outro@a.com")
    outro = db.scalar(select(AppUser).where(AppUser.email == "outro@a.com"))
    db.add(ExhibitorMembership(user_id=outro.id, space_id=w.space_a.id,
                               role=MembershipRole.RESPONSAVEL))
    with pytest.raises(IntegrityError):
        db.flush()
    db.rollback()


def test_troca_do_acesso_principal_pelo_administrador(client, db, mailer):
    w = world(db)
    antigo = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    access.revoke_owner(db, w.space_a, w.admin)
    db.commit()
    # A sessão de portal do acesso revogado cai.
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(antigo)).status_code == 401
    novo = owner_with_portal(client, db, mailer, w, w.space_a, "novo@a.com")
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(novo)).status_code == 200


def test_convite_de_funcionario_nao_concede_privilegios_indevidos(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    # F6.2/E5 (administração delegada): o responsável pode conceder a um
    # funcionário qualquer permissão existente, inclusive a delegação. Os
    # limites do delegado ficam em tests/test_e5_auditoria.py.
    for permissoes in (["equipe.gerir"], ["estatisticas.ver"], ["publicacoes.gerir"]):
        r = client.post(f"{team_url(w.space_a)}/invitations",
                        json={"email": "f@a.com", "permissions": permissoes},
                        headers=auth(portal))
        assert r.status_code == 201, permissoes
    r = client.post(f"{team_url(w.space_a)}/invitations",
                    json={"email": "f@a.com", "permissions": ["admin.total"]},
                    headers=auth(portal))
    assert r.json()["error"]["code"] == "unknown_permission"
    # Campo de papel enviado pelo cliente é recusado.
    r = client.post(f"{team_url(w.space_a)}/invitations",
                    json={"email": "f@a.com", "permissions": [], "role": "responsavel"},
                    headers=auth(portal))
    assert r.status_code == 422
    # Só as três emissões válidas: todas de funcionário (nenhuma de acesso
    # principal), e cada uma substituiu a anterior do mesmo e-mail.
    assert db.scalar(select(func.count(ExhibitorInvitation.id)).where(
        ExhibitorInvitation.email == "f@a.com")) == 3
    assert db.scalar(select(func.count(ExhibitorInvitation.id)).where(
        ExhibitorInvitation.email == "f@a.com",
        ExhibitorInvitation.role != MembershipRole.FUNCIONARIO)) == 0
    assert db.scalar(select(func.count(ExhibitorInvitation.id)).where(
        ExhibitorInvitation.email == "f@a.com",
        ExhibitorInvitation.revoked_at.is_(None))) == 1


def test_funcionario_aceita_e_usuario_existente_ganha_vinculo_adicional(client, db, mailer):
    """Uma conta pessoal com vínculos em dois expositores, independentes."""
    w = world(db)
    portal_a = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    portal_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    token, _ = staff(client, mailer, portal_a, w.space_a, "f@x.com", [PUBLICAR])
    r = client.post(f"{team_url(w.space_b)}/invitations",
                    json={"email": "f@x.com", "permissions": []}, headers=auth(portal_b))
    assert r.status_code == 201
    assert accept(client, token, mailer.last(MailKind.INVITATION, "f@x.com").token).status_code == 200
    vinculos = client.get(f"{API}/me/exhibitors", headers=auth(token)).json()["exhibitors"]
    por_espaco = {v["space_id"]: v for v in vinculos}
    assert por_espaco[w.space_a.public_id]["permissions"] == [PUBLICAR]
    assert por_espaco[w.space_b.public_id]["permissions"] == []
    # Seleção explícita: o contexto devolvido é o do expositor pedido.
    ctx_a = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token)).json()
    ctx_b = client.get(f"{API}/exhibitors/{w.space_b.public_id}/context", headers=auth(token)).json()
    assert (ctx_a["exhibitor_name"], ctx_a["permissions"]) == ("Empresa A", [PUBLICAR])
    assert (ctx_b["exhibitor_name"], ctx_b["permissions"]) == ("Empresa B", [])


# ================================================== sessão do portal


def test_portal_so_para_quem_tem_permissao(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    # Painel dos Expositores (2026-11-14): o funcionário com alguma
    # permissão entra; sem nenhuma, não.
    staff(client, mailer, portal, w.space_a, "f@a.com", [PUBLICAR])
    assert portal_login(client, "f@a.com").status_code == 200
    staff(client, mailer, portal, w.space_a, "zero@a.com", [])
    r = portal_login(client, "zero@a.com")
    assert r.status_code == 403
    assert r.json()["error"]["code"] == "portal_not_allowed"
    verified_account(client, mailer, "comprador@x.com")
    assert portal_login(client, "comprador@x.com").status_code == 403


def test_novo_login_no_portal_revoga_o_anterior_sem_afetar_o_app(client, db, mailer):
    w = world(db)
    primeiro = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    app_token = login(client, "dono@a.com")
    segundo = portal_login(client, "dono@a.com").json()["access_token"]
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(primeiro)).status_code == 401
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(segundo)).status_code == 200
    assert client.get(f"{API}/me", headers=auth(app_token)).status_code == 200
    db.expire_all()
    ativas = db.scalars(select(UserSession).where(
        UserSession.purpose == SessionPurpose.PORTAL, UserSession.revoked_at.is_(None))).all()
    assert len(ativas) == 1
    revogada = db.scalar(select(UserSession).where(UserSession.revoked_reason == "nova_sessao_portal"))
    assert revogada is not None


def test_varias_sessoes_do_app_continuam_permitidas(client, db, mailer):
    verified_account(client, mailer, "c@x.com")
    tokens = [login(client, "c@x.com") for _ in range(3)]
    for t in tokens:
        assert client.get(f"{API}/me", headers=auth(t)).status_code == 200


def test_finalidade_da_sessao(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    app_token = login(client, "dono@a.com")
    # Sessão do app não gere a equipe; a do portal não é renovada pelo app.
    r = client.get(f"{team_url(w.space_a)}/team", headers=auth(app_token))
    assert r.status_code == 403 and r.json()["error"]["code"] == "wrong_session_purpose"
    portal = portal_login(client, "dono@a.com").json()["access_token"]
    assert client.post(f"{API}/auth/session/refresh", headers=auth(portal)).status_code == 403


def test_indice_impede_duas_sessoes_de_portal_ativas(client, db, mailer):
    verified_account(client, mailer, "c@x.com")
    user = db.scalar(select(AppUser))
    db.add_all([
        UserSession(user_id=user.id, purpose=SessionPurpose.PORTAL, token_hash="a" * 64,
                    expires_at=access.utcnow()),
        UserSession(user_id=user.id, purpose=SessionPurpose.PORTAL, token_hash="b" * 64,
                    expires_at=access.utcnow()),
    ])
    with pytest.raises(IntegrityError):
        db.flush()
    db.rollback()


# ================================================== autorização


def test_comprador_sem_vinculo_nao_acessa_expositor(client, db, mailer):
    w = world(db)
    verified_account(client, mailer, "c@x.com")
    t = login(client, "c@x.com")
    for space in (w.space_a, w.space_b):
        r = client.get(f"{API}/exhibitors/{space.public_id}/context", headers=auth(t))
        assert r.status_code == 404
    assert client.get(f"{API}/exhibitors/inexistente/context", headers=auth(t)).status_code == 404
    assert client.get(f"{API}/me/exhibitors", headers=auth(t)).json() == {"joined": [], "exhibitors": []}


def test_funcionario_nao_gere_a_equipe(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, mid = staff(client, mailer, portal, w.space_a, "f@a.com", [PUBLICAR])
    for method, path, body in [
        ("get", "/team", None),
        ("post", "/invitations", {"email": "x@a.com", "permissions": []}),
        ("put", f"/members/{mid}/permissions", {"permissions": [PUBLICAR]}),
        ("post", f"/members/{mid}/suspend", None),
    ]:
        r = client.request(method, f"{team_url(w.space_a)}{path}", json=body, headers=auth(token))
        assert r.status_code == 403, path  # sessão do app: nem chega ao portal


def test_funcionario_sem_permissao_de_publicar(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    staff(client, mailer, portal, w.space_a, "sem@a.com", [])
    staff(client, mailer, portal, w.space_a, "com@a.com", [PUBLICAR])
    db.expire_all()

    def pode_publicar(email: str) -> bool:
        user = db.scalar(select(AppUser).where(AppUser.email == email))
        sess = db.scalar(select(UserSession).where(UserSession.user_id == user.id))
        try:
            exhibitor_context(db, Principal(user, sess), w.space_a.public_id, permission=PUBLICAR)
            return True
        except AccessError as e:
            assert e.status == 403
            return False

    assert not pode_publicar("sem@a.com")
    assert pode_publicar("com@a.com")


def test_responsavel_nao_administra_outro_expositor(client, db, mailer):
    w = world(db)
    portal_a = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    portal_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    _, mid_b = staff(client, mailer, portal_b, w.space_b, "f@b.com", [PUBLICAR])
    # Pelo espaço B na URL: sem vínculo, 404.
    assert client.get(f"{team_url(w.space_b)}/team", headers=auth(portal_a)).status_code == 404
    # Troca de identificadores: o vínculo da empresa B pela URL da A.
    for path, body in [
        (f"/members/{mid_b}/suspend", None),
        (f"/members/{mid_b}/revoke", None),
    ]:
        r = client.post(f"{team_url(w.space_a)}{path}", json=body, headers=auth(portal_a))
        assert r.status_code == 404, path
    r = client.put(f"{team_url(w.space_a)}/members/{mid_b}/permissions",
                   json={"permissions": []}, headers=auth(portal_a))
    assert r.status_code == 404
    inv_b = db.scalar(select(ExhibitorInvitation).where(ExhibitorInvitation.email == "f@b.com"))
    assert client.delete(f"{team_url(w.space_a)}/invitations/{inv_b.id}",
                         headers=auth(portal_a)).status_code == 404
    db.expire_all()
    assert db.get(ExhibitorMembership, mid_b).status == MembershipStatus.ATIVO
    assert db.get(ExhibitorMembership, mid_b).permission_rows[0].permission == PUBLICAR


def test_suspensao_de_vinculo_nao_afeta_os_outros(client, db, mailer):
    w = world(db)
    portal_a = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    portal_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    token, mid_a = staff(client, mailer, portal_a, w.space_a, "f@x.com", [PUBLICAR])
    client.post(f"{team_url(w.space_b)}/invitations",
                json={"email": "f@x.com", "permissions": [PUBLICAR]}, headers=auth(portal_b))
    accept(client, token, mailer.last(MailKind.INVITATION, "f@x.com").token)
    assert client.post(f"{team_url(w.space_a)}/members/{mid_a}/suspend",
                       headers=auth(portal_a)).json()["status"] == "suspenso"
    r = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token))
    assert r.status_code == 403 and r.json()["error"]["code"] == "membership_suspended"
    assert client.get(f"{API}/exhibitors/{w.space_b.public_id}/context",
                      headers=auth(token)).status_code == 200
    # Reativado, volta a valer.
    client.post(f"{team_url(w.space_a)}/members/{mid_a}/reactivate", headers=auth(portal_a))
    assert client.get(f"{API}/exhibitors/{w.space_a.public_id}/context",
                      headers=auth(token)).status_code == 200


def test_revogacao_impede_e_preserva_o_historico(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, mid = staff(client, mailer, portal, w.space_a, "f@a.com", [PUBLICAR])
    assert client.post(f"{team_url(w.space_a)}/members/{mid}/revoke",
                       headers=auth(portal)).json()["status"] == "revogado"
    assert client.get(f"{API}/exhibitors/{w.space_a.public_id}/context",
                      headers=auth(token)).status_code == 404
    # A linha continua (histórico), e não volta sem convite novo.
    db.expire_all()
    vinculo = db.get(ExhibitorMembership, mid)
    assert vinculo.status == MembershipStatus.REVOGADO and vinculo.revoked_at is not None
    r = client.post(f"{team_url(w.space_a)}/members/{mid}/reactivate", headers=auth(portal))
    assert r.status_code == 409
    # Convite novo: o mesmo vínculo volta, com as permissões do convite.
    client.post(f"{team_url(w.space_a)}/invitations",
                json={"email": "f@a.com", "permissions": []}, headers=auth(portal))
    assert accept(client, token, mailer.last(MailKind.INVITATION, "f@a.com").token).status_code == 200
    ctx = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token)).json()
    assert ctx["permissions"] == []
    assert db.scalar(select(func.count(ExhibitorMembership.id)).where(
        ExhibitorMembership.space_id == w.space_a.id,
        ExhibitorMembership.role == MembershipRole.FUNCIONARIO)) == 1


def test_suspensao_do_expositor_bloqueia_tudo(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, _ = staff(client, mailer, portal, w.space_a, "f@a.com", [PUBLICAR])
    access.suspend_space(db, db.merge(w.space_a), w.admin)
    db.commit()
    # Funcionário (sessão pessoal do app): a sessão continua, o espaço não.
    r = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token))
    assert r.status_code == 403 and r.json()["error"]["code"] == "space_unavailable"
    # Responsável sem outro espaço ativo: a sessão de portal é encerrada
    # (F6.2 / E1, revisão B3), e a pessoal do app continua.
    assert client.get(f"{team_url(w.space_a)}/team", headers=auth(portal)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(login(client, "dono@a.com"))).status_code == 200
    # O outro expositor não é afetado.
    owner_b = owner_with_portal(client, db, mailer, w, w.space_b, "dono@b.com")
    assert client.get(f"{team_url(w.space_b)}/team", headers=auth(owner_b)).status_code == 200


def test_espaco_pendente_nao_opera(client, db, mailer):
    w = world(db)
    # Associado (exigido para o convite), mas ainda não habilitado.
    pendente = linked_space(db, w, "Empresa P", "EXP900")
    verified_account(client, mailer, "dono@p.com")
    t = login(client, "dono@p.com")
    assert accept(client, t, invite_owner(db, mailer, w, pendente, "dono@p.com")).status_code == 200
    r = client.get(f"{API}/exhibitors/{pendente.public_id}/context", headers=auth(t))
    assert r.status_code == 403 and r.json()["error"]["code"] == "space_unavailable"


def test_sem_autoelevacao(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, mid = staff(client, mailer, portal, w.space_a, "f@a.com", [])
    owner_mid = db.scalar(select(ExhibitorMembership.id).where(
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
        ExhibitorMembership.space_id == w.space_a.id))
    # O responsável não altera o próprio vínculo.
    r = client.post(f"{team_url(w.space_a)}/members/{owner_mid}/suspend", headers=auth(portal))
    assert r.status_code == 403 and r.json()["error"]["code"] == "self_change"
    # Não convida o próprio e-mail (viraria funcionário de si mesmo).
    r = client.post(f"{team_url(w.space_a)}/invitations",
                    json={"email": "dono@a.com", "permissions": []}, headers=auth(portal))
    assert r.json()["error"]["code"] == "self_invitation"
    # O funcionário não chega ao portal e não tem rota para se promover.
    assert portal_login(client, "f@a.com").status_code == 403
    r = client.put(f"{team_url(w.space_a)}/members/{mid}/permissions",
                   json={"permissions": [PUBLICAR]}, headers=auth(token))
    assert r.status_code == 403
    # Nem o responsável concede uma permissão que não existe.
    r = client.put(f"{team_url(w.space_a)}/members/{mid}/permissions",
                   json={"permissions": ["admin.total"]}, headers=auth(portal))
    assert r.status_code == 422
    db.expire_all()
    assert db.get(ExhibitorMembership, mid).permission_rows == []
    # Ninguém habilita o próprio espaço: não existe rota para o status.
    paths = {getattr(r, "path", "") for r in client.app.routes}
    assert not any("enable" in p or "suspend-space" in p for p in paths)


def test_responsavel_concede_e_retira_publicacao(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, mid = staff(client, mailer, portal, w.space_a, "f@a.com", [])
    url = f"{API}/exhibitors/{w.space_a.public_id}/context"
    assert client.get(url, headers=auth(token)).json()["permissions"] == []
    r = client.put(f"{team_url(w.space_a)}/members/{mid}/permissions",
                   json={"permissions": [PUBLICAR]}, headers=auth(portal))
    assert r.status_code == 200 and r.json()["permissions"] == [PUBLICAR]
    assert client.get(url, headers=auth(token)).json()["permissions"] == [PUBLICAR]
    client.put(f"{team_url(w.space_a)}/members/{mid}/permissions",
               json={"permissions": []}, headers=auth(portal))
    assert client.get(url, headers=auth(token)).json()["permissions"] == []


def test_listas_da_equipe_e_dos_convites(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    staff(client, mailer, portal, w.space_a, "f@a.com", [PUBLICAR])
    client.post(f"{team_url(w.space_a)}/invitations",
                json={"email": "pendente@a.com", "permissions": []}, headers=auth(portal))
    team = client.get(f"{team_url(w.space_a)}/team", headers=auth(portal)).json()["members"]
    assert [(m["email"], m["role"]) for m in team] == [
        ("dono@a.com", "responsavel"), ("f@a.com", "funcionario")]
    convites = client.get(f"{team_url(w.space_a)}/invitations", headers=auth(portal)).json()["invitations"]
    assert {c["email"]: c["state"] for c in convites} == {"pendente@a.com": "pendente", "f@a.com": "aceito"}
    pendente = next(c for c in convites if c["state"] == "pendente")
    assert client.delete(f"{team_url(w.space_a)}/invitations/{pendente['invitation_id']}",
                         headers=auth(portal)).status_code == 204
    assert client.delete(f"{team_url(w.space_a)}/invitations/{pendente['invitation_id']}",
                         headers=auth(portal)).status_code == 409
