"""Comandos do administrador para os espaços dos expositores (F6.1)."""

from __future__ import annotations

import pytest
from sqlalchemy import select

from app import cli
from app.admins import create_admin
from app.config import Settings
from app.db import make_engine, make_session_factory
from app.mailer import MailKind, MemoryMailer
from app.models import Base, Edition, EditionRevision, Exhibitor, ExhibitorSpace, SpaceStatus

from .conftest import TEST_DATABASE_URL


@pytest.fixture
def settings(tmp_path):
    if not TEST_DATABASE_URL.startswith("sqlite"):
        pytest.skip("usa um banco SQLite próprio")
    s = Settings(
        database_url=f"sqlite:///{tmp_path / 'cli.db'}",
        secret_key="x" * 40,
        storage_dir=str(tmp_path / "plantas"),
    )
    engine = make_engine(s.database_url)
    Base.metadata.create_all(engine)
    with make_session_factory(engine)() as db:
        create_admin(db, "adm@x.com", "senha-de-admin-forte")
        edition = Edition(slug="abcasa-2026", name="ABCasa 2026")
        edition.revisions.append(EditionRevision(package_version=1))
        db.add(edition)
        db.flush()
        db.add(Exhibitor(revision_id=edition.revisions[0].id, name="EMPRESA A"))
        db.commit()
    engine.dispose()
    return s


def run(settings, capsys, *args, mailer=None) -> tuple[int, str]:
    code = cli.main(list(args), settings=settings, mailer=mailer)
    out = capsys.readouterr()
    return code, out.out + out.err


def test_fluxo_do_administrador(settings, capsys):
    code, out = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                    "--name", "Empresa A", "--admin", "adm@x.com")
    assert code == 0
    public_id = out.split(": ")[-1].strip()
    assert run(settings, capsys, "space-link", "--space", public_id,
               "--exhibitor", "1", "--admin", "adm@x.com")[0] == 0
    assert run(settings, capsys, "space-enable", "--space", public_id,
               "--admin", "adm@x.com")[0] == 0
    # Sem provedor de e-mail, o convite falha (nada é simulado).
    code, out = run(settings, capsys, "space-invite-owner", "--space", public_id,
                    "--email", "dono@a.com", "--admin", "adm@x.com")
    assert code == 1 and "e-mails" in out
    mailer = MemoryMailer()
    code, _ = run(settings, capsys, "space-invite-owner", "--space", public_id,
                  "--email", "dono@a.com", "--admin", "adm@x.com", mailer=mailer)
    assert code == 0
    assert mailer.last(MailKind.INVITATION, "dono@a.com").data["exhibitor"] == "Empresa A"
    code, out = run(settings, capsys, "space-list", "--edition", "abcasa-2026")
    assert public_id in out and "ativo" in out
    engine = make_engine(settings.database_url)
    with make_session_factory(engine)() as db:
        space = db.scalar(select(ExhibitorSpace))
        assert space.status == SpaceStatus.ATIVO and space.enabled_by_admin_id == 1
    engine.dispose()


def test_exige_administrador_ativo(settings, capsys):
    code, out = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                    "--name", "X", "--admin", "ninguem@x.com")
    assert code == 1 and "administrador" in out
