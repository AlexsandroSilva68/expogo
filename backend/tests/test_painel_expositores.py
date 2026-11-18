"""Painel dos Expositores: portal web, publicações, feed e métricas.

Pelas rotas HTTP reais (portal HTML com CSRF, API do feed e das
métricas), conferindo o estado gravado. Os serviços de acesso (convites,
vínculos, permissões) já têm testes próprios (F6.1/F6.2); aqui se confere
o que o painel acrescenta e o isolamento entre empresas.
"""

from __future__ import annotations

import re
import struct
import uuid
import zlib
from datetime import timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select

from app import exhibitor_access as access
from app.mailer import MailKind, UnconfiguredMailer
from app.models import (
    MetricEvent,
    Publication,
    PublicationEvent,
    PublicationImage,
    PublicationStatus,
    UserSession,
    utcnow,
)
from app.publications import image_storage

from .conftest import csrf_from
from .identity_support import (
    API,
    PASSWORD,
    auth,
    login,
    owner_with_portal,
    portal_login,
    reader,
    staff,
    verified_account,
    world,
)

DONO_A = "dono@empresa-a.com"
DONO_B = "dono@empresa-b.com"


def png(w: int = 4, h: int = 3) -> bytes:
    raw = b"".join(b"\x00" + b"\x10\x20\x30" * w for _ in range(h))

    def chunk(kind: bytes, data: bytes) -> bytes:
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def browser(app) -> TestClient:
    return TestClient(app, base_url="http://testserver")


def csrf(c: TestClient, path: str) -> str:
    return csrf_from(c.get(path).text)


def enter(app, email: str) -> TestClient:
    c = browser(app)
    r = c.post("/portal/entrar", data={"csrf": csrf(c, "/portal/entrar"), "email": email,
                                       "password": PASSWORD}, follow_redirects=False)
    assert r.status_code == 303, r.text
    return c


def post(c: TestClient, path: str, form_page: str, **data):
    data = {k: v for k, v in data.items()}
    return c.post(path, data={"csrf": csrf(c, form_page), **data}, follow_redirects=False)


def flash(c: TestClient, url: str) -> str:
    page = c.get(url).text
    m = re.search(r'<p class="flash[^"]*"[^>]*>([^<]+)</p>', page)
    return m.group(1) if m else ""


@pytest.fixture
def cenario(client, db, mailer):
    w = world(db)
    token_a = owner_with_portal(client, db, mailer, w, w.space_a, DONO_A)
    owner_with_portal(client, db, mailer, w, w.space_b, DONO_B)
    return w, token_a


def base(space) -> str:
    return f"/portal/e/{space.public_id}"


def create_pub(c, space, title="Lançamento de verão", body="Coleção nova no estande."):
    r = post(c, f"{base(space)}/publicacoes", f"{base(space)}/publicacoes/nova",
             title=title, body=body)
    assert r.status_code == 303, r.text
    return r.headers["location"].rsplit("/", 1)[1]


# ------------------------------------------------------- acesso e convite


def test_login_exige_csrf_e_leva_a_empresa(app, cenario):
    w, _ = cenario
    c = browser(app)
    sem = c.post("/portal/entrar", data={"email": DONO_A, "password": PASSWORD},
                 follow_redirects=False)
    assert sem.status_code in (303, 422)  # sem CSRF não entra
    assert "portal_token" not in str(c.cookies)
    c = enter(app, DONO_A)
    r = c.get("/portal/empresas", follow_redirects=False)
    assert r.headers["location"] == base(w.space_a)
    page = c.get(base(w.space_a))
    assert page.status_code == 200 and "Rotas solicitadas" in page.text
    assert page.headers["cache-control"] == "no-store"


def test_sem_sessao_vai_para_o_login(app, cenario):
    w, _ = cenario
    r = browser(app).get(base(w.space_a), follow_redirects=False)
    assert r.status_code == 303 and r.headers["location"] == "/portal/entrar"


def test_convite_do_administrador_cria_a_conta_e_entra(app, client, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "novo@empresa-a.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "novo@empresa-a.com").token
    c = browser(app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "criar",
        "name": "Nova Responsável", "password": PASSWORD, "password2": PASSWORD,
    }, follow_redirects=False)
    assert r.status_code == 303, r.text
    assert c.get("/portal/empresas", follow_redirects=False).headers["location"] == base(w.space_a)
    # Uso único: o mesmo código não serve de novo.
    again = browser(app)
    r2 = again.post("/portal/convite", data={
        "csrf": csrf(again, "/portal/convite"), "code": code, "mode": "entrar",
        "email": "novo@empresa-a.com", "password": PASSWORD,
    })
    assert r2.status_code == 400 and "inválido" in r2.text


def test_convite_de_outro_email_e_recusado(app, client, db, mailer):
    w = world(db)
    access.invite_owner(db, mailer, w.space_a, "certo@empresa-a.com", w.admin)
    db.commit()
    code = mailer.last(MailKind.INVITATION, "certo@empresa-a.com").token
    verified_account(client, mailer, "outro@x.com")
    c = browser(app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "entrar",
        "email": "outro@x.com", "password": PASSWORD})
    assert r.status_code == 403 and "outro e-mail" in r.text


def test_cadastro_de_vendedor_sem_email_configurado_nao_mostra_codigo(app, cenario, db):
    """Sem provedor de e-mail, o vendedor é cadastrado do mesmo jeito (o
    pré-cadastro não entrega código nenhum); a tela pede para avisá-lo."""
    w, _ = cenario
    app.state.mailer = UnconfiguredMailer()
    c = enter(app, DONO_A)
    r = c.post(f"{base(w.space_a)}/equipe/convites", data={
        "csrf": csrf(c, f"{base(w.space_a)}/equipe"), "email": "vendedor@a.com",
        "permissions": ["publicacoes.publicar"]}, follow_redirects=False)
    assert r.status_code == 303
    pagina = c.get(f"{base(w.space_a)}/equipe").text
    assert "Avise a pessoa para entrar no aplicativo" in pagina
    assert "Aguardando entrar no app" in pagina
    assert 'id="invite-code"' not in pagina


def test_vendedor_sem_gestao_nao_acessa_a_equipe(app, cenario, client, mailer):
    w, token_a = cenario
    staff(client, mailer, token_a, w.space_a, "v@a.com", ["publicacoes.publicar"])
    v = enter(app, "v@a.com")
    r = v.get(f"{base(w.space_a)}/equipe", follow_redirects=False)
    assert r.status_code == 303 and r.headers["location"] == "/portal/empresas"


def test_funcionario_sem_permissao_nao_entra_no_portal(app, cenario, client, mailer):
    w, token_a = cenario
    staff(client, mailer, token_a, w.space_a, "zero@a.com", [])
    c = browser(app)
    r = c.post("/portal/entrar", data={"csrf": csrf(c, "/portal/entrar"),
                                       "email": "zero@a.com", "password": PASSWORD})
    assert r.status_code == 403


def test_isolamento_entre_empresas(app, cenario):
    w, _ = cenario
    c = enter(app, DONO_A)
    for path in ("", "/publicacoes", "/equipe", "/empresa"):
        assert c.get(f"{base(w.space_b)}{path}", follow_redirects=False).status_code == 404
    pub_b = None
    b = enter(app, DONO_B)
    pub_b = create_pub(b, w.space_b)
    # A não abre nem altera a publicação de B, nem pelo espaço dele.
    assert c.get(f"{base(w.space_a)}/publicacoes/{pub_b}", follow_redirects=False).status_code == 303
    r = post(c, f"{base(w.space_a)}/publicacoes/{pub_b}/publicar", f"{base(w.space_a)}/publicacoes")
    assert "não encontrada" in flash(c, r.headers["location"]).lower()


def test_suspensao_da_empresa_encerra_o_portal(app, cenario, db):
    w, _ = cenario
    c = enter(app, DONO_A)
    assert c.get(base(w.space_a)).status_code == 200
    access.suspend_space(db, w.space_a, w.admin)
    db.commit()
    r = c.get(base(w.space_a), follow_redirects=False)
    assert r.status_code == 303 and r.headers["location"] == "/portal/entrar"


def test_vendedor_revogado_perde_a_sessao(app, cenario, client, mailer, db):
    w, token_a = cenario
    _, membership_id = staff(client, mailer, token_a, w.space_a, "v@a.com",
                             ["publicacoes.publicar"])
    v = enter(app, "v@a.com")
    assert v.get(base(w.space_a)).status_code == 200
    dono = enter(app, DONO_A)
    r = post(dono, f"{base(w.space_a)}/equipe/membros/{membership_id}/revogar",
             f"{base(w.space_a)}/equipe", confirmar="sim")
    assert "revogado" in flash(dono, r.headers["location"]).lower()
    r = v.get(base(w.space_a), follow_redirects=False)
    assert r.headers["location"] == "/portal/entrar"
    db.expire_all()
    ativas = db.scalar(select(func.count()).select_from(UserSession).join(
        UserSession.user).where(UserSession.purpose == "portal",
                                UserSession.revoked_at.is_(None),
                                UserSession.user.has(email="v@a.com")))
    assert ativas == 0


def test_permissoes_do_vendedor_sao_alteradas_pelo_responsavel(app, cenario, client, mailer, db):
    w, token_a = cenario
    _, membership_id = staff(client, mailer, token_a, w.space_a, "v@a.com",
                             ["publicacoes.publicar"])
    dono = enter(app, DONO_A)
    r = post(dono, f"{base(w.space_a)}/equipe/membros/{membership_id}/permissoes",
             f"{base(w.space_a)}/equipe", permissions=["publicacoes.publicar", "estatisticas.ver"])
    assert "atualizadas" in flash(dono, r.headers["location"]).lower()
    v = enter(app, "v@a.com")
    assert "Rotas solicitadas" in v.get(base(w.space_a)).text


# ------------------------------------------------------------ publicações


def test_ciclo_de_vida_da_publicacao(app, cenario, db):
    w, _ = cenario
    c = enter(app, DONO_A)
    pid = create_pub(c, w.space_a)
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    assert "Rascunho" in c.get(url).text
    post(c, f"{url}/salvar", url, title="Título novo", body="Texto", publicar="sim")
    db.expire_all()
    pub = db.scalar(select(Publication).where(Publication.public_id == pid))
    assert pub.status == PublicationStatus.PUBLICADA and pub.title == "Título novo"
    post(c, f"{url}/retirar", url)
    db.expire_all()
    assert db.get(Publication, pub.id).status == PublicationStatus.RETIRADA
    sem = post(c, f"{url}/excluir", url)  # sem confirmar
    assert "confirme" in flash(c, sem.headers["location"]).lower()
    post(c, f"{url}/excluir", url, confirmar="sim")
    db.expire_all()
    assert db.get(Publication, pub.id).deleted_at is not None
    assert "Título novo" not in c.get(f"{base(w.space_a)}/publicacoes").text
    historico = list(db.scalars(select(PublicationEvent.kind).where(
        PublicationEvent.publication_id == pub.id).order_by(PublicationEvent.id)))
    assert [k.value for k in historico] == [
        "criada", "editada", "publicada", "retirada", "excluida"]


def test_validacoes_de_conteudo(app, cenario):
    w, _ = cenario
    c = enter(app, DONO_A)
    r = post(c, f"{base(w.space_a)}/publicacoes", f"{base(w.space_a)}/publicacoes/nova",
             title="ab", body="x")
    assert r.status_code == 422 and "pelo menos 3" in r.text
    r = post(c, f"{base(w.space_a)}/publicacoes", f"{base(w.space_a)}/publicacoes/nova",
             title="Título", body="x" * 2001)
    assert r.status_code == 422


def test_busca_filtros_e_so_as_minhas(app, cenario):
    w, _ = cenario
    c = enter(app, DONO_A)
    create_pub(c, w.space_a, title="Promoção de cadeiras")
    pid = create_pub(c, w.space_a, title="Mesa de jantar")
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    post(c, f"{url}/publicar", url)
    lista = f"{base(w.space_a)}/publicacoes"
    assert "Mesa de jantar" in c.get(f"{lista}?status=publicada").text
    assert "Promoção de cadeiras" not in c.get(f"{lista}?status=publicada").text
    assert "Promoção de cadeiras" in c.get(f"{lista}?q=cadeira").text
    assert "Mesa de jantar" not in c.get(f"{lista}?q=cadeira").text


def test_vendedor_so_gerencia_as_proprias(app, cenario, client, mailer, db):
    w, token_a = cenario
    staff(client, mailer, token_a, w.space_a, "v@a.com", ["publicacoes.publicar"])
    staff(client, mailer, token_a, w.space_a, "g@a.com", ["publicacoes.gerir"])
    dono = enter(app, DONO_A)
    do_dono = create_pub(dono, w.space_a, title="Do responsável")
    v = enter(app, "v@a.com")
    do_vendedor = create_pub(v, w.space_a, title="Do vendedor")
    url = f"{base(w.space_a)}/publicacoes/{do_dono}"
    r = post(v, f"{url}/publicar", url)
    assert "sem permissão" in flash(v, r.headers["location"]).lower()
    db.expire_all()
    assert db.scalar(select(Publication.status).where(
        Publication.public_id == do_dono)) == PublicationStatus.RASCUNHO
    g = enter(app, "g@a.com")
    url = f"{base(w.space_a)}/publicacoes/{do_vendedor}"
    post(g, f"{url}/publicar", url)
    db.expire_all()
    assert db.scalar(select(Publication.status).where(
        Publication.public_id == do_vendedor)) == PublicationStatus.PUBLICADA


def test_upload_de_imagens(app, cenario, db):
    w, _ = cenario
    c = enter(app, DONO_A)
    pid = create_pub(c, w.space_a)
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    token = csrf(c, url)

    def send(data, name="foto.png", ctype="image/png"):
        r = c.post(f"{url}/imagens", data={"csrf": token},
                   files={"imagem": (name, data, ctype)}, follow_redirects=False)
        return flash(c, r.headers["location"])

    assert "adicionada" in send(png()).lower()
    # Tipo conferido pelo conteúdo, não pela extensão nem pelo tipo informado.
    assert "formato" in send(b"<script>alert(1)</script>", "x.png").lower()
    assert "5 mb" in send(b"\x89PNG\r\n\x1a\n" + b"0" * (5 * 1024 * 1024 + 10)).lower()
    assert "dimens" in send(png(7000, 1)).lower()
    db.expire_all()
    imagens = list(db.scalars(select(PublicationImage)))
    assert len(imagens) == 1
    caminho = image_storage(app.state.settings.storage_dir).path_for(imagens[0].sha256)
    assert caminho.exists()
    # Servida só para a empresa (privada no portal) e com cabeçalhos seguros.
    r = c.get(f"{base(w.space_a)}/imagens/{imagens[0].id}")
    assert r.status_code == 200 and r.headers["x-content-type-options"] == "nosniff"
    b = enter(app, DONO_B)
    assert b.get(f"{base(w.space_b)}/imagens/{imagens[0].id}").status_code == 404
    # Exclusão da publicação: a imagem deixa de ser servida; o arquivo fica
    # (pode ser compartilhado por outra publicação; auditoria P1).
    image_id = imagens[0].id
    post(c, f"{url}/excluir", url, confirmar="sim")
    assert caminho.exists()
    assert c.get(f"{base(w.space_a)}/imagens/{image_id}").status_code == 404


def test_limite_de_imagens(app, cenario):
    w, _ = cenario
    c = enter(app, DONO_A)
    pid = create_pub(c, w.space_a)
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    token = csrf(c, url)
    for n in range(7):
        r = c.post(f"{url}/imagens", data={"csrf": token},
                   files={"imagem": ("f.png", png(2 + n, 2), "image/png")}, follow_redirects=False)
    assert "no máximo 6" in flash(c, r.headers["location"])


# ------------------------------------------------------------------ feed


def publish(c, space, title="No ar"):
    pid = create_pub(c, space, title=title)
    url = f"{base(space)}/publicacoes/{pid}"
    post(c, f"{url}/publicar", url)
    return pid


def test_feed_mostra_so_publicadas_de_empresas_ativas(app, client, cenario, db):
    w, _ = cenario
    a = enter(app, DONO_A)
    no_ar = publish(a, w.space_a)
    create_pub(a, w.space_a, title="Ainda rascunho")
    h = reader(client)
    feed = client.get(f"{API}/feed/abcasa-2026", headers=h).json()
    assert [i["id"] for i in feed["items"]] == [no_ar]
    item = feed["items"][0]
    assert item["exhibitor"]["code"] == "EXP001"
    assert item["exhibitor"]["space_id"] == w.space_a.public_id
    assert "email" not in str(item)
    assert client.get(f"{API}/feed/abcasa-2026/publicacoes/{no_ar}", headers=h).status_code == 200
    access.suspend_space(db, w.space_a, w.admin)
    db.commit()
    assert client.get(f"{API}/feed/abcasa-2026", headers=h).json()["items"] == []
    assert client.get(f"{API}/feed/abcasa-2026/publicacoes/{no_ar}", headers=h).status_code == 404
    assert client.get(f"{API}/feed/edicao-inexistente", headers=h).status_code == 404


def test_feed_e_imagens_so_com_a_conta(app, client, cenario, db):
    """Sem a sessão do app, o servidor não entrega o feed, o detalhe nem as
    imagens (401). Uma sessão de portal também não serve."""
    w, _ = cenario
    a = enter(app, DONO_A)
    no_ar = publish(a, w.space_a)
    for path in (f"{API}/feed/abcasa-2026", f"{API}/feed/abcasa-2026/publicacoes/{no_ar}"):
        assert client.get(path).status_code == 401, path
        assert client.get(path, headers=auth("token-invalido")).status_code == 401, path
    token_portal = portal_login(client, DONO_A).json()["access_token"]
    assert client.get(f"{API}/feed/abcasa-2026", headers=auth(token_portal)).status_code == 403
    assert client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).status_code == 200


def test_feed_paginacao(app, client, cenario):
    w, _ = cenario
    a = enter(app, DONO_A)
    ids = [publish(a, w.space_a, title=f"Publicação {n}") for n in range(3)]
    h = reader(client)
    first = client.get(f"{API}/feed/abcasa-2026?limit=2", headers=h).json()
    assert len(first["items"]) == 2 and first["next_before"]
    second = client.get(f"{API}/feed/abcasa-2026?limit=2&before={first['next_before']}",
                        headers=h).json()
    vistos = [i["id"] for i in first["items"] + second["items"]]
    assert sorted(vistos) == sorted(ids) and len(set(vistos)) == 3


def test_imagem_do_feed_so_de_publicacao_visivel(app, client, cenario, db):
    w, _ = cenario
    a = enter(app, DONO_A)
    pid = create_pub(a, w.space_a)
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    a.post(f"{url}/imagens", data={"csrf": csrf(a, url)},
           files={"imagem": ("f.png", png(), "image/png")})
    image_id = db.scalar(select(PublicationImage.id))
    h = reader(client)
    assert client.get(f"{API}/feed/imagens/{image_id}", headers=h).status_code == 404  # rascunho
    post(a, f"{url}/publicar", url)
    # Só com a conta: o id da imagem é sequencial.
    assert client.get(f"{API}/feed/imagens/{image_id}").status_code == 401
    r = client.get(f"{API}/feed/imagens/{image_id}", headers=h)
    assert r.status_code == 200 and r.headers["content-type"] == "image/png"
    assert "sandbox" in r.headers["content-security-policy"]


def test_curtidas_exigem_conta_e_nao_duplicam(app, client, cenario, mailer):
    w, _ = cenario
    a = enter(app, DONO_A)
    pid = publish(a, w.space_a)
    # Login de portal pela API (revoga o do navegador, a regra de sessão única).
    token_portal = portal_login(client, DONO_A).json()["access_token"]
    path = f"{API}/feed/publicacoes/{pid}/curtida"
    assert client.post(path).status_code == 401
    # Sessão de portal não serve como identidade de comprador.
    assert client.post(path, headers=auth(token_portal)).status_code == 403
    verified_account(client, mailer, "comprador@x.com", "Comprador")
    token = login(client, "comprador@x.com")
    curtida = {"liked": True, "likes": 1, "reaction": "curtir", "reactions": {"curtir": 1}}
    assert client.post(path, headers=auth(token)).json() == curtida
    assert client.post(path, headers=auth(token)).json() == curtida
    item = client.get(f"{API}/feed/abcasa-2026", headers=auth(token)).json()["items"][0]
    assert item["likes"] == 1 and item["liked_by_me"] is True
    assert item["my_reaction"] == "curtir" and item["reactions"] == {"curtir": 1}
    # Sem a conta, nem o feed: 401.
    assert client.get(f"{API}/feed/abcasa-2026").status_code == 401
    # Trocar de reação não duplica: continua uma por conta.
    r = client.post(path, json={"reacao": "quero_ver"}, headers=auth(token)).json()
    assert r == {"liked": True, "likes": 1, "reaction": "quero_ver",
                 "reactions": {"quero_ver": 1}}
    assert client.post(path, json={"reacao": "inventada"},
                       headers=auth(token)).status_code == 422
    assert client.delete(path, headers=auth(token)).json() == {
        "liked": False, "likes": 0, "reaction": None, "reactions": {}}


def test_comentarios(app, client, cenario, mailer):
    w, _ = cenario
    a = enter(app, DONO_A)
    pid = publish(a, w.space_a)
    path = f"{API}/feed/publicacoes/{pid}/comentarios"
    assert client.post(path, json={"body": "Oi"}).status_code == 401
    verified_account(client, mailer, "c1@x.com", "Comprador Um")
    verified_account(client, mailer, "c2@x.com", "Comprador Dois")
    t1, t2 = login(client, "c1@x.com"), login(client, "c2@x.com")
    r = client.post(path, json={"body": "  Adorei   a coleção  "}, headers=auth(t1))
    assert r.status_code == 201 and r.json()["body"] == "Adorei a coleção"
    assert r.json()["author"] == "Comprador Um"  # sem nome público: o nome da conta, nunca o e-mail
    cid = r.json()["id"]
    assert client.post(path, json={"body": "x" * 501}, headers=auth(t1)).status_code == 422
    assert client.delete(f"{path}/{cid}", headers=auth(t2)).status_code == 403
    assert client.get(path).json()["comments"][0]["id"] == cid
    assert client.delete(f"{path}/{cid}", headers=auth(t1)).status_code == 204
    assert client.get(path).json()["comments"] == []


# --------------------------------------------------------------- métricas


def evento(kind="rota_solicitada", code="EXP001", **extra):
    return {"event_id": str(uuid.uuid4()), "kind": kind, "exhibitor_code": code,
            "occurred_at": (utcnow() - timedelta(minutes=5)).isoformat(), **extra}


def app_session(client, mailer, email="app@x.com") -> dict[str, str]:
    """Cabeçalho da sessão do app de uma conta verificada (o envio de
    métricas exige; auditoria P2)."""
    verified_account(client, mailer, email, "Visitante")
    return auth(login(client, email))


def test_eventos_sao_deduplicados_e_validados(client, cenario, db, mailer):
    w, _ = cenario
    lote = [evento(), evento("navegacao_iniciada"), evento("chegada_confirmada")]
    path = f"{API}/metricas/abcasa-2026/eventos"
    assert client.post(path, json={"events": lote}).status_code == 401
    h = app_session(client, mailer)
    r = client.post(path, json={"events": lote + [lote[0]]}, headers=h).json()
    assert r == {"accepted": 3, "duplicates": 1, "rejected": []}
    # Reenvio do mesmo lote (offline, nova tentativa): nada novo.
    assert client.post(path, json={"events": lote}, headers=h).json()["duplicates"] == 3
    ruins = [
        {**evento(), "event_id": "nao-e-uuid"},
        evento(kind="inventado"),
        evento(code="EXP999"),
        {**evento(), "occurred_at": (utcnow() + timedelta(days=1)).isoformat()},
        {**evento(), "occurred_at": (utcnow() - timedelta(days=200)).isoformat()},
        {**evento(), "occurred_at": "2026-11-10T10:00:00"},  # sem fuso
        evento(publication_id="naoexiste"),
    ]
    r = client.post(path, json={"events": ruins}, headers=h).json()
    assert r["accepted"] == 0
    assert sorted(x["reason"] for x in r["rejected"]) == sorted([
        "event_id_invalido", "tipo_invalido", "expositor_sem_espaco", "momento_no_futuro",
        "momento_antigo", "momento_invalido", "publicacao_invalida"])
    db.expire_all()
    assert db.scalar(select(func.count()).select_from(MetricEvent)) == 3
    assert client.post(path, json={"events": [], "extra": 1}, headers=h).status_code == 422
    assert client.post(f"{API}/metricas/outra/eventos", json={"events": []},
                       headers=h).status_code == 404


def test_dashboard_com_dados_reais_e_isolado(app, client, cenario, mailer):
    w, _ = cenario
    a = enter(app, DONO_A)
    pid = publish(a, w.space_a, title="Campeã de rotas")
    path = f"{API}/metricas/abcasa-2026/eventos"
    client.post(path, headers=app_session(client, mailer), json={"events": [
        evento(publication_id=pid), evento(), evento("navegacao_iniciada"),
        evento("navegacao_iniciada"), evento("chegada_confirmada"),
        evento("favorito_adicionado"), evento("visita_marcada"),
        evento(code="EXP002")]})
    verified_account(client, mailer, "c@x.com", "Comprador")
    client.post(f"{API}/feed/publicacoes/{pid}/curtida", headers=auth(login(client, "c@x.com")))
    page = a.get(f"{base(w.space_a)}?periodo=7").text
    kpi = dict(re.findall(r'<p class="label">([^<]+)</p><p class="num">(\d+)', page))
    assert kpi["Rotas solicitadas"] == "2"
    assert kpi["Navegações iniciadas"] == "2"
    assert kpi["Chegadas confirmadas"] == "1"
    assert kpi["Curtidas"] == "1"
    # Sem jornada nos eventos, não há taxa (só as contagens; auditoria P2).
    assert "Sem jornadas identificadas no período." in page
    # Desempenho individual: a rota veio pelo feed desta publicação.
    linha = re.search(r"Campeã de rotas</a></td>(.*?)</tr>", page, re.S).group(1)
    assert re.findall(r"<td>(\d+)</td>", linha) == ["1", "0", "1"]
    # B não vê os números de A, e os seus são só os dele.
    b = enter(app, DONO_B)
    page_b = b.get(base(w.space_b)).text
    kpi_b = dict(re.findall(r'<p class="label">([^<]+)</p><p class="num">(\d+)', page_b))
    assert kpi_b["Rotas solicitadas"] == "1" and kpi_b["Curtidas"] == "0"


def test_dashboard_sem_dados_mostra_zero(app, cenario):
    w, _ = cenario
    page = enter(app, DONO_A).get(base(w.space_a)).text
    assert "Sem registros no período" in page
    assert '<p class="num muted">—</p>' in page  # taxa sem navegações


def test_todas_as_paginas_abrem(app, cenario, client, mailer):
    w, token_a = cenario
    staff(client, mailer, token_a, w.space_a, "v@a.com", ["publicacoes.publicar"])
    c = enter(app, DONO_A)
    pid = create_pub(c, w.space_a)
    for path, texto in [
        ("", "Rotas solicitadas"), ("/publicacoes", "Lançamento de verão"),
        ("/publicacoes/nova", "Prévia no feed"), (f"/publicacoes/{pid}", "Histórico"),
        ("/equipe", "v@a.com"), ("/empresa", "EXP001"),
    ]:
        r = c.get(f"{base(w.space_a)}{path}")
        assert r.status_code == 200 and texto in r.text, path
    for path in ("/portal/entrar", "/portal/convite"):
        assert browser(app).get(path).status_code == 200


def test_nova_publicacao_numa_tela_so_com_fotos_e_publicar_agora(app, client, cenario, db):
    """Título, descrição e fotos no mesmo envio; "Publicar agora" já põe no
    feed, com as fotos na ordem escolhida."""
    w, _ = cenario
    a = enter(app, DONO_A)
    nova = f"{base(w.space_a)}/publicacoes/nova"
    pagina = a.get(nova).text
    assert 'enctype="multipart/form-data"' in pagina and 'name="imagens"' in pagina
    assert "Publicar agora" in pagina and "Salvar rascunho" in pagina
    r = a.post(f"{base(w.space_a)}/publicacoes",
               data={"csrf": csrf(a, nova), "title": "Coleção de verão",
                     "body": "Novidades no estande.", "publicar": "sim"},
               files=[("imagens", ("a.png", png(8, 6), "image/png")),
                      ("imagens", ("b.png", png(6, 8), "image/png"))],
               follow_redirects=False)
    assert r.status_code == 303 and r.headers["location"].endswith("/publicacoes")
    pub = db.scalar(select(Publication).where(Publication.title == "Coleção de verão"))
    assert pub.status.value == "publicada" and len(pub.images) == 2
    item = client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).json()["items"][0]
    assert item["title"] == "Coleção de verão" and len(item["images"]) == 2


def test_nova_publicacao_com_foto_invalida_nao_salva_nada(app, cenario, db):
    w, _ = cenario
    a = enter(app, DONO_A)
    nova = f"{base(w.space_a)}/publicacoes/nova"
    r = a.post(f"{base(w.space_a)}/publicacoes",
               data={"csrf": csrf(a, nova), "title": "Com foto ruim", "body": "x"},
               files=[("imagens", ("ok.png", png(), "image/png")),
                      ("imagens", ("ruim.png", b"nao e imagem", "image/png"))],
               follow_redirects=False)
    assert r.status_code >= 400
    assert "Com foto ruim" in r.text  # o texto digitado volta na tela
    assert db.scalar(select(func.count()).select_from(Publication)) == 0


def test_nova_publicacao_sem_foto_vira_rascunho(app, cenario, db):
    w, _ = cenario
    a = enter(app, DONO_A)
    pid = create_pub(a, w.space_a)
    pub = db.scalar(select(Publication).where(Publication.public_id == pid))
    assert pub.status.value == "rascunho" and pub.images == []
