"""Regressões da auditoria do Painel dos Expositores (3 P1 e 4 P2).

Cada teste reproduz o cenário adversarial do achado e confere o
comportamento corrigido e o estado gravado.
"""

from __future__ import annotations

import io
import threading
import uuid
from datetime import timedelta

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, OperationalError
from sqlalchemy.orm import Session

from app import exhibitor_access as access
from app import identity
from app import publications as pubs
from app.access_errors import AccessError
from app.authz import Principal, exhibitor_context
from app.mailer import MailKind, ManualDelivery
from app.models import (
    AppUser,
    EditionStatus,
    ExhibitorMembership,
    ExhibitorSpace,
    MembershipStatus,
    MetricEvent,
    Publication,
    PublicationImage,
    PublicationLike,
    SessionPurpose,
    utcnow,
)
from app.storage import ImageError

from .conftest import TEST_DATABASE_URL
from .identity_support import API, PASSWORD, auth, login, reader, register, staff, world
from .test_painel_expositores import (
    DONO_A,
    DONO_B,
    app_session,
    base,
    browser,
    cenario,  # noqa: F401 (fixture)
    create_pub,
    csrf,
    enter,
    evento,
    post,
    publish,
)


def _image(fmt: str = "PNG", size=(40, 30)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", size, (30, 120, 200)).save(buf, fmt)
    return buf.getvalue()


def _user(db: Session, email: str) -> AppUser:
    db.expire_all()
    return db.scalar(select(AppUser).where(AppUser.email == email))


# ============================== P1 — convite não verifica o e-mail
#
# Desde o fluxo de acessos dos expositores, a regra vale para o convite
# **repassado manualmente** (o código pode ter passado por outro canal, que
# não prova o controle do endereço). O convite entregue por e-mail confirma
# o e-mail no aceite: `test_acesso_expositores.py`.


def _manual_owner_invite(db, w, email: str) -> str:
    delivery = ManualDelivery()
    access.invite_owner(db, delivery, w.space_a, email, w.admin)
    db.commit()
    return delivery.take().token


def test_conta_criada_pelo_convite_fica_nao_verificada(app, client, db, mailer):
    w = world(db)  # empresa A sem responsável ainda
    code = _manual_owner_invite(db, w, "novo@a.com")
    c = browser(app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "criar",
        "name": "Nova", "password": PASSWORD, "password2": PASSWORD}, follow_redirects=False)
    assert r.status_code == 303
    assert _user(db, "novo@a.com").email_verified_at is None
    # O acesso empresarial funciona, com o aviso de e-mail não verificado.
    page = c.get(base(w.space_a)).text
    assert "E-mail ainda não confirmado" in page
    # A identidade global continua fechada: sem login no app, sem portal pela API.
    r = client.post(f"{API}/auth/login", json={"email": "novo@a.com", "password": PASSWORD})
    assert r.status_code == 403 and r.json()["error"]["code"] == "email_not_verified"
    me = client.post(f"{API}/portal/auth/login", json={"email": "novo@a.com", "password": PASSWORD})
    assert me.json()["error"]["code"] == "email_not_verified"


def test_conta_pendente_existente_continua_nao_verificada(app, client, db, mailer):
    w = world(db)  # empresa A sem responsável ainda
    assert register(client, "pendente@a.com", "Pendente").status_code == 202
    code = _manual_owner_invite(db, w, "pendente@a.com")
    c = browser(app)
    r = c.post("/portal/convite", data={
        "csrf": csrf(c, "/portal/convite"), "code": code, "mode": "entrar",
        "email": "pendente@a.com", "password": PASSWORD}, follow_redirects=False)
    assert r.status_code == 303, r.text
    assert _user(db, "pendente@a.com").email_verified_at is None
    assert client.post(f"{API}/auth/login", json={
        "email": "pendente@a.com", "password": PASSWORD}).status_code == 403


def test_sessao_mobile_de_conta_provisoria_e_recusada(app, client, db, mailer, cenario):
    """Defesa em profundidade: mesmo que exista uma sessão `mobile` para
    uma conta provisória, ela não serve de identidade de comprador."""
    w, _ = cenario
    a = enter(app, DONO_A)
    pid = publish(a, w.space_a)
    user = AppUser(email="prov@x.com", name="Provisória",
                   password_hash=identity.hash_password(PASSWORD))
    db.add(user)
    db.commit()
    raw, _ = identity.create_session(
        db, identity.Authentication(user, user.auth_generation), SessionPurpose.MOBILE)
    db.commit()
    r = client.post(f"{API}/feed/publicacoes/{pid}/curtida", headers=auth(raw))
    assert r.status_code == 403 and r.json()["error"]["code"] == "email_not_verified"
    r = client.post(f"{API}/metricas/abcasa-2026/eventos", headers=auth(raw),
                    json={"events": [evento()]})
    assert r.status_code == 403
    assert db.scalar(select(func.count()).select_from(PublicationLike)) == 0


# =========================== P1 — permissão revogada durante a escrita


def _second_company(client, db, mailer, w, email: str) -> None:
    """[email] (já funcionário de A) recebe e aceita um convite de B."""
    token_b = client.post(f"{API}/portal/auth/login",
                          json={"email": DONO_B, "password": PASSWORD}).json()["access_token"]
    r = client.post(f"{API}/portal/exhibitors/{w.space_b.public_id}/invitations",
                    json={"email": email, "permissions": ["publicacoes.publicar"]},
                    headers=auth(token_b))
    assert r.status_code == 201, r.text
    token = login(client, email)
    raw = mailer.last(MailKind.INVITATION, email).token
    assert client.post(f"{API}/invitations/accept", json={"token": raw},
                       headers=auth(token)).status_code == 200


def _stale_context(app, db, email: str, space: ExhibitorSpace):
    """O contexto como a requisição o viu, numa sessão própria que fica
    aberta enquanto outra confirma a decisão."""
    s = app.state.session_factory()
    user = s.scalar(select(AppUser).where(AppUser.email == email))
    principal = Principal(user=user, session=None)
    return s, exhibitor_context(s, principal, space.public_id)


@pytest.mark.parametrize("decisao", ["permissoes", "suspensao_vinculo", "revogacao"])
def test_decisao_confirmada_depois_da_conferencia_bloqueia_a_escrita(
        app, client, db, mailer, cenario, decisao):
    w, token_a = cenario
    _, membership_id = staff(client, mailer, token_a, w.space_a, "v@a.com",
                             ["publicacoes.publicar"])
    _second_company(client, db, mailer, w, "v@a.com")
    pid = None
    s0, ctx0 = _stale_context(app, db, "v@a.com", w.space_a)
    pid = pubs.create(s0, ctx0, "Da vendedora", "").public_id
    s0.commit()
    s0.close()

    s, ctx = _stale_context(app, db, "v@a.com", w.space_a)  # conferido
    owner = db.scalar(select(ExhibitorMembership).where(
        ExhibitorMembership.space_id == w.space_a.id,
        ExhibitorMembership.role == "responsavel"))
    if decisao == "permissoes":
        access.set_staff_permissions(db, owner, membership_id, [])
    elif decisao == "suspensao_vinculo":
        access.set_staff_status(db, owner, membership_id, MembershipStatus.SUSPENSO)
    else:
        access.set_staff_status(db, owner, membership_id, MembershipStatus.REVOGADO)
    db.commit()  # confirmada entre a conferência e a escrita
    try:
        for escrita in (lambda: pubs.create(s, ctx, "Depois da decisão", ""),
                        lambda: pubs.publish(s, ctx, pid),
                        lambda: pubs.update(s, ctx, pid, "Novo título", "")):
            with pytest.raises(AccessError) as erro:
                with s.begin_nested():
                    escrita()
            assert erro.value.status in (403, 404)
    finally:
        s.rollback()
        s.close()
    db.expire_all()
    assert db.scalar(select(func.count()).select_from(Publication).where(
        Publication.space_id == w.space_a.id)) == 1
    assert db.scalar(select(Publication.title).where(Publication.public_id == pid)) == "Da vendedora"
    # Na outra empresa, a mesma conta continua escrevendo normalmente.
    s, ctx_b = _stale_context(app, db, "v@a.com", w.space_b)
    pubs.create(s, ctx_b, "Na empresa B", "")
    s.commit()
    s.close()


def test_suspensao_da_empresa_depois_da_conferencia_bloqueia_a_escrita(app, db, cenario):
    w, _ = cenario
    s, ctx = _stale_context(app, db, DONO_A, w.space_a)
    access.suspend_space(db, db.get(ExhibitorSpace, w.space_a.id), w.admin)
    db.commit()
    with pytest.raises(AccessError) as erro:
        pubs.create(s, ctx, "Depois da suspensão", "")
    assert erro.value.code == "space_unavailable"
    s.rollback()
    s.close()


def test_edicao_arquivada_depois_da_conferencia_bloqueia_a_escrita(app, db, cenario):
    w, _ = cenario
    s, ctx = _stale_context(app, db, DONO_A, w.space_a)
    w.edition.status = EditionStatus.ARQUIVADA
    db.merge(w.edition)
    db.commit()
    with pytest.raises(AccessError) as erro:
        pubs.create(s, ctx, "Em edição arquivada", "")
    assert erro.value.code == "edition_archived"
    s.rollback()
    s.close()


@pytest.mark.skipif(TEST_DATABASE_URL.startswith("sqlite"),
                    reason="concorrência real só no PostgreSQL descartável")
def test_publicacoes_concorrentes_com_a_suspensao(app, db, cenario):
    """Escritas e a suspensão ao mesmo tempo: nenhuma publicação é criada
    depois de a suspensão confirmar (a trava da escrita e a da suspensão se
    excluem)."""
    from .test_identity_concurrency import race

    w, _ = cenario
    for rodada in range(10):
        space = db.get(ExhibitorSpace, w.space_a.id)
        if space.status != "ativo":
            access.enable_space(db, space, w.admin)
            db.commit()
        user = db.scalar(select(AppUser).where(AppUser.email == DONO_A))

        def work(session, i, rodada=rodada):
            if i == 0:
                access.suspend_space(session, session.get(ExhibitorSpace, w.space_a.id),
                                     session.merge(w.admin))
                return
            ctx = exhibitor_context(session, Principal(session.get(AppUser, user.id), None),
                                    w.space_a.public_id)
            pubs.create(session, ctx, f"r{rodada}-{i}", "")

        race(app, work, 5)
        db.expire_all()
        space = db.get(ExhibitorSpace, w.space_a.id)
        depois = db.scalar(select(func.count()).select_from(Publication).where(
            Publication.space_id == space.id, Publication.created_at > space.suspended_at))
        assert depois == 0, rodada


# ==================================== P1 — imagens compartilhadas


def test_excluir_uma_publicacao_nao_apaga_a_imagem_de_outra(app, client, cenario):
    w, _ = cenario
    c = enter(app, DONO_A)
    mesma = _image()
    urls = []
    for titulo in ("Primeira", "Segunda"):
        pid = create_pub(c, w.space_a, title=titulo)
        url = f"{base(w.space_a)}/publicacoes/{pid}"
        c.post(f"{url}/imagens", data={"csrf": csrf(c, url)},
               files={"imagem": ("f.png", mesma, "image/png")})
        post(c, f"{url}/publicar", url)
        urls.append(url)
    feed = client.get(f"{API}/feed/abcasa-2026", headers=reader(client)).json()["items"]
    segunda = next(i for i in feed if i["title"] == "Segunda")
    # Remove a imagem da primeira e exclui a primeira.
    post(c, f"{urls[0]}/excluir", urls[0], confirmar="sim")
    r = client.get(segunda["images"][0]["url"], headers=reader(client))
    assert r.status_code == 200 and r.content == mesma


def test_remover_imagem_ou_excluir_nunca_apaga_o_arquivo(app, db, cenario):
    """Determinístico: nenhuma operação do portal apaga arquivo físico (a
    janela "confere que não há uso e apaga" deixa de existir)."""
    w, _ = cenario
    c = enter(app, DONO_A)
    pid = create_pub(c, w.space_a)
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    data = _image()
    c.post(f"{url}/imagens", data={"csrf": csrf(c, url)},
           files={"imagem": ("f.png", data, "image/png")})
    db.expire_all()
    image = db.scalar(select(PublicationImage))
    caminho = pubs.image_storage(app.state.settings.storage_dir).path_for(image.sha256)
    post(c, f"{url}/imagens/{image.id}/remover", url)
    assert caminho.read_bytes() == data
    c.post(f"{url}/imagens", data={"csrf": csrf(c, url)},
           files={"imagem": ("f.png", data, "image/png")})
    post(c, f"{url}/excluir", url, confirmar="sim")
    assert caminho.read_bytes() == data


@pytest.mark.skipif(TEST_DATABASE_URL.startswith("sqlite"),
                    reason="concorrência real só no PostgreSQL descartável (no SQLite "
                           "em memória as threads dividem uma conexão e podem travar)")
def test_reuso_concorrente_do_mesmo_conteudo_nao_perde_o_arquivo(app, db, cenario):
    """Uma publicação remove a imagem enquanto outra envia o mesmo
    conteúdo, em transações simultâneas: o arquivo da segunda sobrevive."""
    w, _ = cenario
    storage = pubs.image_storage(app.state.settings.storage_dir)
    data = _image("JPEG")
    s1, ctx1 = _stale_context(app, db, DONO_A, w.space_a)
    p1 = pubs.create(s1, ctx1, "Remove", "").public_id
    p2 = pubs.create(s1, ctx1, "Reusa", "").public_id
    image = pubs.add_image(s1, ctx1, p1, data, storage)
    s1.commit()
    image_id = image.id
    s1.close()

    start = threading.Barrier(2)

    def remover():
        s, ctx = _stale_context(app, db, DONO_A, w.space_a)
        start.wait()
        pubs.remove_image(s, ctx, p1, image_id)
        s.commit()
        s.close()

    def reusar():
        s, ctx = _stale_context(app, db, DONO_A, w.space_a)
        start.wait()
        pubs.add_image(s, ctx, p2, data, storage)
        s.commit()
        s.close()

    threads = [threading.Thread(target=f) for f in (remover, reusar)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    db.expire_all()
    refs = list(db.scalars(select(PublicationImage)))
    assert len(refs) == 1
    assert storage.path_for(refs[0].sha256).read_bytes() == data


# ================================= P2 — métricas sem credencial


def test_eventos_anonimos_ou_com_sessao_de_portal_sao_recusados(client, db, cenario):
    w, token_portal = cenario
    path = f"{API}/metricas/abcasa-2026/eventos"
    assert client.post(path, json={"events": [evento()]}).status_code == 401
    assert client.post(path, json={"events": [evento()]},
                       headers={"Authorization": "Bearer inventado"}).status_code == 401
    # Identificadores arbitrários no corpo não valem como credencial.
    r = client.post(path, json={"events": [evento()], "email": "x@y.com"})
    assert r.status_code in (401, 422)
    token_portal = client.post(f"{API}/portal/auth/login", json={
        "email": DONO_A, "password": PASSWORD}).json()["access_token"]
    assert client.post(path, json={"events": [evento()]},
                       headers=auth(token_portal)).status_code == 403
    db.expire_all()
    assert db.scalar(select(func.count()).select_from(MetricEvent)) == 0


def test_volume_limitado_por_conta(client, mailer, cenario):
    path = f"{API}/metricas/abcasa-2026/eventos"
    h = app_session(client, mailer)
    codes = [client.post(path, json={"events": [evento()]}, headers=h).status_code
             for _ in range(61)]
    assert codes[:60] == [200] * 60 and codes[60] == 429


# ======================================== P2 — decodificação das imagens


@pytest.mark.parametrize("nome, dados", [
    ("png truncado", _image()[:-40]),
    ("jpeg truncado", _image("JPEG")[: len(_image("JPEG")) // 2]),
    ("só o cabeçalho do png", _image()[:33]),
    ("png com crc errado", (lambda d: d[:40] + bytes([d[40] ^ 0xFF]) + d[41:])(_image())),
    ("jpeg só com o marcador de dimensões", _image("JPEG")[:200]),
])
def test_imagem_que_nao_decodifica_e_recusada(nome, dados):
    with pytest.raises(ImageError):
        pubs.inspect_publication_image(dados)


def test_imagens_validas_e_limites_continuam(app, cenario):
    assert pubs.inspect_publication_image(_image()).content_type == "image/png"
    assert pubs.inspect_publication_image(_image("JPEG")).content_type == "image/jpeg"
    with pytest.raises(ImageError, match="5 MB"):
        pubs.inspect_publication_image(b"\x89PNG\r\n\x1a\n" + b"0" * (5 * 1024 * 1024 + 1))
    w, _ = cenario
    c = enter(app, DONO_A)
    pid = create_pub(c, w.space_a)
    url = f"{base(w.space_a)}/publicacoes/{pid}"
    r = c.post(f"{url}/imagens", data={"csrf": csrf(c, url)},
               files={"imagem": ("x.png", _image()[:-40], "image/png")}, follow_redirects=False)
    assert "corrompida" in c.get(r.headers["location"]).text
    assert not list(pubs.image_storage(app.state.settings.storage_dir).root.rglob("*.bin"))


# ================================================ P2 — curtida sem gravar


def _like_setup(app, client, mailer):
    a = enter(app, DONO_A)
    return a


@pytest.mark.parametrize("falha", [OperationalError("INSERT", {}, Exception("disco cheio")),
                                   IntegrityError("INSERT", {}, Exception("fk"))])
def test_curtida_nao_responde_sucesso_quando_a_gravacao_falha(
        app, client, db, mailer, cenario, monkeypatch, falha):
    w, _ = cenario
    pid = publish(enter(app, DONO_A), w.space_a)
    h = app_session(client, mailer)
    original = Session.flush

    def flush(self, *args, **kwargs):
        if any(isinstance(o, PublicationLike) for o in self.new):
            raise falha
        return original(self, *args, **kwargs)

    monkeypatch.setattr(Session, "flush", flush)
    c = TestClient(app, raise_server_exceptions=False)
    r = c.post(f"{API}/feed/publicacoes/{pid}/curtida", headers=h)
    monkeypatch.setattr(Session, "flush", original)
    assert r.status_code != 200 and r.status_code >= 400
    if isinstance(falha, IntegrityError):
        assert r.json()["error"]["code"] == "concurrent_change"
    db.expire_all()
    assert db.scalar(select(func.count()).select_from(PublicationLike)) == 0


def test_curtida_duplicada_continua_idempotente(app, client, mailer, cenario):
    w, _ = cenario
    pid = publish(enter(app, DONO_A), w.space_a)
    h = app_session(client, mailer)
    for _ in range(3):
        r = client.post(f"{API}/feed/publicacoes/{pid}/curtida", headers=h).json()
        assert (r["liked"], r["likes"], r["reactions"]) == (True, 1, {"curtir": 1})


# ================================================== P2 — taxa de conclusão


def _journey(start_ago, arrival_ago=None, *, start_kind="navegacao_iniciada"):
    j = str(uuid.uuid4())
    out = [{**evento(start_kind), "journey_id": j,
            "occurred_at": (utcnow() - start_ago).isoformat()}]
    if arrival_ago is not None:
        out.append({**evento("chegada_confirmada"), "journey_id": j,
                    "occurred_at": (utcnow() - arrival_ago).isoformat()})
    return out


def _rate(app, w) -> str:
    import re
    page = enter(app, DONO_A).get(f"{base(w.space_a)}?periodo=7").text
    bloco = page.split("Taxa de conclusão", 1)[1].split("</section>", 1)[0]
    m = re.search(r'<p class="num">(\d+)<small>%</small>', bloco)
    return m.group(1) if m else re.sub(r"\s+", " ", re.sub("<[^>]+>", " ", bloco)).strip()


def test_taxa_usa_jornadas_correlacionadas(app, client, mailer, cenario):
    w, _ = cenario
    h = app_session(client, mailer)
    eventos = []
    for n in range(6):  # 6 jornadas iniciadas no período, 3 concluídas
        eventos += _journey(timedelta(hours=n + 1),
                            timedelta(hours=n) if n % 2 == 0 else None)
    # Ruído que não pode entrar na taxa:
    eventos += [evento("chegada_confirmada") for _ in range(10)]          # sem jornada
    eventos += [{**evento("chegada_confirmada"), "journey_id": str(uuid.uuid4())}]  # sem início
    eventos += [evento("navegacao_iniciada") for _ in range(4)]            # sem jornada
    r = client.post(f"{API}/metricas/abcasa-2026/eventos", headers=h, json={"events": eventos})
    assert r.json()["accepted"] == len(eventos)
    assert _rate(app, w) == "50"


def test_jornada_iniciada_fora_do_periodo_nao_entra_e_chegada_atrasada_conta(
        app, client, mailer, cenario):
    w, _ = cenario
    h = app_session(client, mailer)
    path = f"{API}/metricas/abcasa-2026/eventos"
    eventos = []
    for n in range(5):  # 5 iniciadas no período, nenhuma chegada ainda
        eventos += _journey(timedelta(days=1, hours=n))
    eventos += _journey(timedelta(days=20), timedelta(hours=1))  # início fora do período
    client.post(path, headers=h, json={"events": eventos})
    assert _rate(app, w) == "0"
    # Chegadas enviadas depois (offline) das jornadas da coorte.
    jornadas = [e["journey_id"] for e in eventos[:5]]
    tardias = [{**evento("chegada_confirmada"), "journey_id": j} for j in jornadas[:4]]
    client.post(path, headers=h, json={"events": tardias})
    assert _rate(app, w) == "80"


def test_sem_amostra_suficiente_mostra_ausencia_de_dados(app, client, mailer, cenario):
    w, _ = cenario
    h = app_session(client, mailer)
    eventos = _journey(timedelta(hours=2), timedelta(hours=1)) * 1
    eventos += _journey(timedelta(hours=3), timedelta(hours=2))
    client.post(f"{API}/metricas/abcasa-2026/eventos", headers=h, json={"events": eventos})
    assert "Dados insuficientes: 2 jornada(s), mínimo de 5." in _rate(app, w)
    r = client.post(f"{API}/metricas/abcasa-2026/eventos", headers=h,
                    json={"events": [{**evento(), "journey_id": "nao-e-uuid"}]})
    assert r.json()["rejected"][0]["reason"] == "jornada_invalida"
