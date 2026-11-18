"""Publicações do vendedor pelo aplicativo e envio de e-mail por SMTP.

As regras de publicação são as do portal (`app/publications.py`); aqui se
confere que a API do app as aplica: sessão `mobile` de conta verificada,
vínculo ativo, permissão de cada vínculo, isolamento entre empresas e
transação única na criação (publicação, imagens e publicação no feed).
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select

from app.access_errors import AccessError
from app.config import ConfigError, Settings
from app.mailer import MailKind, OutgoingEmail, SmtpConfig, SmtpMailer, compose_text
from app.models import Publication

from .identity_support import API, auth, login, owner_with_portal, reader, staff, world
from .test_painel_expositores import png

DONO_A = "dono@empresa-a.com"
DONO_B = "dono@empresa-b.com"


@pytest.fixture
def cenario(client, db, mailer):
    w = world(db)
    portal_a = owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    owner_with_portal(client, db, mailer, w, w.space_b, DONO_B)
    return w, portal_a, login(client, DONO_A)


def url(space) -> str:
    return f"{API}/exhibitors/{space.public_id}/publicacoes"


def create(client, space, token, *, title="Coleção de verão", publicar=False, images=()):
    files = [("imagens", (f"f{i}.png", data, "image/png")) for i, data in enumerate(images)]
    return client.post(url(space), headers=auth(token),
                       data={"titulo": title, "texto": "No estande A-12.",
                             "publicar": "true" if publicar else "false"},
                       files=files or None)


def count(db) -> int:
    db.expire_all()
    return db.scalar(select(func.count()).select_from(Publication))


# ------------------------------------------------------------- publicação


def test_responsavel_publica_com_foto_e_aparece_no_feed(client, db, cenario):
    w, _, mobile = cenario
    r = create(client, w.space_a, mobile, publicar=True, images=[png(8, 6)])
    assert r.status_code == 201, r.text
    body = r.json()
    assert body["status"] == "publicada" and body["images"] == 1 and body["mine"]
    feed = client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).json()["items"]
    assert [i["id"] for i in feed] == [body["id"]]
    assert feed[0]["images"][0]["width"] == 8


def test_rascunho_nao_vai_ao_feed_e_depois_publica_e_retira(client, cenario):
    w, _, mobile = cenario
    pid = create(client, w.space_a, mobile).json()["id"]
    assert client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).json()["items"] == []
    r = client.post(f"{url(w.space_a)}/{pid}/publicar", headers=auth(mobile))
    assert r.status_code == 200 and r.json()["status"] == "publicada"
    r = client.post(f"{url(w.space_a)}/{pid}/retirar", headers=auth(mobile))
    assert r.json()["status"] == "retirada"
    assert client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).json()["items"] == []
    assert client.delete(f"{url(w.space_a)}/{pid}", headers=auth(mobile)).status_code == 204
    assert client.get(url(w.space_a), headers=auth(mobile)).json()["items"] == []


def test_imagem_invalida_desfaz_tudo(client, db, cenario):
    w, _, mobile = cenario
    before = count(db)
    r = create(client, w.space_a, mobile, publicar=True, images=[b"nao e imagem"])
    assert r.status_code == 422 and r.json()["error"]["code"] == "invalid_image"
    assert count(db) == before


def test_vendedor_ve_e_gerencia_so_as_proprias(client, mailer, cenario):
    w, portal_a, mobile = cenario
    vendedor, _ = staff(client, mailer, portal_a, w.space_a, "vendedor@empresa-a.com",
                        ["publicacoes.publicar"])
    do_dono = create(client, w.space_a, mobile, publicar=True).json()["id"]
    minha = create(client, w.space_a, vendedor, title="Oferta do vendedor").json()["id"]
    lista = client.get(url(w.space_a), headers=auth(vendedor)).json()
    assert lista["can_create"] and [i["id"] for i in lista["items"]] == [minha]
    r = client.post(f"{url(w.space_a)}/{do_dono}/retirar", headers=auth(vendedor))
    assert r.status_code == 403
    # O responsável (publicacoes.gerir) vê as duas.
    todas = client.get(url(w.space_a), headers=auth(mobile)).json()["items"]
    assert {i["id"] for i in todas} == {do_dono, minha}


def test_funcionario_sem_permissao_de_publicar_nao_cria(client, db, mailer, cenario):
    w, portal_a, _ = cenario
    leitor, _ = staff(client, mailer, portal_a, w.space_a, "leitor@empresa-a.com",
                      ["estatisticas.ver"])
    before = count(db)
    r = create(client, w.space_a, leitor)
    assert r.status_code == 403
    assert count(db) == before
    assert client.get(url(w.space_a), headers=auth(leitor)).json()["can_create"] is False


def test_outra_empresa_responde_404(client, cenario):
    w, _, mobile = cenario
    assert create(client, w.space_b, mobile).status_code == 404
    assert client.get(url(w.space_b), headers=auth(mobile)).status_code == 404


def test_sessao_do_portal_e_sem_sessao_sao_recusadas(client, cenario):
    w, portal_a, _ = cenario
    r = create(client, w.space_a, portal_a)
    assert r.status_code == 403 and r.json()["error"]["code"] == "wrong_session_purpose"
    assert client.get(url(w.space_a)).status_code == 401


def test_meus_vinculos_mostram_a_permissao_de_publicar(client, cenario):
    _, _, mobile = cenario
    links = client.get(f"{API}/me/exhibitors", headers=auth(mobile)).json()["exhibitors"]
    assert links[0]["edition"] == "abcasa-2026"
    assert "publicacoes.publicar" in links[0]["permissions"]


# ------------------------------------------------------------------- SMTP


def _settings(**smtp) -> Settings:
    return Settings(database_url="sqlite://", secret_key="x" * 40, storage_dir="/tmp/x",
                    smtp=SmtpConfig(**smtp) if smtp else None)


def test_configuracao_smtp_valida_e_senha_fora_do_repr():
    s = _settings(host="smtp.gmail.com", port=587, user="a@b.com", password="segredo")
    assert "segredo" not in repr(s)
    with pytest.raises(ConfigError):
        _settings(host="smtp.gmail.com", port=587, user="a@b.com", password="")
    with pytest.raises(ConfigError):
        _settings(host="h", port=1, user="u", password="p", security="nada")


def test_texto_dos_emails_leva_o_codigo_e_o_link():
    verify = compose_text(OutgoingEmail(MailKind.VERIFY_EMAIL, "a@b.com", "TOKEN123"))
    assert "TOKEN123" in verify and "24 horas" in verify
    invite = compose_text(
        OutgoingEmail(MailKind.INVITATION, "a@b.com", "CONV",
                      {"exhibitor": "Empresa A", "role": "funcionario"}),
        "https://painel.exemplo/portal")
    assert "Empresa A" in invite and "https://painel.exemplo/portal/convite#t=CONV" in invite


def test_html_dos_emails_escapa_dados_e_leva_o_botao_do_convite():
    from app.mailer import compose_html
    invite = compose_html(
        OutgoingEmail(MailKind.INVITATION, "a@b.com", "CONV",
                      {"exhibitor": "<b>Empresa</b> & Cia", "role": "responsavel"}),
        "https://painel.exemplo/portal")
    assert "&lt;b&gt;Empresa&lt;/b&gt; &amp; Cia" in invite and "<b>Empresa" not in invite
    assert 'href="https://painel.exemplo/portal/convite#t=CONV"' in invite
    assert "Ativar meu acesso" in invite
    sem_logo = compose_html(OutgoingEmail(MailKind.RESET_PASSWORD, "a@b.com", "R1"),
                            with_logo=False)
    assert "cid:" not in sem_logo and "R1" in sem_logo


class _FakeSmtp:
    sent: list = []
    fail = False

    def __init__(self, host, port, timeout=None, **_):
        self.calls = [("connect", host, port)]

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False

    def starttls(self, context=None):
        self.calls.append(("starttls",))

    def login(self, user, password):
        if _FakeSmtp.fail:
            import smtplib
            raise smtplib.SMTPAuthenticationError(535, b"bad")
        self.calls.append(("login", user))

    def send_message(self, mail):
        _FakeSmtp.sent.append(mail)


def test_smtp_envia_e_falha_vira_503_sem_detalhes(monkeypatch):
    import smtplib

    monkeypatch.setattr(smtplib, "SMTP", _FakeSmtp)
    _FakeSmtp.sent, _FakeSmtp.fail = [], False
    mailer = SmtpMailer(SmtpConfig("smtp.gmail.com", 587, "conta@gmail.com", "senha-app"))
    mailer.send(OutgoingEmail(MailKind.VERIFY_EMAIL, "comprador@x.com", "COD"))
    mail = _FakeSmtp.sent[0]
    assert mail["To"] == "comprador@x.com" and mail["From"] == "conta@gmail.com"
    assert "COD" in mail.get_body(("plain",)).get_content()
    # A versão em HTML, com a logo embutida (cid) e o código em destaque.
    html_part = mail.get_body(("html",)).get_content()
    assert "COD" in html_part and "cid:expogo-logo" in html_part
    imagens = [p for p in mail.walk() if p.get_content_type() == "image/png"]
    assert len(imagens) == 1 and imagens[0]["Content-ID"] == "<expogo-logo>"
    _FakeSmtp.fail = True
    with pytest.raises(AccessError) as error:
        mailer.send(OutgoingEmail(MailKind.VERIFY_EMAIL, "comprador@x.com", "COD"))
    assert error.value.status == 503 and "senha-app" not in error.value.message


def test_publicacao_feita_pelo_app_se_edita_tambem_no_portal(app, client, db, mailer, cenario):
    """A publicação criada pelo celular (pelo responsável ou por um vendedor)
    aparece no Painel dos Expositores e o responsável a edita por lá."""
    from .test_painel_expositores import base, enter, post

    w, portal_a, mobile = cenario
    vendedor, _ = staff(client, mailer, portal_a, w.space_a, "vendedor@empresa-a.com",
                        ["publicacoes.publicar"])
    do_dono = create(client, w.space_a, mobile, title="Do app pelo dono", publicar=True).json()
    do_vendedor = create(client, w.space_a, vendedor, title="Do app pelo vendedor",
                         publicar=True).json()
    web = enter(app, DONO_A)
    lista = web.get(f"{base(w.space_a)}/publicacoes").text
    assert "Do app pelo dono" in lista and "Do app pelo vendedor" in lista
    for pub in (do_dono, do_vendedor):
        pagina = f"{base(w.space_a)}/publicacoes/{pub['id']}"
        html = web.get(pagina).text
        assert 'name="body"' in html and " disabled" not in html.split('name="body"')[1][:200]
        r = post(web, f"{pagina}/salvar", pagina, title="Editado no painel",
                 body="Legenda nova pelo painel.")
        assert r.status_code == 303, r.text
    db.expire_all()
    titulos = set(db.scalars(select(Publication.title)))
    assert titulos == {"Editado no painel"}
