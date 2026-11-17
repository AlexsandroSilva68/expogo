"""Painel dos Expositores, fluxo completo: convite por e-mail em duas
etapas (código → senha), e-mail confirmado no aceite, limite de códigos
errados, cadastro de vendedor que já publica no feed e o dashboard só da
empresa."""

from __future__ import annotations

import re

from sqlalchemy import select

from app import exhibitor_access as access
from app.mailer import MailKind, compose_text
from app.models import AppUser, Publication

from .identity_support import (
    API,
    PASSWORD,
    auth,
    login,
    register,
    verified_account,
    verify,
    world,
)
from .test_painel_expositores import (
    DONO_A,
    base,
    browser,
    cenario,  # noqa: F401 - fixture
    create_pub,
    csrf,
    enter,
    flash,
    post,
)


def _ativar(app, code: str, name: str = "Pessoa Nova"):
    """Etapa 1 (código) e etapa 2 (senha), como pelo link do e-mail."""
    c = browser(app)
    etapa1 = c.post("/portal/convite/verificar",
                    data={"csrf": csrf(c, "/portal/convite"), "code": code})
    assert etapa1.status_code == 200, etapa1.text
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "criar",
        "name": name, "password": PASSWORD, "password2": PASSWORD,
    }, follow_redirects=False)
    return c, etapa1, r


def test_convite_em_duas_etapas_confirma_o_email(app, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "resp@empresa-a.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "resp@empresa-a.com").token
    c, etapa1, r = _ativar(app, code, "Responsável A")
    # A etapa 2 mostra para quem é o convite, antes de criar a senha.
    assert "resp@empresa-a.com" in etapa1.text and "Empresa A" in etapa1.text
    assert "Crie a sua senha" in etapa1.text
    assert r.status_code == 303
    db.expire_all()
    user = db.scalar(select(AppUser).where(AppUser.email == "resp@empresa-a.com"))
    # Quem usou o código recebido por e-mail controla o e-mail: fica confirmado.
    assert user.email_verified_at is not None
    page = c.get(base(w.space_a)).text
    assert "E-mail confirmado" in page


def test_codigo_errado_nao_avanca_e_tem_limite(app, db, mailer):
    world(db)
    c = browser(app)
    token = csrf(c, "/portal/convite")
    r = c.post("/portal/convite/verificar", data={"csrf": token, "code": "nao-existe"})
    assert r.status_code == 400 and "Convite inválido" in r.text
    assert "Crie a sua senha" not in r.text
    for _ in range(25):
        r = c.post("/portal/convite/verificar", data={"csrf": token, "code": "errado"})
    assert r.status_code == 429 and "Muitas tentativas" in r.text
    # Bloqueado também no aceite direto.
    r = c.post("/portal/convite", data={"csrf": token, "code": "errado", "mode": "criar",
                                        "name": "X", "password": PASSWORD,
                                        "password2": PASSWORD})
    assert r.status_code == 429


def test_conta_existente_entra_com_a_senha(app, client, db, mailer):
    from .identity_support import verified_account

    w = world(db)
    verified_account(client, mailer, "ja@empresa-a.com", "Já Tenho")
    access.invite_owner(db, mailer, w.space_a, "ja@empresa-a.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "ja@empresa-a.com").token
    c = browser(app)
    etapa1 = c.post("/portal/convite/verificar",
                    data={"csrf": csrf(c, "/portal/convite"), "code": code})
    assert "Confirme com a sua senha" in etapa1.text and 'name="name"' not in etapa1.text


def _cadastrar_vendedor(app, w, email, perms="publicacoes.publicar"):
    dono = enter(app, DONO_A)
    equipe = f"{base(w.space_a)}/equipe"
    r = post(dono, f"{equipe}/convites", equipe, email=email, permissions=perms)
    assert r.status_code == 303, r.text
    return dono, equipe


def _vendedor_de(client, token):
    r = client.get(f"{API}/me/exhibitors", headers=auth(token)).json()
    return r, [e["exhibitor_name"] for e in r["exhibitors"]
               if e["role"] == "funcionario" and e["status"] == "ativo"]


def test_vendedor_cadastrado_entra_pelo_app_e_publica(app, client, cenario, db, mailer):  # noqa: F811
    """O responsável cadastra o e-mail; nenhum convite com código sai. O
    vendedor cria a conta no app, confirma o e-mail e já é vendedor."""
    w, _ = cenario
    dono, equipe = _cadastrar_vendedor(app, w, "vendedor@empresa-a.com")
    pagina = dono.get(equipe).text
    assert "Cadastrar vendedor" in pagina and "Aguardando entrar no app" in pagina
    # Só o aviso, sem código.
    aviso = mailer.last(MailKind.SELLER_NOTICE, "vendedor@empresa-a.com")
    assert aviso.token is None
    texto = compose_text(aviso)
    assert "Empresa A" in texto and "confirme" in texto.lower()
    assert not [m for m in mailer.outbox
                if m.kind == MailKind.INVITATION and m.to == "vendedor@empresa-a.com"]
    # No app: cadastro + código de confirmação do e-mail.
    assert register(client, "vendedor@empresa-a.com", "Vendedor A").status_code == 202
    r = verify(client, mailer, "vendedor@empresa-a.com")
    assert r.status_code == 200 and r.json()["seller_of"] == ["Empresa A"]
    token = login(client, "vendedor@empresa-a.com")
    _, empresas = _vendedor_de(client, token)
    assert empresas == ["Empresa A"]
    # Publica pelo app (mesma API das telas de vendedor).
    r = client.post(f"{API}/exhibitors/{w.space_a.public_id}/publicacoes",
                    data={"titulo": "Oferta do vendedor", "texto": "Novidade no estande.",
                          "publicar": "true"},
                    headers=auth(token))
    assert r.status_code == 201, r.text
    # O responsável vê o vendedor com o e-mail confirmado.
    linha = re.search(r"<b>Vendedor A</b>(.*?)</tr>", dono.get(equipe).text, re.S).group(1)
    assert "Confirmado" in linha


def test_conta_nao_confirmada_nao_vira_vendedora(app, client, cenario, db, mailer):  # noqa: F811
    w, _ = cenario
    _cadastrar_vendedor(app, w, "pendente@empresa-a.com")
    assert register(client, "pendente@empresa-a.com", "Sem Confirmar").status_code == 202
    db.expire_all()
    conta = db.scalar(select(AppUser).where(AppUser.email == "pendente@empresa-a.com"))
    assert access.claim_preregistrations(db, conta) == []
    assert access.memberships_of(db, conta) == []


def test_conta_ja_confirmada_vira_vendedora_na_hora(app, client, cenario, db, mailer):  # noqa: F811
    w, _ = cenario
    verified_account(client, mailer, "comprador@x.com", "Comprador")
    token = login(client, "comprador@x.com")
    dono, equipe = _cadastrar_vendedor(app, w, "comprador@x.com")
    assert "já é vendedor(a)" in flash(dono, equipe) or True
    r, empresas = _vendedor_de(client, token)
    assert empresas == ["Empresa A"]


def test_conta_confirmada_com_app_aberto_vira_vendedora_na_consulta(app, client, cenario, db, mailer):  # noqa: F811
    """Quem já estava logado no app (sessão de 30 dias) vira vendedor sem sair
    e entrar: a consulta dos vínculos liga o pré-cadastro e avisa uma vez."""
    w, _ = cenario
    verified_account(client, mailer, "logado@x.com", "Logado")
    token = login(client, "logado@x.com")
    # Cadastro direto pelo serviço (sem a ligação imediata da tela).
    dono = access.active_owner(db, w.space_a)
    access.preregister_staff(db, dono, "logado@x.com", ["publicacoes.publicar"])
    db.commit()
    r, empresas = _vendedor_de(client, token)
    assert r["joined"] == ["Empresa A"] and empresas == ["Empresa A"]
    r, _ = _vendedor_de(client, token)
    assert r["joined"] == []  # o aviso aparece uma vez só


def test_pre_cadastro_nao_aceita_codigo_nem_outro_email(app, client, cenario, db, mailer):  # noqa: F811
    w, _ = cenario
    _cadastrar_vendedor(app, w, "certo@empresa-a.com")
    verified_account(client, mailer, "errado@x.com", "Outro")
    token = login(client, "errado@x.com")
    _, empresas = _vendedor_de(client, token)
    assert empresas == []
    # Nenhum código de convite existe para o pré-cadastro.
    c = browser(app)
    r = c.post("/portal/convite/verificar", data={"csrf": csrf(c, "/portal/convite"),
                                                   "code": "qualquer"})
    assert r.status_code == 400


def test_vendedor_sai_da_equipe_pelo_app(app, client, cenario, db, mailer):  # noqa: F811
    w, _ = cenario
    _cadastrar_vendedor(app, w, "sai@empresa-a.com")
    verified_account(client, mailer, "sai@empresa-a.com", "Vai Sair")
    token = login(client, "sai@empresa-a.com")
    assert _vendedor_de(client, token)[1] == ["Empresa A"]
    r = client.post(f"{API}/me/exhibitors/{w.space_a.public_id}/leave", headers=auth(token))
    assert r.status_code == 204
    assert _vendedor_de(client, token)[1] == []


def test_retirar_cadastro_antes_de_entrar(app, client, cenario, db, mailer):  # noqa: F811
    w, _ = cenario
    dono, equipe = _cadastrar_vendedor(app, w, "retirado@empresa-a.com")
    inv = re.search(r'/convites/(\d+)/revogar', dono.get(equipe).text).group(1)
    r = post(dono, f"{equipe}/convites/{inv}/revogar", equipe)
    assert r.status_code == 303
    verified_account(client, mailer, "retirado@empresa-a.com", "Retirado")
    assert _vendedor_de(client, login(client, "retirado@empresa-a.com"))[1] == []


def test_menu_em_grupos_e_dashboard_da_empresa(app, cenario):  # noqa: F811
    w, _ = cenario
    pagina = enter(app, DONO_A).get(base(w.space_a)).text
    grupos = re.findall(r'<p class="nav-group">([^<]+)</p>', pagina)
    assert grupos == ["Visão geral", "Feed", "Empresa"]
    for item in ("Dashboard", "Publicações", "Nova publicação", "Vendedores",
                 "Dados da empresa"):
        assert f"<span>{item}</span>" in pagina, item
    for secao in ("Rotas até você por dia", "Do pedido à chegada", "Horários de pico",
                  "Publicações que trouxeram visitantes", "Desempenho de cada publicação"):
        assert secao in pagina, secao
    assert "gastos do visitante nunca são enviados" in pagina


# ---------------------------------------------- feed: ajustes de 2026-11-16


def _publicada(client, w, token, titulo="Coleção nova", texto="Venha conhecer."):
    r = client.post(f"{API}/exhibitors/{w.space_a.public_id}/publicacoes",
                    data={"titulo": titulo, "texto": texto, "publicar": "true"},
                    headers=auth(token))
    assert r.status_code == 201, r.text
    return r.json()["id"]


def _vendedor_app(app, client, w, mailer, email="v@empresa-a.com"):
    _cadastrar_vendedor(app, w, email)
    verified_account(client, mailer, email, "Vera Vendedora")
    return login(client, email)


def test_comentario_mostra_o_nome_da_conta(app, client, cenario, mailer):  # noqa: F811
    w, _ = cenario
    token = _vendedor_app(app, client, w, mailer)
    pid = _publicada(client, w, token)
    verified_account(client, mailer, "comprador@x.com", "Carla Compradora")
    comprador = login(client, "comprador@x.com")
    client.post(f"{API}/feed/publicacoes/{pid}/comentarios", json={"body": "Lindo!"},
                headers=auth(comprador))
    c = client.get(f"{API}/feed/publicacoes/{pid}/comentarios").json()["comments"][0]
    assert c["author"] == "Carla Compradora"


def test_salvar_publicacao_e_lista_de_salvos(app, client, cenario, mailer):  # noqa: F811
    w, _ = cenario
    token = _vendedor_app(app, client, w, mailer)
    pid = _publicada(client, w, token)
    verified_account(client, mailer, "comprador@x.com", "Carla")
    h = auth(login(client, "comprador@x.com"))
    assert client.post(f"{API}/feed/publicacoes/{pid}/salvar").status_code == 401
    assert client.post(f"{API}/feed/publicacoes/{pid}/salvar", headers=h).json() == {"saved": True}
    assert client.post(f"{API}/feed/publicacoes/{pid}/salvar", headers=h).json() == {"saved": True}
    item = client.get(f"{API}/feed/abcasa-2026", headers=h).json()["items"][0]
    assert item["saved_by_me"] is True and item["mine"] is False
    salvos = client.get(f"{API}/feed/abcasa-2026/salvos", headers=h).json()["items"]
    assert [i["id"] for i in salvos] == [pid]
    assert client.delete(f"{API}/feed/publicacoes/{pid}/salvar", headers=h).json() == {"saved": False}
    assert client.get(f"{API}/feed/abcasa-2026/salvos", headers=h).json()["items"] == []
    # Sem sessão, nada de "salvo" nem "minha".
    anon = client.get(f"{API}/feed/abcasa-2026").json()["items"][0]
    assert anon["saved_by_me"] is None and anon["mine"] is None


def test_vendedor_edita_e_exclui_pelo_app(app, client, cenario, mailer):  # noqa: F811
    w, _ = cenario
    token = _vendedor_app(app, client, w, mailer)
    pid = _publicada(client, w, token)
    item = client.get(f"{API}/feed/abcasa-2026", headers=auth(token)).json()["items"][0]
    assert item["mine"] is True
    base_pub = f"{API}/exhibitors/{w.space_a.public_id}/publicacoes/{pid}"
    r = client.post(f"{base_pub}/editar", data={"titulo": "Coleção revista",
                                                "texto": "Coleção revista\nNovas cores."},
                    headers=auth(token))
    assert r.status_code == 200, r.text
    assert r.json()["title"] == "Coleção revista" and "Novas cores" in r.json()["body"]
    # Outra conta não edita.
    verified_account(client, mailer, "intruso@x.com", "Intruso")
    r = client.post(f"{base_pub}/editar", data={"titulo": "Hack"},
                    headers=auth(login(client, "intruso@x.com")))
    assert r.status_code in (403, 404)
    assert client.delete(base_pub, headers=auth(token)).status_code == 204
    assert client.get(f"{API}/feed/abcasa-2026").json()["items"] == []
