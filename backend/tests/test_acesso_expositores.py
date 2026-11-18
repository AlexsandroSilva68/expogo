"""Fluxo de convites e acessos dos expositores.

- associação obrigatória para habilitar e convidar (no backend);
- convite do administrador por e-mail (SMTP) ou repasse manual explícito;
- falha de envio: nada fica pendente, o anterior continua, nova tentativa;
- ativação por convite **de e-mail** confirma o e-mail da conta (manual não);
- datas da edição e validade do acesso (America/Sao_Paulo, fim exclusivo);
- expiração conferida a cada operação (portal, app, equipe, aceite), com
  sessões já abertas, distinta de suspensão e de falta de permissão;
- prorrogação; isolamento entre edições.
"""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta

import pytest
from sqlalchemy import func, select

from app import access_validity as validity
from app import editions
from app import exhibitor_access as access
from app.access_errors import AccessError
from app.identity import as_utc
from app.mailer import MailKind, ManualDelivery, compose_text
from app.models import (
    AdminAuditEvent,
    AppUser,
    Edition,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    Publication,
    SpaceEventKind,
)

from .conftest import csrf_from
from .identity_support import (
    API,
    PASSWORD,
    auth,
    linked_space,
    login,
    owner_with_portal,
    reader,
    register,
    staff,
    verified_account,
    world,
)
from .test_painel_expositores import browser, csrf, enter
from .test_web_space_actions import mensagem, post
from .test_web_spaces import url

DONO_A = "dono@empresa-a.com"


def _reload(db, model, **where):
    db.expire_all()
    return db.scalar(select(model).filter_by(**where))


def _expire_space(db, space: ExhibitorSpace, *, ago: timedelta = timedelta(minutes=1)) -> None:
    db.expire_all()
    s = db.get(ExhibitorSpace, space.id)
    s.access_ends_at = datetime.now(UTC) - ago
    db.commit()


def _publish(client, space, token, title="Coleção de verão"):
    return client.post(f"{API}/exhibitors/{space.public_id}/publicacoes",
                       headers=auth(token), data={"titulo": title, "publicar": "true"})


# =========================================================== datas e fuso


def test_fim_do_dia_em_sao_paulo_e_exclusivo():
    fim = validity.end_of_day(date(2026, 3, 18))
    # 00:00 de 19/03 em São Paulo (UTC-3) = 03:00 UTC.
    assert fim == datetime(2026, 3, 19, 3, 0, tzinfo=UTC)
    assert validity.last_valid_day(fim) == date(2026, 3, 18)
    assert validity.format_end(fim) == "18/03/2026 às 23:59"
    space = ExhibitorSpace(access_ends_at=fim)
    # 23:59:59,999 local ainda vale; 00:00 do dia seguinte, não.
    assert not validity.is_expired(space, fim - timedelta(microseconds=1))
    assert validity.is_expired(space, fim)
    assert not validity.is_expired(ExhibitorSpace(access_ends_at=None))


def test_datas_da_edicao_validadas_e_auditadas(logged, db):
    w = world(db)
    pagina = f"/admin/edicoes/{w.edition.id}"
    assert "Pendente: cadastre as datas da feira" in logged.get(pagina).text
    r = post(logged, f"{pagina}/datas", inicio="2026-03-20", fim="2026-03-18")
    assert "não pode ser antes" in mensagem(logged, r)
    assert _reload(db, Edition, id=w.edition.id).fair_ends_on is None
    r = post(logged, f"{pagina}/datas", inicio="2026-03-15", fim="2026-03-18")
    assert "Datas da feira salvas" in mensagem(logged, r)
    e = _reload(db, Edition, id=w.edition.id)
    assert (e.fair_starts_on, e.fair_ends_on) == (date(2026, 3, 15), date(2026, 3, 18))
    assert db.scalar(select(func.count()).select_from(AdminAuditEvent)
                     .where(AdminAuditEvent.action == "datas_feira")) == 1


def test_datas_inconsistentes_recusadas_no_servico_e_no_banco(db):
    w = world(db)
    with pytest.raises(editions.EditionError):
        editions.set_fair_dates(db, w.edition, date(2026, 3, 20), date(2026, 3, 18))
    with pytest.raises(editions.EditionError):
        editions.set_fair_dates(db, w.edition, None, date(2026, 3, 18))
    # A restrição do banco é a última defesa.
    from sqlalchemy.exc import IntegrityError
    e = db.get(Edition, w.edition.id)
    e.fair_starts_on, e.fair_ends_on = date(2026, 3, 20), date(2026, 3, 18)
    with pytest.raises(IntegrityError):
        db.commit()
    db.rollback()


# ==================================================== associação obrigatória


def test_habilitar_e_convidar_exigem_associacao(logged, db, mailer):
    w = world(db)
    solto = access.create_space(db, w.edition, "Sem Cadastro", w.admin)
    db.commit()
    with pytest.raises(AccessError) as e:
        access.enable_space(db, solto, w.admin)
    assert e.value.code == "space_not_linked"
    db.rollback()
    with pytest.raises(AccessError) as e:
        access.invite_owner(db, ManualDelivery(), solto, "x@y.com", w.admin)
    assert e.value.code == "space_not_linked"
    db.rollback()
    # Pelo painel: sem botão, e a rota também recusa.
    detalhe = url(w.edition, solto.public_id)
    pagina = logged.get(detalhe).text
    assert "Sem associação" in pagina and ">Habilitar</button>" not in pagina
    r = post(logged, f"{detalhe}/habilitar")
    assert "Associe este acesso" in mensagem(logged, r)
    assert _reload(db, ExhibitorSpace, id=solto.id).status.value == "pendente"


def test_acesso_antigo_sem_associacao_continua_operando_mas_sem_convite_novo(client, db, mailer):
    """Espaço legado: ativo, com responsável, sem associação. Não é
    bloqueado de repente; só não recebe convite novo até ser associado."""
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    from app.models import ExhibitorSpaceLink
    db.query(ExhibitorSpaceLink).filter_by(space_id=w.space_a.id).delete()
    db.commit()
    token = login(client, DONO_A)
    assert client.get(f"{API}/exhibitors/{w.space_a.public_id}/context",
                      headers=auth(token)).status_code == 200
    with pytest.raises(AccessError) as e:
        access.invite_owner(db, ManualDelivery(), _reload(db, ExhibitorSpace, id=w.space_a.id),
                            "outro@a.com", w.admin)
    assert e.value.code == "space_not_linked"


# ========================================================== convite por e-mail


def _novo_espaco(db, w, nome="Anova Trade", codigo="EXP777") -> ExhibitorSpace:
    space = linked_space(db, w, nome, codigo)
    access.enable_space(db, space, w.admin)
    db.commit()
    return space


def _convidar(logged, space, edition, email, entrega="email", **extra):
    detalhe = url(edition, space.public_id)
    pagina = logged.get(detalhe).text
    versao = pagina.split('name="versao" value="')[1].split('"')[0]
    return post(logged, f"{detalhe}/convite", email=email, versao=versao,
                entrega=entrega, **extra)


def test_convite_do_admin_por_email_sem_codigo_na_tela(logged, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    r = _convidar(logged, space, w.edition, "contato@anova.com")
    pagina = mensagem(logged, r)
    assert "Convite enviado por e-mail para contato@anova.com" in pagina
    msg = mailer.last(MailKind.INVITATION, "contato@anova.com")
    assert msg.data == {"exhibitor": "Anova Trade", "role": "responsavel",
                        "edition": w.edition.name}
    assert msg.token not in pagina
    inv = _reload(db, ExhibitorInvitation, email="contato@anova.com")
    assert inv.delivery == "email"
    evento = db.scalars(select(ExhibitorSpaceEvent).where(
        ExhibitorSpaceEvent.space_id == space.id,
        ExhibitorSpaceEvent.kind == SpaceEventKind.CONVITE_EMITIDO)).one()
    assert evento.delivery == "email"


def test_texto_do_convite_tem_link_edicao_e_instrucoes():
    from app.mailer import OutgoingEmail
    texto = compose_text(
        OutgoingEmail(MailKind.INVITATION, "a@b.com", "TOK123",
                      {"exhibitor": "Anova Trade", "role": "responsavel",
                       "edition": "ABCasa 2026"}),
        "https://painel.exemplo/portal")
    assert "Anova Trade na edição ABCasa 2026" in texto
    assert "https://painel.exemplo/portal/convite#t=TOK123" in texto
    assert "crie a sua senha" in texto and "https://painel.exemplo/portal/entrar" in texto


def test_falha_do_smtp_nao_deixa_convite_e_permite_nova_tentativa(logged, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    _convidar(logged, space, w.edition, "primeiro@anova.com")
    primeiro = _reload(db, ExhibitorInvitation, email="primeiro@anova.com")

    def falha(message):
        raise AccessError(503, "mail_failed",
                          "Não foi possível enviar o e-mail agora. Tente novamente em instantes.")

    original = mailer.send
    mailer.send = falha
    r = _convidar(logged, space, w.edition, "segundo@anova.com", confirmar="sim")
    assert "Não foi possível enviar o e-mail" in mensagem(logged, r)
    # Nada foi gravado: nenhum convite novo, e o anterior continua pendente.
    assert _reload(db, ExhibitorInvitation, email="segundo@anova.com") is None
    assert _reload(db, ExhibitorInvitation, id=primeiro.id).revoked_at is None
    # Nova tentativa, com o envio de volta: um único convite novo.
    mailer.send = original
    r = _convidar(logged, space, w.edition, "segundo@anova.com", confirmar="sim")
    assert "Convite enviado por e-mail" in mensagem(logged, r)
    assert db.scalar(select(func.count()).select_from(ExhibitorInvitation).where(
        ExhibitorInvitation.email == "segundo@anova.com")) == 1
    assert _reload(db, ExhibitorInvitation, id=primeiro.id).revoked_at is not None


def test_repasse_manual_continua_explicito(logged, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    r = _convidar(logged, space, w.edition, "manual@anova.com", entrega="manual")
    assert r.status_code == 200 and 'id="invite-code"' in r.text
    assert _reload(db, ExhibitorInvitation, email="manual@anova.com").delivery == "manual"
    assert not [m for m in mailer.outbox if m.to == "manual@anova.com"]


# ============================================== ativação confirma o e-mail


def _ativar_criando_conta(app, code, nome="Responsável"):
    c = browser(app)
    return c, c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "criar",
        "name": nome, "password": PASSWORD, "password2": PASSWORD}, follow_redirects=False)


def test_ativacao_por_convite_de_email_confirma_e_libera_o_app(app, client, logged, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    _convidar(logged, space, w.edition, "contato@anova.com")
    code = mailer.last(MailKind.INVITATION, "contato@anova.com").token
    _, r = _ativar_criando_conta(app, code)
    assert r.status_code == 303
    user = _reload(db, AppUser, email="contato@anova.com")
    assert user.email_verified_at is not None
    # Sem segunda confirmação: entra no app e publica.
    token = login(client, "contato@anova.com")
    assert _publish(client, space, token).status_code == 201
    # O convite foi consumido: não serve de novo.
    _, r = _ativar_criando_conta(app, code, "Outra")
    assert r.status_code == 400


def test_conta_pendente_existente_e_confirmada_pelo_convite_de_email(app, client, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    assert register(client, "pendente@anova.com", "Pendente").status_code == 202
    access.invite_owner(db, mailer, space, "pendente@anova.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "pendente@anova.com").token
    c = browser(app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "entrar",
        "email": "pendente@anova.com", "password": PASSWORD}, follow_redirects=False)
    assert r.status_code == 303, r.text
    assert _reload(db, AppUser, email="pendente@anova.com").email_verified_at is not None


def test_convite_nao_confirma_outro_email(app, client, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    assert register(client, "intrusa@x.com", "Intrusa").status_code == 202
    access.invite_owner(db, mailer, space, "dono@anova.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "dono@anova.com").token
    c = browser(app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "entrar",
        "email": "intrusa@x.com", "password": PASSWORD}, follow_redirects=False)
    assert r.status_code == 403
    assert _reload(db, AppUser, email="intrusa@x.com").email_verified_at is None
    # O convite continua valendo para o destinatário certo.
    assert _reload(db, ExhibitorInvitation, email="dono@anova.com").accepted_at is None


def test_token_invalido_ou_revogado_nao_ativa(app, db, mailer):
    w = world(db)
    space = _novo_espaco(db, w)
    _, r = _ativar_criando_conta(app, "codigo-que-nao-existe")
    assert r.status_code == 400
    inv = access.invite_owner(db, mailer, space, "dono@anova.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "dono@anova.com").token
    access.revoke_owner_invitation(db, space, inv.id, w.admin)
    db.commit()
    _, r = _ativar_criando_conta(app, code)
    assert r.status_code == 400
    assert _reload(db, AppUser, email="dono@anova.com") is None


def test_vendedor_convidado_por_email_entra_no_app_sem_segunda_confirmacao(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    r = client.post(f"{API}/portal/exhibitors/{w.space_a.public_id}/invitations",
                    json={"email": "vendedor@a.com", "permissions": ["publicacoes.publicar"]},
                    headers=auth(portal))
    assert r.status_code == 201
    code = mailer.last(MailKind.INVITATION, "vendedor@a.com").token
    from .test_painel_expositores import png  # noqa: F401 (fixture de imagem)
    c = browser(client.app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "criar",
        "name": "Vendedor", "password": PASSWORD, "password2": PASSWORD},
        follow_redirects=False)
    assert r.status_code in (200, 303)
    assert _reload(db, AppUser, email="vendedor@a.com").email_verified_at is not None
    token = login(client, "vendedor@a.com")
    assert _publish(client, w.space_a, token).status_code == 201


# =================================================== validade e expiração


def test_habilitacao_usa_o_fim_da_feira_e_sem_datas_fica_sem_validade(db):
    w = world(db)
    sem_datas = _novo_espaco(db, w, "Sem Datas", "EXP801")
    assert _reload(db, ExhibitorSpace, id=sem_datas.id).access_ends_at is None
    editions.set_fair_dates(db, w.edition, date(2026, 3, 15), date(2026, 3, 18))
    db.commit()
    com_datas = _novo_espaco(db, w, "Com Datas", "EXP802")
    s = _reload(db, ExhibitorSpace, id=com_datas.id)
    assert as_utc(s.access_ends_at) == validity.end_of_day(date(2026, 3, 18))
    kinds = list(db.scalars(select(ExhibitorSpaceEvent.kind).where(
        ExhibitorSpaceEvent.space_id == com_datas.id).order_by(ExhibitorSpaceEvent.id)))
    assert kinds[-2:] == [SpaceEventKind.HABILITADO, SpaceEventKind.VALIDADE_DEFINIDA]
    # Mudar as datas não altera o prazo já definido nem cria um para os antigos.
    editions.set_fair_dates(db, w.edition, date(2026, 3, 15), date(2026, 3, 25))
    db.commit()
    assert as_utc(_reload(db, ExhibitorSpace, id=com_datas.id).access_ends_at) == \
        validity.end_of_day(date(2026, 3, 18))
    assert _reload(db, ExhibitorSpace, id=sem_datas.id).access_ends_at is None


def test_expiracao_bloqueia_app_portal_e_equipe_mesmo_com_sessao_aberta(app, client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    vendedor, _ = staff(client, mailer, portal, w.space_a, "vendedor@a.com",
                        ["publicacoes.publicar"])
    dono_app = login(client, DONO_A)
    assert _publish(client, w.space_a, vendedor, "Antes do prazo").status_code == 201
    # Sessão de portal da API aberta antes do prazo (gestão da equipe).
    assert client.get(f"{API}/portal/exhibitors/{w.space_a.public_id}/team",
                      headers=auth(portal)).status_code == 200
    _expire_space(db, w.space_a)
    r = client.get(f"{API}/portal/exhibitors/{w.space_a.public_id}/team", headers=auth(portal))
    assert r.status_code == 403 and r.json()["error"]["code"] == "access_expired"
    for token in (dono_app, vendedor):
        r = _publish(client, w.space_a, token)
        assert r.status_code == 403 and r.json()["error"]["code"] == "access_expired"
        r = client.get(f"{API}/exhibitors/{w.space_a.public_id}/context", headers=auth(token))
        assert r.json()["error"]["code"] == "access_expired"


def test_expiracao_com_sessao_aberta_no_portal_web(app, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    dono_app = login(client, DONO_A)
    assert _publish(client, w.space_a, dono_app, "Antes do prazo").status_code == 201
    web = enter(app, DONO_A)  # sessão de portal web aberta antes do prazo
    assert web.get(f"/portal/e/{w.space_a.public_id}").status_code == 200
    _expire_space(db, w.space_a)
    # Portal web com a sessão já aberta: a próxima página é recusada.
    r = web.get(f"/portal/e/{w.space_a.public_id}", follow_redirects=False)
    assert r.headers["location"] == "/portal/empresas"
    assert "O acesso ao Painel dos Expositores expirou" in web.get("/portal/empresas").text
    # Login novo no portal: recusado, explicando a expiração.
    c = browser(app)
    r = c.post("/portal/entrar", data={"csrf": csrf(c, "/portal/entrar"),
                                       "email": DONO_A, "password": PASSWORD})
    assert r.status_code == 403 and "expirou" in r.text
    # Histórico preservado e funções de comprador intactas.
    assert db.scalar(select(func.count()).select_from(Publication)) == 1
    feed = client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).json()["items"]
    assert [p["title"] for p in feed] == ["Antes do prazo"]
    assert client.get(f"{API}/me", headers=auth(dono_app)).status_code == 200
    links = client.get(f"{API}/me/exhibitors", headers=auth(dono_app)).json()["exhibitors"]
    assert links[0]["access_expired"] is True and links[0]["access_ends_at"]


def test_expirado_suspenso_e_sem_permissao_sao_distintos(client, db, mailer):
    w = world(db)
    portal = owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    leitor, _ = staff(client, mailer, portal, w.space_a, "leitor@a.com", ["estatisticas.ver"])
    assert _publish(client, w.space_a, leitor).json()["error"]["code"] == "forbidden"
    _expire_space(db, w.space_a)
    assert _publish(client, w.space_a, leitor).json()["error"]["code"] == "access_expired"
    access.suspend_space(db, _reload(db, ExhibitorSpace, id=w.space_a.id), w.admin)
    db.commit()
    dono = login(client, DONO_A)
    assert _publish(client, w.space_a, dono).json()["error"]["code"] == "space_unavailable"


def test_convite_e_aceite_recusados_com_acesso_expirado(client, db, mailer):
    w = world(db)
    verified_account(client, mailer, "novo@a.com")
    inv = access.invite_owner(db, mailer, w.space_a, "novo@a.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "novo@a.com").token
    _expire_space(db, w.space_a)
    r = client.post(f"{API}/invitations/accept", json={"token": code},
                    headers=auth(login(client, "novo@a.com")))
    assert r.status_code == 403 and r.json()["error"]["code"] == "access_expired"
    assert _reload(db, ExhibitorInvitation, id=inv.id).accepted_at is None
    with pytest.raises(AccessError) as e:
        access.invite_owner(db, mailer, _reload(db, ExhibitorSpace, id=w.space_a.id),
                            "outro@a.com", w.admin)
    assert e.value.code == "access_expired"


def test_prorrogacao_pelo_painel_reabre_o_acesso(logged, client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    token = login(client, DONO_A)
    _expire_space(db, w.space_a, ago=timedelta(days=2))
    assert _publish(client, w.space_a, token).status_code == 403
    detalhe = url(w.edition, w.space_a.public_id)
    assert "Expirado" in logged.get(detalhe).text
    # Datas inválidas: no passado, ou além do limite.
    ontem = (validity.today_local() - timedelta(days=1)).isoformat()
    r = post(logged, f"{detalhe}/validade", acao="data", ate=ontem)
    assert "hoje ou uma data futura" in mensagem(logged, r)
    longe = (validity.today_local() + timedelta(days=400)).isoformat()
    r = post(logged, f"{detalhe}/validade", acao="data", ate=longe)
    assert "A validade pode ir até" in mensagem(logged, r)
    r = post(logged, f"{detalhe}/validade", acao="padrao")
    assert "Cadastre as datas da feira" in mensagem(logged, r)
    # Mais um mês: o acesso volta, para a mesma sessão do app.
    mes = (validity.today_local() + timedelta(days=30)).isoformat()
    r = post(logged, f"{detalhe}/validade", acao="data", ate=mes)
    assert "Acesso válido até" in mensagem(logged, r)
    assert _publish(client, w.space_a, token).status_code == 201
    evento = db.scalars(select(ExhibitorSpaceEvent).where(
        ExhibitorSpaceEvent.space_id == w.space_a.id,
        ExhibitorSpaceEvent.kind == SpaceEventKind.VALIDADE_DEFINIDA)).all()[-1]
    assert validity.last_valid_day(evento.access_ends_at) == date.fromisoformat(mes)


# ======================================================== isolamento


def test_validade_e_acesso_isolados_por_edicao(client, db, mailer):
    w = world(db)
    owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    e27 = editions.create_edition(db, slug="abcasa-2027", name="ABCasa 2027", created_by=w.admin)
    ex27 = Exhibitor(revision_id=e27.revisions[0].id, name="EMPRESA A", external_code="EXP001")
    db.add(ex27)
    db.flush()
    s27 = access.create_space(db, e27, "Empresa A", w.admin)
    access.link_exhibitor(db, s27, ex27, w.admin)
    access.enable_space(db, s27, w.admin)
    db.commit()
    token = login(client, DONO_A)
    # O acesso de 2026 não dá acesso automático a 2027.
    r = client.get(f"{API}/exhibitors/{s27.public_id}/context", headers=auth(token))
    assert r.status_code == 404
    access.invite_owner(db, mailer, _reload(db, ExhibitorSpace, id=s27.id), DONO_A, w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, DONO_A).token
    assert client.post(f"{API}/invitations/accept", json={"token": code},
                       headers=auth(token)).status_code == 200
    # 2026 expira; 2027 continua.
    _expire_space(db, w.space_a)
    assert _publish(client, w.space_a, token).json()["error"]["code"] == "access_expired"
    assert _publish(client, s27, token).status_code == 201
    links = {x["edition"]: x for x in client.get(
        f"{API}/me/exhibitors", headers=auth(token)).json()["exhibitors"]}
    assert links["abcasa-2026"]["access_expired"] is True
    assert links["abcasa-2027"]["access_expired"] is False


def test_tela_do_admin_mostra_associacao_validade_e_entrega(logged, db, app):
    w = world(db)
    inicio = validity.today_local() + timedelta(days=10)
    fim = inicio + timedelta(days=3)
    editions.set_fair_dates(db, w.edition, inicio, fim)
    db.commit()
    space = _novo_espaco(db, w)
    pagina = logged.get(url(w.edition, space.public_id)).text
    esperado = f"até {fim.strftime('%d/%m/%Y')} às 23:59"
    assert "Associado a um expositor cadastrado" in pagina
    assert esperado in pagina
    assert 'name="entrega" value="email"' in pagina
    assert 'name="entrega" value="manual"' in pagina
    assert esperado in logged.get(url(w.edition)).text


def test_feira_ja_encerrada_habilita_ja_expirado(logged, db):
    """Habilitar depois do fim da feira aplica o padrão real (já vencido):
    o acesso nasce expirado e o painel pede a prorrogação, em vez de
    deixar o acesso sem prazo."""
    w = world(db)
    editions.set_fair_dates(db, w.edition, date(2026, 3, 15), date(2026, 3, 18))
    db.commit()
    space = _novo_espaco(db, w)
    pagina = logged.get(url(w.edition, space.public_id)).text
    assert "Expirado" in pagina and "prorrogue a validade" in pagina
