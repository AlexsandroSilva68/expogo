"""Comandos do administrador para os espaços dos expositores (F6.1)."""

from __future__ import annotations

import pytest
from sqlalchemy import select

from app import cli
from app.admins import create_admin
from app.config import Settings
from app.db import make_engine, make_session_factory
from app.mailer import MailKind, MemoryMailer
from app.models import (
    Base,
    Edition,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorSpace,
    SpaceStatus,
)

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


ADMIN_PASSWORD = "senha-de-admin-forte"


def run(settings, capsys, *args, mailer=None, password=ADMIN_PASSWORD) -> tuple[int, str]:
    """Roda o comando; a senha do administrador vem do "terminal" simulado
    (nunca de argumento)."""
    code = cli.main(list(args), settings=settings, mailer=mailer,
                    read_password=lambda prompt: password)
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


def test_cli_usa_os_servicos_e_registra_o_administrador(settings, capsys):
    """F6.2 / E1: os comandos gravam o histórico com o administrador de
    `--admin`, e os novos comandos usam os mesmos serviços do painel."""
    from app.models import ExhibitorSpaceEvent, SpaceEventKind

    code, out = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                    "--name", "Empresa A", "--admin", "adm@x.com")
    public_id = out.split(": ")[-1].strip()
    run(settings, capsys, "space-link", "--space", public_id,
        "--exhibitor", "1", "--admin", "adm@x.com")
    run(settings, capsys, "space-enable", "--space", public_id, "--admin", "adm@x.com")
    code, out = run(settings, capsys, "space-enable", "--space", public_id,
                    "--admin", "adm@x.com")
    assert code == 0 and "já estava ativo" in out
    mailer = MemoryMailer()
    run(settings, capsys, "space-invite-owner", "--space", public_id,
        "--email", "dono@a.com", "--admin", "adm@x.com", mailer=mailer)
    engine = make_engine(settings.database_url)
    with make_session_factory(engine)() as db:
        convite = db.scalar(select(ExhibitorInvitation.id))
    code, out = run(settings, capsys, "space-revoke-invite", "--space", public_id,
                    "--invitation", str(convite), "--admin", "adm@x.com")
    assert (code, out.strip()) == (0, "Convite revogado.")
    code, out = run(settings, capsys, "space-revoke-invite", "--space", public_id,
                    "--invitation", str(convite), "--admin", "adm@x.com")
    assert "já estava revogado" in out
    code, out = run(settings, capsys, "space-unlink", "--space", public_id,
                    "--revision", "1", "--admin", "adm@x.com")
    assert code == 0 and "EMPRESA A" in out
    code, out = run(settings, capsys, "space-show", "--edition", "abcasa-2026",
                    "--space", public_id)
    assert "desassociado por adm@x.com" in out
    with make_session_factory(engine)() as db:
        eventos = db.execute(select(ExhibitorSpaceEvent.kind, ExhibitorSpaceEvent.admin_id)
                             .order_by(ExhibitorSpaceEvent.id)).all()
    engine.dispose()
    assert [k for k, _ in eventos] == [
        SpaceEventKind.CRIADO, SpaceEventKind.ASSOCIADO, SpaceEventKind.HABILITADO,
        SpaceEventKind.CONVITE_EMITIDO, SpaceEventKind.CONVITE_REVOGADO,
        SpaceEventKind.DESASSOCIADO,
    ]
    assert {a for _, a in eventos} == {1}


def test_cli_sem_administrador_nao_registra_nada(settings, capsys):
    from app.models import ExhibitorSpaceEvent

    code, _ = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                  "--name", "X", "--admin", "ninguem@x.com")
    assert code == 1
    engine = make_engine(settings.database_url)
    with make_session_factory(engine)() as db:
        assert db.scalar(select(ExhibitorSpaceEvent.id)) is None
    engine.dispose()


def test_cli_exige_a_senha_do_administrador(settings, capsys):
    """Senha errada: nada é feito, nada é registrado, a falha conta para o
    limite, e a senha não aparece na saída."""
    from app.models import ExhibitorSpaceEvent, LoginAttempt

    code, out = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                    "--name", "X", "--admin", "adm@x.com", password="senha-errada-123")
    assert code == 1 and "senha incorretos" in out
    assert "senha-errada-123" not in out
    engine = make_engine(settings.database_url)
    with make_session_factory(engine)() as db:
        assert db.scalar(select(ExhibitorSpace.id)) is None
        assert db.scalar(select(ExhibitorSpaceEvent.id)) is None
        assert db.scalar(select(LoginAttempt.email)) == "adm@x.com"
    engine.dispose()
    # A senha certa funciona e limpa as falhas.
    code, _ = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                  "--name", "X", "--admin", "adm@x.com")
    assert code == 0
    with make_session_factory(make_engine(settings.database_url))() as db:
        assert db.scalar(select(LoginAttempt.id)) is None


def test_cli_bloqueia_depois_de_muitas_tentativas(settings, capsys):
    for _ in range(5):
        run(settings, capsys, "space-create", "--edition", "abcasa-2026",
            "--name", "X", "--admin", "adm@x.com", password="errada-errada-1")
    code, out = run(settings, capsys, "space-create", "--edition", "abcasa-2026",
                    "--name", "X", "--admin", "adm@x.com")
    assert code == 1 and "muitas tentativas" in out


def test_cli_consultas_nao_pedem_senha(settings, capsys):
    def nao_pode(prompt):
        raise AssertionError("consulta não deveria pedir senha")

    code = cli.main(["space-list", "--edition", "abcasa-2026"], settings=settings,
                    read_password=nao_pode)
    assert code == 0
