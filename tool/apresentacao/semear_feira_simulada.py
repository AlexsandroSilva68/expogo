"""Feira simulada para a apresentação (banco `expogo_apresentacao`).

Dados REAIS: edição, expositores, estandes, planta e rotas.
Dados FICTÍCIOS: o movimento dos visitantes (contas de visitante, rotas
pedidas, navegações, chegadas, favoritos, visitas, publicações, curtidas,
comentários). Nenhum e-mail é enviado: as contas são gravadas direto no
banco, com o domínio inexistente `apresentacao.expogo`.

Tudo o que é criado vai para `manifesto_apresentacao.json`, para remoção.
Só roda no banco `expogo_apresentacao`.
"""
import io
import json
import os
import random
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from sqlalchemy import select, update

from app import publications as pubs
from app.authz import ExhibitorContext, Principal
from app.db import make_engine, make_session_factory
from app.exhibitor_access import effective_permissions
from app.models import (
    AdminUser, AppUser, Edition, Exhibitor, ExhibitorMembership, ExhibitorSpace,
    ExhibitorSpaceLink, MembershipRole, MembershipStatus, MetricEvent, MetricKind,
    Publication, PublicationComment, PublicationLike, SpaceStatus,
)
from app.security import hash_password

URL = os.environ["EXPOGO_ADMIN_DATABASE_URL"]
assert URL.endswith("/expogo_apresentacao"), "só no banco da apresentação"
STORAGE = os.environ["EXPOGO_ADMIN_STORAGE_DIR"]
assert STORAGE.endswith("plantas_apresentacao"), "só na pasta da apresentação"
OUT = Path(__file__).with_name("manifesto_apresentacao.json")

random.seed(2026)
DOMAIN = "apresentacao.expogo"
SENHA = "12345678"
NOW = datetime.now(timezone.utc)
BRT = timezone(timedelta(hours=-3))
DIAS = 7

PRIMEIROS = ["Ana", "Bruno", "Carla", "Diego", "Eduarda", "Felipe", "Gabriela", "Henrique",
             "Isabela", "João", "Karina", "Lucas", "Mariana", "Nicolas", "Olívia", "Paulo",
             "Rafaela", "Samuel", "Tatiane", "Vinícius", "Yasmin", "André", "Beatriz",
             "Caio", "Débora", "Fernanda", "Gustavo", "Helena", "Igor", "Juliana"]
SOBRENOMES = ["S.", "M.", "R.", "C.", "A.", "L.", "P.", "F.", "O.", "B."]
COMENTARIOS = [
    "Que lindo! Vou passar no estande.", "Tem pronta entrega?", "Amei essa coleção!",
    "Qual o pedido mínimo?", "Passei aí hoje, atendimento ótimo.", "Vocês enviam catálogo?",
    "Maravilhoso! 😍", "Estou indo agora.", "Que cores lindas!", "Já salvei para visitar.",
]
LEGENDAS = [
    "Lançamento da coleção 2026! Venha conhecer as novidades no nosso estande.",
    "Peças exclusivas para a feira, com condições especiais para lojistas.",
    "Nossa vitrine está pronta. Passe para ver de perto e tomar um café com a gente.",
    "Últimas unidades da linha de verão. Garanta o seu pedido ainda hoje.",
    "Novas cores e acabamentos para a sua loja. Estamos esperando você!",
]
CORES = [((26, 102, 240), (24, 180, 216)), ((11, 37, 69), (26, 102, 240)),
         ((30, 142, 90), (24, 180, 216)), ((178, 106, 0), (245, 179, 1)),
         ((123, 92, 230), (26, 102, 240))]

manifest: dict[str, list] = {k: [] for k in (
    "app_users", "memberships", "publications", "likes", "comments", "metric_events",
    "spaces_ativados")}


def foto(texto: str, sub: str, cores) -> bytes:
    """Foto fictícia 1200×900 em degradê, com o nome do expositor."""
    w, h = 1200, 900
    img = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(img)
    (r1, g1, b1), (r2, g2, b2) = cores
    for y in range(h):
        t = y / h
        d.line([(0, y), (w, y)], fill=(int(r1 + (r2 - r1) * t), int(g1 + (g2 - g1) * t),
                                      int(b1 + (b2 - b1) * t)))
    try:
        big = ImageFont.truetype("C:/Windows/Fonts/segoeuib.ttf", 72)
        small = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 40)
    except OSError:
        big = small = ImageFont.load_default()
    d.text((80, h // 2 - 90), texto[:28], fill="white", font=big)
    d.text((80, h // 2 + 10), sub, fill=(232, 239, 254), font=small)
    d.text((80, h - 90), "ABCasa 2026 · demonstração", fill=(232, 239, 254), font=small)
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=85)
    return buf.getvalue()


def quando(dia_atras: int) -> datetime:
    """Um momento no dia `dia_atras` (0 = hoje), no horário da feira, com
    mais movimento entre 10h e 12h e entre 14h e 17h."""
    base = (NOW.astimezone(BRT) - timedelta(days=dia_atras)).replace(
        minute=0, second=0, microsecond=0)
    hora = random.choices(range(9, 19), weights=[2, 6, 8, 7, 4, 7, 8, 8, 5, 2])[0]
    t = base.replace(hour=hora) + timedelta(minutes=random.randrange(60),
                                             seconds=random.randrange(60))
    t = t.astimezone(timezone.utc)
    return min(t, NOW - timedelta(minutes=5))


f = make_session_factory(make_engine(URL))
with f() as s:
    admin = s.scalar(select(AdminUser).where(AdminUser.email == "admin@expogo.com"))
    edition = s.scalar(select(Edition).where(Edition.slug == "abcasa-2026"))
    # Expositores reais da edição, com o código do pacote (EXP...).
    rows = s.execute(
        select(ExhibitorSpace, Exhibitor)
        .join(ExhibitorSpaceLink, ExhibitorSpaceLink.space_id == ExhibitorSpace.id)
        .join(Exhibitor, Exhibitor.id == ExhibitorSpaceLink.exhibitor_id)
        .where(ExhibitorSpace.edition_id == edition.id, Exhibitor.external_code.is_not(None))
    ).all()
    por_espaco = {}
    for sp, ex in rows:
        por_espaco.setdefault(sp.id, (sp, ex))
    todos = list(por_espaco.values())
    dani = next((r for r in todos if r[1].name.upper().startswith("DANI DECOR")), None)
    assert dani, "DANI DECORAÇÕES não encontrada"
    outros = [r for r in todos if r is not dani]
    random.shuffle(outros)
    ativos = [dani] + outros[:14]          # com responsável e publicações
    movimento = [dani] + outros[:40]       # com métricas (ranking)

    # ---- visitantes fictícios (contas do app) ----
    senha_hash = hash_password(SENHA)
    visitantes = []
    for i in range(60):
        nome = f"{random.choice(PRIMEIROS)} {random.choice(SOBRENOMES)}"
        u = AppUser(email=f"visitante{i + 1:02d}@{DOMAIN}", name=nome, public_name=nome,
                    password_hash=senha_hash,
                    email_verified_at=NOW - timedelta(days=random.randrange(1, 9)),
                    created_at=NOW - timedelta(days=random.randrange(8, 12)))
        s.add(u)
        visitantes.append(u)
    s.flush()
    manifest["app_users"] += [u.id for u in visitantes]

    # ---- expositores ativos, com responsável fictício ----
    responsaveis = {}
    for n, (sp, ex) in enumerate(ativos):
        if sp.status != SpaceStatus.ATIVO:
            manifest["spaces_ativados"].append({"id": sp.id, "status": sp.status.value,
                                                "enabled_at": None, "enabled_by": sp.enabled_by_admin_id})
            sp.status = SpaceStatus.ATIVO
            sp.enabled_at = NOW - timedelta(days=12)
            sp.enabled_by_admin_id = admin.id
        email = f"dani@{DOMAIN}" if n == 0 else f"responsavel{n:02d}@{DOMAIN}"
        nome = "Daniela (DANI DECORAÇÕES)" if n == 0 else f"Responsável {ex.name.title()[:40]}"
        u = AppUser(email=email, name=nome, public_name=ex.name[:60], password_hash=senha_hash,
                    email_verified_at=NOW - timedelta(days=12),
                    created_at=NOW - timedelta(days=13))
        s.add(u)
        s.flush()
        m = ExhibitorMembership(user_id=u.id, space_id=sp.id, role=MembershipRole.RESPONSAVEL,
                                status=MembershipStatus.ATIVO, granted_by_admin_id=admin.id,
                                created_at=NOW - timedelta(days=12),
                                updated_at=NOW - timedelta(days=12))
        s.add(m)
        s.flush()
        manifest["app_users"].append(u.id)
        manifest["memberships"].append(m.id)
        responsaveis[sp.id] = (u, m)
    s.commit()

    # ---- publicações com fotos (pelo serviço real, mesmas regras do portal) ----
    storage = pubs.image_storage(STORAGE)
    for n, (sp, ex) in enumerate(ativos):
        u, m = responsaveis[sp.id]
        quantas = 3 if n == 0 else random.choice([1, 2])
        for k in range(quantas):
            s.expire_all()
            sp_ = s.get(ExhibitorSpace, sp.id)
            m_ = s.get(ExhibitorMembership, m.id)
            ctx = ExhibitorContext(Principal(s.get(AppUser, u.id), None), sp_, m_,
                                   effective_permissions(m_))
            legenda = LEGENDAS[(n + k) % len(LEGENDAS)]
            pub = pubs.create(s, ctx, f"{ex.name[:60]} · novidade {k + 1}", legenda)
            for j in range(1 if k else 2):
                pubs.add_image(s, ctx, pub.public_id,
                               foto(ex.name, ["Coleção 2026", "Pronta entrega", "Lançamento"][(k + j) % 3],
                                    CORES[(n + k + j) % len(CORES)]), storage)
            pubs.publish(s, ctx, pub.public_id)
            quando_pub = quando(random.randrange(0, DIAS))
            pub.published_at = pub.created_at = pub.updated_at = quando_pub
            s.flush()
            manifest["publications"].append(pub.id)
            # curtidas/reações e comentários de visitantes fictícios
            n_likes = random.randint(18, 32) if n == 0 else random.randint(3, 16)
            for v in random.sample(visitantes, n_likes):
                kind = random.choices(["curtir", "amei", "quero_ver", "parabens", "uau"],
                                      weights=[5, 3, 3, 1, 1])[0]
                s.add(PublicationLike(publication_id=pub.id, user_id=v.id, kind=kind,
                                      created_at=quando_pub + timedelta(minutes=random.randrange(5, 600))))
                manifest["likes"].append([pub.id, v.id])
            for v in random.sample(visitantes, random.randint(2, 6) if n == 0 else random.randint(0, 3)):
                c = PublicationComment(publication_id=pub.id, user_id=v.id,
                                       body=random.choice(COMENTARIOS),
                                       created_at=quando_pub + timedelta(minutes=random.randrange(10, 900)))
                s.add(c)
                s.flush()
                manifest["comments"].append(c.id)
            s.commit()

    # ---- movimento do app: rotas, navegações, chegadas, favoritos, visitas ----
    def evento(kind, sp, ex, t, journey=None):
        e = MetricEvent(event_id=str(uuid.uuid4()), kind=kind, edition_id=edition.id,
                        space_id=sp.id, exhibitor_code=ex.external_code, journey_id=journey,
                        occurred_at=t, received_at=t + timedelta(seconds=random.randint(2, 90)))
        s.add(e)
        return e

    eventos = []
    for idx, (sp, ex) in enumerate(movimento):
        if idx == 0:   # DANI DECORAÇÕES: o destaque da apresentação
            chegadas, rotas_extra, favoritos, visitas = 30, 16, 22, 26
        else:
            chegadas = random.randint(2, 18)
            rotas_extra = random.randint(1, 9)
            favoritos = random.randint(0, 12)
            visitas = random.randint(0, 14)
        for c in range(chegadas + rotas_extra + random.randint(1, 5)):
            t = quando(random.randrange(0, DIAS))
            eventos.append(evento(MetricKind.ROTA_SOLICITADA, sp, ex, t))
            if c < chegadas + random.randint(0, 4):
                j = str(uuid.uuid4())
                eventos.append(evento(MetricKind.NAVEGACAO_INICIADA, sp, ex,
                                      t + timedelta(seconds=random.randint(20, 120)), j))
                if c < chegadas:
                    eventos.append(evento(MetricKind.CHEGADA_CONFIRMADA, sp, ex,
                                          t + timedelta(minutes=random.randint(3, 14)), j))
        for _ in range(favoritos):
            eventos.append(evento(MetricKind.FAVORITO_ADICIONADO, sp, ex, quando(random.randrange(0, DIAS))))
        for _ in range(visitas):
            eventos.append(evento(MetricKind.VISITA_MARCADA, sp, ex, quando(random.randrange(0, DIAS))))
    s.flush()
    manifest["metric_events"] = [e.id for e in eventos]
    s.commit()

OUT.write_text(json.dumps(manifest, indent=1), encoding="utf-8")
print("visitantes:", 60, "| expositores ativos:", len(ativos),
      "| publicações:", len(manifest["publications"]),
      "| curtidas:", len(manifest["likes"]), "| comentários:", len(manifest["comments"]),
      "| eventos:", len(manifest["metric_events"]))
print("DANI DECORAÇÕES: login dani@" + DOMAIN)
