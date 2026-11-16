"""Painel dos Expositores, fluxo completo: convite por e-mail em duas
etapas (código → senha), e-mail confirmado no aceite, limite de códigos
errados, cadastro de vendedor que já publica no feed e o dashboard só da
empresa."""

from __future__ import annotations

import re

from sqlalchemy import select

from app import exhibitor_access as access
from app.mailer import MailKind
from app.models import AppUser, Publication

from .identity_support import PASSWORD, world
from .test_painel_expositores import (
    DONO_A,
    base,
    browser,
    cenario,  # noqa: F401 - fixture
    create_pub,
    csrf,
    enter,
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


def test_vendedor_cadastrado_confirma_email_e_publica(app, cenario, db, mailer):  # noqa: F811
    w, _ = cenario
    dono = enter(app, DONO_A)
    equipe = f"{base(w.space_a)}/equipe"
    pagina = dono.get(equipe).text
    assert "Cadastrar vendedor" in pagina and "Vendedores" in pagina
    r = post(dono, f"{equipe}/convites", equipe, email="vendedor@empresa-a.com",
             permissions="publicacoes.publicar")
    assert r.status_code == 303
    mensagem = mailer.last(MailKind.INVITATION, "vendedor@empresa-a.com")
    assert mensagem.data["role"] == "funcionario"
    vendedor, _, r = _ativar(app, mensagem.token, "Vendedor A")
    assert r.status_code == 303
    db.expire_all()
    conta = db.scalar(select(AppUser).where(AppUser.email == "vendedor@empresa-a.com"))
    assert conta.email_verified_at is not None
    # O vendedor já publica no feed e só vê o que pode usar.
    inicio = vendedor.get(base(w.space_a)).text
    assert "Nova publicação" in inicio and "Vendedores" not in inicio
    pid = create_pub(vendedor, w.space_a, title="Oferta do vendedor")
    r = post(vendedor, f"{base(w.space_a)}/publicacoes/{pid}/publicar",
             f"{base(w.space_a)}/publicacoes/{pid}")
    assert r.status_code == 303
    db.expire_all()
    assert db.scalar(select(Publication).where(Publication.public_id == pid)).status.value == "publicada"
    # O responsável vê o vendedor com o e-mail confirmado.
    linha = re.search(r"<b>Vendedor A</b>(.*?)</tr>", dono.get(equipe).text, re.S).group(1)
    assert "Confirmado" in linha


def test_reenviar_convite_do_vendedor(app, cenario, mailer):  # noqa: F811
    w, _ = cenario
    dono = enter(app, DONO_A)
    equipe = f"{base(w.space_a)}/equipe"
    post(dono, f"{equipe}/convites", equipe, email="v2@empresa-a.com",
         permissions="publicacoes.publicar")
    primeiro = mailer.last(MailKind.INVITATION, "v2@empresa-a.com").token
    assert "Reenviar" in dono.get(equipe).text
    post(dono, f"{equipe}/convites", equipe, email="v2@empresa-a.com",
         permissions="publicacoes.publicar")
    segundo = mailer.last(MailKind.INVITATION, "v2@empresa-a.com").token
    assert segundo != primeiro
    # O código anterior deixou de valer.
    c = browser(app)
    r = c.post("/portal/convite/verificar", data={"csrf": csrf(c, "/portal/convite"),
                                                   "code": primeiro})
    assert r.status_code == 400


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
