"""Movimento fictício para a BONATTO PRESENTES (segundo destaque), SEM
acesso: nenhuma conta, vínculo ou convite. O autor envia o convite ao vivo e
o primeiro acesso já encontra o dashboard preenchido."""
import json
import os
import random
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

from sqlalchemy import select

from app.db import make_engine, make_session_factory
from app.models import (Edition, Exhibitor, ExhibitorSpace, ExhibitorSpaceLink,
                        MetricEvent, MetricKind)

URL = os.environ["EXPOGO_ADMIN_DATABASE_URL"]
assert URL.endswith("/expogo_apresentacao"), "só no banco da apresentação"
MAN = Path(__file__).with_name("manifesto_apresentacao.json")
random.seed(2027)
NOW = datetime.now(timezone.utc)
BRT = timezone(timedelta(hours=-3))


def quando(dia: int) -> datetime:
    base = (NOW.astimezone(BRT) - timedelta(days=dia)).replace(minute=0, second=0, microsecond=0)
    hora = random.choices(range(9, 19), weights=[2, 6, 8, 7, 4, 7, 8, 8, 5, 2])[0]
    t = base.replace(hour=hora) + timedelta(minutes=random.randrange(60), seconds=random.randrange(60))
    return min(t.astimezone(timezone.utc), NOW - timedelta(minutes=5))


f = make_session_factory(make_engine(URL))
with f() as s:
    edition = s.scalar(select(Edition).where(Edition.slug == "abcasa-2026"))
    sp, ex = s.execute(
        select(ExhibitorSpace, Exhibitor)
        .join(ExhibitorSpaceLink, ExhibitorSpaceLink.space_id == ExhibitorSpace.id)
        .join(Exhibitor, Exhibitor.id == ExhibitorSpaceLink.exhibitor_id)
        .where(ExhibitorSpace.edition_id == edition.id,
               ExhibitorSpace.display_name.ilike("BONATTO%"))).first()
    ids = []

    def ev(kind, t, j=None):
        e = MetricEvent(event_id=str(uuid.uuid4()), kind=kind, edition_id=edition.id,
                        space_id=sp.id, exhibitor_code=ex.external_code, journey_id=j,
                        occurred_at=t, received_at=t + timedelta(seconds=random.randint(2, 90)))
        s.add(e)
        return e

    eventos = []
    chegadas, extras = 26, 12
    for c in range(chegadas + extras + 3):
        t = quando(random.randrange(0, 7))
        eventos.append(ev(MetricKind.ROTA_SOLICITADA, t))
        if c < chegadas + 3:
            j = str(uuid.uuid4())
            eventos.append(ev(MetricKind.NAVEGACAO_INICIADA, t + timedelta(seconds=random.randint(20, 120)), j))
            if c < chegadas:
                eventos.append(ev(MetricKind.CHEGADA_CONFIRMADA, t + timedelta(minutes=random.randint(3, 14)), j))
    for _ in range(19):
        eventos.append(ev(MetricKind.FAVORITO_ADICIONADO, quando(random.randrange(0, 7))))
    for _ in range(21):
        eventos.append(ev(MetricKind.VISITA_MARCADA, quando(random.randrange(0, 7))))
    s.flush()
    ids = [e.id for e in eventos]
    s.commit()
    print(sp.display_name, ex.external_code, "eventos:", len(ids),
          "| rotas:", chegadas + extras + 3, "| chegadas:", chegadas)

m = json.loads(MAN.read_text(encoding="utf-8"))
m["metric_events"] += ids
m["bonatto_space_id"] = sp.id
MAN.write_text(json.dumps(m, indent=1), encoding="utf-8")
