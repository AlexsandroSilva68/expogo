"""F6.2 / E1: serviços administrativos dos espaços dos expositores.

Histórico administrativo, convite de acesso principal único por espaço,
revogação de convite pelo administrador, associação e desassociação,
exclusão bloqueada de cadastro associado, consultas e login do portal.
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select

from app import editions
from app import exhibitor_access as access
from app import exhibitors as exhibitor_svc
from app import space_overview as overview
from app.access_errors import AccessError
from app.identity import secret_hash
from app.mailer import MailKind
from app.models import (
    EditionRevision,
    ExhibitorMembership,
    EditionStatus,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    MembershipRole,
    RevisionStatus,
    SpaceEventKind,
    SpaceStatus,
)
from app.revision_data import RevisionDataError

from .identity_support import (
    API,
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


def kinds(db, space) -> list[SpaceEventKind]:
    return list(db.scalars(
        select(ExhibitorSpaceEvent.kind)
        .where(ExhibitorSpaceEvent.space_id == space.id)
        .order_by(ExhibitorSpaceEvent.id)
    ))


def pending_owner_invites(db, space) -> list[ExhibitorInvitation]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == space.id,
        ExhibitorInvitation.role == MembershipRole.RESPONSAVEL,
        ExhibitorInvitation.accepted_at.is_(None),
        ExhibitorInvitation.revoked_at.is_(None),
    )))


# ================================================================ histórico


def test_historico_de_cada_acao_com_o_administrador(db, mailer):
    w = world(db)  # cria, associa e habilita os espaços A e B
    access.suspend_space(db, w.space_a, w.admin)
    access.enable_space(db, w.space_a, w.admin)
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    access.invite_owner(db, mailer, w.space_a, "outro@a.com", w.admin)
    pendente = pending_owner_invites(db, w.space_a)[0]
    access.revoke_owner_invitation(db, w.space_a, pendente.id, w.admin)
    db.commit()
    assert kinds(db, w.space_a) == [
        SpaceEventKind.CRIADO,
        SpaceEventKind.ASSOCIADO,
        SpaceEventKind.HABILITADO,
        SpaceEventKind.SUSPENSO,
        SpaceEventKind.REABILITADO,
        SpaceEventKind.CONVITE_EMITIDO,
        SpaceEventKind.CONVITE_REEMITIDO,
        SpaceEventKind.CONVITE_REVOGADO,
    ]
    eventos = db.scalars(select(ExhibitorSpaceEvent).where(
        ExhibitorSpaceEvent.space_id == w.space_a.id)).all()
    assert {e.admin_id for e in eventos} == {w.admin.id}
    associado = eventos[1]
    assert (associado.exhibitor_name, associado.exhibitor_code) == ("EMPRESA A", "EXP001")
    assert [e.email for e in eventos[5:]] == ["dono@a.com", "outro@a.com", "outro@a.com"]


def test_historico_nunca_guarda_tokens(db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    db.commit()
    token = mailer.last(MailKind.INVITATION).token
    colunas = ExhibitorSpaceEvent.__table__.columns.keys()
    assert not any("token" in c or "hash" in c for c in colunas)
    for evento in db.scalars(select(ExhibitorSpaceEvent)):
        valores = [str(getattr(evento, c)) for c in colunas]
        assert not any(token in v or secret_hash(token) in v for v in valores)


def test_acao_recusada_nao_deixa_historico(db, mailer):
    """O histórico é gravado na mesma transação: uma ação que falha não
    deixa evento (nem o efeito)."""
    w = world(db)
    antes = kinds(db, w.space_a)
    with pytest.raises(AccessError):
        access.link_exhibitor(db, w.space_a, w.exhibitor_b, w.admin)  # já associado
    db.rollback()
    access.suspend_space(db, w.space_a, w.admin)
    with pytest.raises(AccessError):
        access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)  # suspenso
    db.rollback()
    assert kinds(db, w.space_a) == antes
    db.expire_all()
    assert db.get(type(w.space_a), w.space_a.id).status == SpaceStatus.ATIVO
    assert pending_owner_invites(db, w.space_a) == []


def test_habilitar_ou_suspender_sem_mudanca_nao_registra(db):
    w = world(db)
    assert access.enable_space(db, w.space_a, w.admin) is False
    assert access.suspend_space(db, w.space_a, w.admin) is True
    assert access.suspend_space(db, w.space_a, w.admin) is False
    db.commit()
    assert kinds(db, w.space_a)[-1] == SpaceEventKind.SUSPENSO
    assert kinds(db, w.space_a).count(SpaceEventKind.SUSPENSO) == 1


# ===================================================== convite principal único


def test_um_unico_convite_principal_pendente(db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "a1@a.com", w.admin)
    access.invite_owner(db, mailer, w.space_a, "a2@a.com", w.admin)
    db.commit()
    pendentes = pending_owner_invites(db, w.space_a)
    assert [p.email for p in pendentes] == ["a2@a.com"]


def test_convite_reemitido_revogado_ou_expirado_nao_e_aceito(client, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    antigo = mailer.last(MailKind.INVITATION).token
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)  # reemissão
    novo = mailer.last(MailKind.INVITATION).token
    db.commit()
    verified_account(client, mailer, "dono@a.com")
    t = login(client, "dono@a.com")
    assert accept(client, t, antigo).json()["error"]["code"] == "invalid_invitation"
    # Revogado pelo administrador.
    access.revoke_owner_invitation(db, w.space_a, pending_owner_invites(db, w.space_a)[0].id, w.admin)
    db.commit()
    assert accept(client, t, novo).status_code == 400
    # Expirado.
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    db.commit()
    ultimo = mailer.last(MailKind.INVITATION).token
    db.execute(ExhibitorInvitation.__table__.update()
               .where(ExhibitorInvitation.token_hash == secret_hash(ultimo))
               .values(expires_at=access.utcnow()))
    db.commit()
    assert accept(client, t, ultimo).status_code == 400


def test_convite_principal_nao_mexe_em_convites_de_funcionario(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                json={"email": "f@a.com", "permissions": []}, headers=auth(portal))
    # Outro espaço recebe convites principais: o convite de funcionário do
    # espaço A continua pendente.
    access.invite_owner(db, mailer, w.space_b, "b1@b.com", w.admin)
    access.invite_owner(db, mailer, w.space_b, "b2@b.com", w.admin)
    db.commit()
    db.expire_all()
    staff_invite = db.scalar(select(ExhibitorInvitation).where(
        ExhibitorInvitation.email == "f@a.com"))
    assert staff_invite.revoked_at is None and staff_invite.accepted_at is None


def test_convite_principal_com_acesso_ativo_e_recusado(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    with pytest.raises(AccessError) as e:
        access.invite_owner(db, mailer, w.space_a, "outro@a.com", w.admin)
    assert e.value.code == "owner_exists"
    db.rollback()
    assert pending_owner_invites(db, w.space_a) == []


# ============================================= revogação de convite (admin)


def test_revogacao_de_convite_pelo_administrador(client, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    db.commit()
    convite = pending_owner_invites(db, w.space_a)[0]
    assert access.revoke_owner_invitation(db, w.space_a, convite.id, w.admin) is True
    db.commit()
    # Idempotente: já revogado, nada muda e nada é registrado.
    assert access.revoke_owner_invitation(db, w.space_a, convite.id, w.admin) is False
    db.commit()
    assert kinds(db, w.space_a).count(SpaceEventKind.CONVITE_REVOGADO) == 1


def test_revogacao_de_convite_ja_aceito_e_explicita(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    aceito = db.scalar(select(ExhibitorInvitation).where(
        ExhibitorInvitation.email == "dono@a.com"))
    with pytest.raises(AccessError) as e:
        access.revoke_owner_invitation(db, w.space_a, aceito.id, w.admin)
    assert e.value.code == "invitation_closed"


def test_revogacao_de_convite_de_outro_espaco_ou_de_funcionario(client, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_b, "b@b.com", w.admin)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                json={"email": "f@a.com", "permissions": []}, headers=auth(portal))
    db.commit()
    do_b = pending_owner_invites(db, w.space_b)[0]
    de_funcionario = db.scalar(select(ExhibitorInvitation).where(
        ExhibitorInvitation.email == "f@a.com"))
    for invitation_id in (do_b.id, de_funcionario.id, 999999):
        with pytest.raises(AccessError) as e:
            access.revoke_owner_invitation(db, w.space_a, invitation_id, w.admin)
        assert e.value.status == 404
    db.expire_all()
    assert db.get(ExhibitorInvitation, do_b.id).revoked_at is None
    assert db.get(ExhibitorInvitation, de_funcionario.id).revoked_at is None


# ================================================== associação e edição


def test_desassociar_e_associar_outro_cadastro(client, db, mailer):
    """Corrigir um cadastro associado por engano: o espaço, os vínculos e
    os convites continuam."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    rev1 = w.edition.revisions[0]
    correto = Exhibitor(revision_id=rev1.id, name="EMPRESA A LTDA", external_code="EXP010")
    db.add(correto)
    db.commit()
    removido = access.unlink_exhibitor(db, w.space_a, rev1, w.admin)
    assert removido.id == w.exhibitor_a.id
    access.link_exhibitor(db, w.space_a, correto, w.admin)
    db.commit()
    assert access.linked_exhibitor(db, w.space_a, rev1).id == correto.id
    detalhe = overview.space_detail(db, w.edition, w.space_a.public_id)
    assert detalhe.summary.owner_email == "dono@a.com"
    eventos = [(e.kind, e.exhibitor_code) for e in detalhe.events
               if e.kind in (SpaceEventKind.DESASSOCIADO, SpaceEventKind.ASSOCIADO)]
    assert eventos[-2:] == [(SpaceEventKind.DESASSOCIADO, "EXP001"),
                            (SpaceEventKind.ASSOCIADO, "EXP010")]
    # O cadastro antigo, agora livre, pode ser removido; o histórico segue legível.
    exhibitor_svc.remove_exhibitor(db, rev1, db.get(Exhibitor, w.exhibitor_a.id))
    db.commit()
    detalhe = overview.space_detail(db, w.edition, w.space_a.public_id)
    assert any(e.exhibitor_name == "EMPRESA A" for e in detalhe.events)


def test_associacao_exige_mesma_edicao_e_cadastro_livre(db):
    w = world(db)
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    de_outra = Exhibitor(revision_id=outra.revisions[0].id, name="X")
    db.add(de_outra)
    db.flush()
    with pytest.raises(AccessError) as e:
        access.link_exhibitor(db, w.space_a, de_outra, w.admin)
    assert e.value.code == "edition_mismatch"
    db.rollback()
    with pytest.raises(AccessError) as e:
        access.link_exhibitor(db, w.space_a, w.exhibitor_b, w.admin)
    assert e.value.code == "exhibitor_already_linked"


def test_revisao_nao_editavel_bloqueia_associacao(db):
    """Revisão fora de preparação (publicada): associar e desassociar são
    recusados, sem novo estado inventado. Desde a Fase 7, uma edição
    publicada recebe alterações numa revisão nova, em preparação."""
    w = world(db)
    rev1 = w.edition.revisions[0]
    novo = Exhibitor(revision_id=rev1.id, name="NOVO")
    db.add(novo)
    w.edition.status = EditionStatus.PUBLICADA
    rev1.status = RevisionStatus.PUBLICADA
    db.commit()
    for acao in (
        lambda: access.unlink_exhibitor(db, w.space_a, rev1, w.admin),
        lambda: access.link_exhibitor(db, w.space_a, novo, w.admin),
    ):
        with pytest.raises(AccessError) as e:
            acao()
        assert e.value.code == "revision_not_editable"
        db.rollback()
    # Ações sobre o espaço continuam permitidas numa edição publicada (D5).
    assert access.suspend_space(db, w.space_a, w.admin) is True


def test_edicao_arquivada_e_so_leitura(db, mailer):
    w = world(db)
    w.edition.status = EditionStatus.ARQUIVADA
    db.commit()
    for acao in (
        lambda: access.suspend_space(db, w.space_a, w.admin),
        lambda: access.enable_space(db, w.space_b, w.admin),
        lambda: access.invite_owner(db, mailer, w.space_a, "x@a.com", w.admin),
        lambda: access.create_space(db, w.edition, "Nova", w.admin),
        lambda: access.revoke_owner(db, w.space_a, w.admin),
    ):
        with pytest.raises(AccessError) as e:
            acao()
        assert e.value.code == "edition_archived"
        db.rollback()
    # Consulta continua.
    assert len(overview.list_spaces(db, w.edition)) == 2


def test_associacao_copiada_nao_e_desfeita(db):
    w = world(db)
    rev1 = w.edition.revisions[0]
    # Fase 7: a revisão nova parte sempre da publicada.
    w.edition.revisions[0].status = RevisionStatus.PUBLICADA
    db.flush()
    rev2 = EditionRevision(edition_id=w.edition.id, package_version=2)
    db.add(rev2)
    db.flush()
    db.refresh(rev1)
    from app.revision_data import copy_revision_data

    copy_revision_data(db, rev1, rev2)
    db.commit()
    with pytest.raises(AccessError) as e:
        access.unlink_exhibitor(db, w.space_a, rev1, w.admin)
    # A revisão 1 foi publicada antes da cópia (Fase 7): a associação dela
    # continua intocável, agora já pela revisão não editável.
    assert e.value.code == "revision_not_editable"
    db.rollback()
    assert db.scalar(select(func.count(ExhibitorSpaceLink.id))) == 4


# ====================================== exclusão de cadastro associado


def test_remover_cadastro_associado_e_recusado(db):
    w = world(db)
    rev1 = w.edition.revisions[0]
    with pytest.raises(RevisionDataError, match="associado"):
        exhibitor_svc.remove_exhibitor(db, rev1, w.exhibitor_a)
    db.rollback()
    assert db.get(Exhibitor, w.exhibitor_a.id) is not None
    assert access.linked_exhibitor(db, w.space_a, rev1).id == w.exhibitor_a.id


def test_painel_mostra_mensagem_e_nao_500(logged, db):
    """Pelo painel (ciclo HTTP real): redireciona com a mensagem, sem erro
    de banco, e o cadastro continua."""
    from .conftest import csrf_of

    w = world(db)
    rev1 = w.edition.revisions[0]
    base = f"/admin/edicoes/{w.edition.id}/revisoes/{rev1.id}"
    r = logged.post(f"{base}/expositores/{w.exhibitor_a.id}/remover",
                    data={"csrf": csrf_of(logged, f"{base}/expositores")},
                    follow_redirects=False)
    assert r.status_code == 303
    pagina = logged.get(r.headers["location"])
    assert "associado ao espaço" in pagina.text
    db.expire_all()
    assert db.get(Exhibitor, w.exhibitor_a.id) is not None


# ============================================================== consultas


def test_consultas_isoladas_por_edicao_e_sem_token(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    portal = portal_login(client, "dono@a.com").json()["access_token"]
    staff(client, mailer, portal, w.space_a, "f@a.com", ["publicacoes.publicar"])
    access.invite_owner(db, mailer, w.space_b, "b@b.com", w.admin)
    db.commit()
    lista = {s.name: s for s in overview.list_spaces(db, w.edition)}
    assert lista["Empresa A"].owner_email == "dono@a.com"
    assert lista["Empresa A"].current_link.exhibitor_code == "EXP001"
    assert lista["Empresa A"].team_size == 2
    assert lista["Empresa B"].pending_invitation.email == "b@b.com"
    assert lista["Empresa B"].owner_email is None
    detalhe = overview.space_detail(db, w.edition, w.space_a.public_id)
    assert [(m.email, m.role) for m in detalhe.team] == [
        ("dono@a.com", "responsavel"), ("f@a.com", "funcionario")]
    texto = repr(lista) + repr(detalhe)
    for token in [m.token for m in mailer.outbox if m.token]:
        assert token not in texto and secret_hash(token) not in texto
    # Outra edição não enxerga os espaços desta.
    outra = editions.create_edition(db, slug="outra-2026", name="Outra", created_by=w.admin)
    assert overview.list_spaces(db, outra) == []
    with pytest.raises(AccessError) as e:
        overview.space_detail(db, outra, w.space_a.public_id)
    assert e.value.status == 404


def test_cadastros_livres_para_associacao(db):
    w = world(db)
    rev1 = w.edition.revisions[0]
    livre = Exhibitor(revision_id=rev1.id, name="LIVRE")
    db.add(livre)
    db.commit()
    assert [e.name for e in overview.unlinked_exhibitors(db, rev1)] == ["LIVRE"]


# ========================================================= login no portal


def test_portal_recusado_quando_o_unico_espaco_esta_suspenso(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    access.suspend_space(db, w.space_a, w.admin)
    db.commit()
    r = portal_login(client, "dono@a.com")
    assert r.status_code == 403 and r.json()["error"]["code"] == "portal_not_allowed"
    # A sessão pessoal do app não é afetada.
    assert client.get(f"{API}/me", headers=auth(login(client, "dono@a.com"))).status_code == 200


def test_portal_com_varios_espacos_um_suspenso(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@x.com")
    t = login(client, "dono@x.com")
    assert accept(client, t, invite_owner(db, mailer, w, w.space_b, "dono@x.com")).status_code == 200
    access.suspend_space(db, w.space_a, w.admin)
    db.commit()
    r = portal_login(client, "dono@x.com")
    assert r.status_code == 200
    portal = r.json()["access_token"]
    url = f"{API}/portal/exhibitors/{{}}/team"
    assert client.get(url.format(w.space_b.public_id), headers=auth(portal)).status_code == 200
    r = client.get(url.format(w.space_a.public_id), headers=auth(portal))
    assert r.status_code == 403 and r.json()["error"]["code"] == "space_unavailable"


def test_portal_continua_fechado_para_funcionario(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    staff(client, mailer, portal, w.space_a, "f@a.com", ["publicacoes.publicar"])
    assert portal_login(client, "f@a.com").status_code == 403


# ======================================== revisão da E1: M1, B3, B4


def _archive(db, edition):
    edition.status = EditionStatus.ARQUIVADA
    db.commit()


def test_m1_convite_nao_e_aceito_em_edicao_arquivada(client, db, mailer):
    w = world(db)
    verified_account(client, mailer, "dono@a.com")
    t = login(client, "dono@a.com")
    convite = invite_owner(db, mailer, w, w.space_a, "dono@a.com")
    _archive(db, w.edition)
    r = accept(client, t, convite)
    assert r.status_code == 409 and r.json()["error"]["code"] == "edition_archived"
    db.expire_all()
    assert pending_owner_invites(db, w.space_a) != []  # nada consumido nem apagado
    assert db.scalar(select(func.count(ExhibitorMembership.id))) == 0


def test_m1_gestao_da_equipe_bloqueada_e_consulta_mantida(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    token, mid = staff(client, mailer, portal, w.space_a, "f@a.com", ["publicacoes.publicar"])
    client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                json={"email": "p@a.com", "permissions": []}, headers=auth(portal))
    pendente = db.scalar(select(ExhibitorInvitation.id).where(
        ExhibitorInvitation.email == "p@a.com"))
    vinculos = db.scalar(select(func.count(ExhibitorMembership.id)))
    convites = db.scalar(select(func.count(ExhibitorInvitation.id)))
    _archive(db, w.edition)
    base = f"{API}/portal/exhibitors/{w.space_a.public_id}"
    for method, path, body in [
        ("post", "/invitations", {"email": "x@a.com", "permissions": []}),
        ("put", f"/members/{mid}/permissions", {"permissions": []}),
        ("post", f"/members/{mid}/suspend", None),
        ("post", f"/members/{mid}/revoke", None),
        ("delete", f"/invitations/{pendente}", None),
    ]:
        r = client.request(method, f"{base}{path}", json=body, headers=auth(portal))
        assert r.status_code == 409, (path, r.text)
        assert r.json()["error"]["code"] == "edition_archived"
    # Consulta continua; nada foi apagado nem alterado.
    assert client.get(f"{base}/team", headers=auth(portal)).status_code == 200
    assert client.get(f"{base}/invitations", headers=auth(portal)).status_code == 200
    ctx = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token))
    assert ctx.status_code == 200 and ctx.json()["permissions"] == ["publicacoes.publicar"]
    db.expire_all()
    assert db.scalar(select(func.count(ExhibitorMembership.id))) == vinculos
    assert db.scalar(select(func.count(ExhibitorInvitation.id))) == convites
    assert db.get(ExhibitorInvitation, pendente).revoked_at is None


def test_m1_servicos_tambem_recusam_edicao_arquivada(client, db, mailer):
    """Defesa em profundidade: o serviço recusa mesmo sem passar pela rota."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    _archive(db, w.edition)
    actor = db.scalar(select(ExhibitorMembership))
    with pytest.raises(AccessError) as e:
        access.invite_staff(db, mailer, actor, "x@a.com", [])
    assert e.value.code == "edition_archived"


def test_m1_edicao_arquivada_nao_afeta_outra_edicao(client, db, mailer):
    w = world(db)
    outra = editions.create_edition(db, slug="abcasa-2027", name="ABCasa 2027",
                                    created_by=w.admin)
    cadastro = Exhibitor(revision_id=outra.revisions[0].id, name="EMPRESA C")
    db.add(cadastro)
    db.flush()
    space_c = access.create_space(db, outra, "Empresa C", w.admin)
    access.link_exhibitor(db, space_c, cadastro, w.admin)
    access.enable_space(db, space_c, w.admin)
    db.commit()
    # A mesma conta é o acesso principal nas duas edições.
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@x.com")
    t = login(client, "dono@x.com")
    assert accept(client, t, invite_owner(db, mailer, w, space_c, "dono@x.com")).status_code == 200
    _archive(db, w.edition)
    r = client.post(f"{API}/portal/exhibitors/{space_c.public_id}/invitations",
                    json={"email": "f@c.com", "permissions": []}, headers=auth(portal))
    assert r.status_code == 201
    r = client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                    json={"email": "f@a.com", "permissions": []}, headers=auth(portal))
    assert r.json()["error"]["code"] == "edition_archived"


def test_b3_revogar_acesso_com_o_outro_espaco_suspenso_encerra_o_portal(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@x.com")
    t = login(client, "dono@x.com")
    assert accept(client, t, invite_owner(db, mailer, w, w.space_b, "dono@x.com")).status_code == 200
    access.suspend_space(db, w.space_b, w.admin)
    db.commit()
    assert client.get(f"{API}/portal/exhibitors/{w.space_a.public_id}/team",
                      headers=auth(portal)).status_code == 200
    access.revoke_owner(db, w.space_a, w.admin)
    db.commit()
    assert client.get(f"{API}/me", headers=auth(portal)).status_code == 401
    assert client.get(f"{API}/me", headers=auth(t)).status_code == 200  # app intacto


def test_b3_suspender_um_espaco_preserva_o_portal_com_outro_ativo(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@x.com")
    t = login(client, "dono@x.com")
    assert accept(client, t, invite_owner(db, mailer, w, w.space_b, "dono@x.com")).status_code == 200
    access.suspend_space(db, w.space_a, w.admin)
    db.commit()
    assert client.get(f"{API}/portal/exhibitors/{w.space_b.public_id}/team",
                      headers=auth(portal)).status_code == 200
    r = client.get(f"{API}/portal/exhibitors/{w.space_a.public_id}/team", headers=auth(portal))
    assert r.json()["error"]["code"] == "space_unavailable"


def test_b4_convite_principal_fecha_so_o_convite_de_funcionario_da_mesma_pessoa(
    client, db, mailer
):
    """Comportamento documentado: convidar para acesso principal o e-mail
    que tinha convite de funcionário pendente no mesmo espaço fecha esse
    convite (a decisão mais recente sobre a pessoa prevalece). Os convites
    de outras pessoas ficam."""
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, "dono@a.com")
    for email in ("f@a.com", "g@a.com"):
        client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                    json={"email": email, "permissions": []}, headers=auth(portal))
    access.revoke_owner(db, w.space_a, w.admin)
    access.invite_owner(db, mailer, w.space_a, "f@a.com", w.admin)
    db.commit()
    db.expire_all()
    estado = {
        i.email: i.revoked_at is not None
        for i in db.scalars(select(ExhibitorInvitation).where(
            ExhibitorInvitation.role == MembershipRole.FUNCIONARIO))
    }
    assert estado == {"f@a.com": True, "g@a.com": False}
