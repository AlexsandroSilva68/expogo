"""F6.2 / E2: entrega manual segura do convite de acesso principal.

O convite é gerado e mostrado **uma única vez**, na saída da linha de
comando, ao administrador autenticado; nada é enviado. O token não fica no
banco (só o hash), no histórico (que registra o canal) nem nas consultas.
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select
from sqlalchemy.exc import OperationalError

from app import cli
from app import exhibitor_access as access
from app.access_errors import AccessError
from app.admins import create_admin
from app.config import ConfigError, Settings
from app.db import make_engine, make_session_factory
from app.identity import secret_hash
from app.mailer import (
    DeliveryChannel,
    MailerUnavailable,
    MailKind,
    ManualDelivery,
    OutgoingEmail,
)
from app.models import (
    AppUser,
    Base,
    Edition,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    SpaceEventKind,
    utcnow,
)

from .conftest import TEST_DATABASE_URL

ADMIN_PASSWORD = "senha-de-admin-forte"


# ------------------------------------------------------------ ManualDelivery


def _owner_invite(token="t") -> OutgoingEmail:
    return OutgoingEmail(MailKind.INVITATION, "dono@a.com", token,
                         {"exhibitor": "A", "role": "responsavel"})


def test_entrega_manual_entrega_uma_vez():
    delivery = ManualDelivery()
    assert delivery.channel == DeliveryChannel.MANUAL and delivery.available
    delivery.send(_owner_invite("abc"))
    assert delivery.take().token == "abc"
    with pytest.raises(LookupError):
        delivery.take()
    with pytest.raises(MailerUnavailable):  # nem uma segunda mensagem
        delivery.send(_owner_invite("def"))


def test_entrega_manual_so_para_convite_de_acesso_principal():
    for message in (
        OutgoingEmail(MailKind.INVITATION, "f@a.com", "t", {"role": "funcionario"}),
        OutgoingEmail(MailKind.VERIFY_EMAIL, "c@a.com", "t"),
        OutgoingEmail(MailKind.RESET_PASSWORD, "c@a.com", "t"),
        OutgoingEmail(MailKind.ACCOUNT_EXISTS, "c@a.com"),
    ):
        with pytest.raises(MailerUnavailable):
            ManualDelivery().send(message)


# ------------------------------------------------------- linha de comando


@pytest.fixture
def base(tmp_path):
    """Banco SQLite próprio (arquivo), com administrador, edição, cadastro
    e um espaço habilitado e associado. Devolve (settings, public_id)."""
    if not TEST_DATABASE_URL.startswith("sqlite"):
        pytest.skip("usa um banco SQLite próprio")
    settings = Settings(
        database_url=f"sqlite:///{tmp_path / 'e2.db'}",
        secret_key="x" * 40,
        storage_dir=str(tmp_path / "plantas"),
    )
    engine = make_engine(settings.database_url)
    Base.metadata.create_all(engine)
    with make_session_factory(engine)() as db:
        admin = create_admin(db, "adm@x.com", ADMIN_PASSWORD)
        edition = Edition(slug="abcasa-2026", name="ABCasa 2026")
        edition.revisions.append(EditionRevision(package_version=1))
        db.add(edition)
        db.flush()
        exhibitor = Exhibitor(revision_id=edition.revisions[0].id, name="EMPRESA A")
        db.add(exhibitor)
        db.flush()
        space = access.create_space(db, edition, "Empresa A", admin)
        access.link_exhibitor(db, space, exhibitor, admin)
        access.enable_space(db, space, admin)
        db.commit()
        public_id = space.public_id
    engine.dispose()
    return settings, public_id


def run(settings, capsys, *args, password=ADMIN_PASSWORD, mailer=None):
    code = cli.main(list(args), settings=settings, mailer=mailer,
                    read_password=lambda prompt: password)
    out = capsys.readouterr()
    return code, out.out + out.err


def invite(settings, capsys, public_id, email="dono@a.com", **kw):
    return run(settings, capsys, "space-invite-owner", "--space", public_id,
               "--email", email, "--admin", "adm@x.com", "--manual", **kw)


def code_from(out: str) -> str:
    return next(line.split(": ", 1)[1] for line in out.splitlines()
                if line.startswith("Código do convite: "))


def db_of(settings):
    return make_session_factory(make_engine(settings.database_url))()


def test_manual_mostra_o_codigo_uma_vez_e_nao_diz_que_enviou(base, capsys):
    settings, public_id = base
    code, out = invite(settings, capsys, public_id)
    assert code == 0
    assert "GERADO" in out and "Não foi enviado" in out
    assert "enviado por e-mail" not in out
    token = code_from(out)
    assert out.count(token) == 1  # só o código (sem URL base, sem link)
    assert "EXPOGO_INVITE_BASE_URL não definida" in out
    with db_of(settings) as db:
        convite = db.scalar(select(ExhibitorInvitation))
        assert convite.token_hash == secret_hash(token)
        evento = db.scalar(select(ExhibitorSpaceEvent).where(
            ExhibitorSpaceEvent.kind == SpaceEventKind.CONVITE_EMITIDO))
        assert evento.delivery == "manual"
        for row in db.scalars(select(ExhibitorSpaceEvent)):
            for column in ExhibitorSpaceEvent.__table__.columns.keys():
                assert token not in str(getattr(row, column))
    # As consultas não mostram o token.
    for command in (["space-list", "--edition", "abcasa-2026"],
                    ["space-show", "--edition", "abcasa-2026", "--space", public_id]):
        code, out = run(settings, capsys, *command)
        assert code == 0 and token not in out and secret_hash(token) not in out


def test_link_com_a_url_base_e_token_no_fragmento(base, capsys):
    settings, public_id = base
    with_base = Settings(
        database_url=settings.database_url, secret_key=settings.secret_key,
        storage_dir=settings.storage_dir,
        invite_base_url="https://expogo.example/app/",
    )
    code, out = invite(with_base, capsys, public_id)
    token = code_from(out)
    assert f"Link: https://expogo.example/app/convite#t={token}" in out
    assert "?" not in out.split("Link: ", 1)[1].splitlines()[0]


@pytest.mark.parametrize("url", [
    "http://expogo.example", "ftp://x.example", "https://x.example/?a=1",
    "https://x.example/#f", "expogo.example",
])
def test_url_base_invalida_e_recusada(url, tmp_path):
    with pytest.raises(ConfigError):
        Settings(database_url="sqlite://", secret_key="x" * 40,
                 storage_dir=str(tmp_path), invite_base_url=url)


def test_url_base_local_por_http_e_aceita(tmp_path):
    Settings(database_url="sqlite://", secret_key="x" * 40, storage_dir=str(tmp_path),
             invite_base_url="http://localhost:8080")


def test_sem_canal_o_convite_nao_e_gerado(base, capsys):
    settings, public_id = base
    code, out = run(settings, capsys, "space-invite-owner", "--space", public_id,
                    "--email", "dono@a.com", "--admin", "adm@x.com")
    assert code == 1 and "não está disponível" in out
    with db_of(settings) as db:
        assert db.scalar(select(func.count(ExhibitorInvitation.id))) == 0
        assert db.scalar(select(func.count(ExhibitorSpaceEvent.id)).where(
            ExhibitorSpaceEvent.kind == SpaceEventKind.CONVITE_EMITIDO)) == 0


def test_senha_errada_nao_gera_nem_mostra_codigo(base, capsys):
    settings, public_id = base
    code, out = invite(settings, capsys, public_id, password="senha-errada-123")
    assert code == 1 and "Código do convite" not in out
    with db_of(settings) as db:
        assert db.scalar(select(func.count(ExhibitorInvitation.id))) == 0


def test_codigo_nao_aparece_se_a_transacao_falhar(base, capsys, monkeypatch):
    """A saída só é impressa depois da confirmação: um convite desfeito não
    tem o código mostrado."""
    settings, public_id = base
    real = cli.session_scope

    def falha_no_commit(factory):
        for session in real(factory):
            yield session
            raise OperationalError("COMMIT", {}, Exception("falha"))

    monkeypatch.setattr(cli, "session_scope", falha_no_commit)
    with pytest.raises(OperationalError):
        invite(settings, capsys, public_id)
    assert "Código do convite" not in capsys.readouterr().out


def _verified(db, email):
    user = AppUser(email=email, name="X", password_hash="h", email_verified_at=utcnow())
    db.add(user)
    db.commit()
    return user


def test_aceite_pela_conta_certa_e_recusa_da_errada(base, capsys):
    settings, public_id = base
    token = code_from(invite(settings, capsys, public_id)[1])
    with db_of(settings) as db:
        errada = _verified(db, "outra@a.com")
        with pytest.raises(AccessError) as e:
            access.accept_invitation(db, errada, token)
        assert e.value.code == "invitation_for_other_account"
        db.rollback()
        certa = _verified(db, "dono@a.com")
        membership = access.accept_invitation(db, certa, token)
        db.commit()
        assert membership.user_id == certa.id
        with pytest.raises(AccessError):  # uso único
            access.accept_invitation(db, certa, token)


def test_reemissao_revogacao_e_expiracao(base, capsys):
    settings, public_id = base
    primeiro = code_from(invite(settings, capsys, public_id)[1])
    segundo = code_from(invite(settings, capsys, public_id)[1])
    assert primeiro != segundo
    with db_of(settings) as db:
        assert db.scalar(select(ExhibitorSpaceEvent.kind).order_by(
            ExhibitorSpaceEvent.id.desc())) == SpaceEventKind.CONVITE_REEMITIDO
        user = _verified(db, "dono@a.com")
        with pytest.raises(AccessError):  # o anterior deixou de valer
            access.accept_invitation(db, user, primeiro)
        db.rollback()
        pendente = db.scalar(select(ExhibitorInvitation.id).where(
            ExhibitorInvitation.token_hash == secret_hash(segundo)))
    code, _ = run(settings, capsys, "space-revoke-invite", "--space", public_id,
                  "--invitation", str(pendente), "--admin", "adm@x.com")
    assert code == 0
    terceiro = code_from(invite(settings, capsys, public_id)[1])
    with db_of(settings) as db:
        user = db.scalar(select(AppUser))
        with pytest.raises(AccessError):  # revogado
            access.accept_invitation(db, user, segundo)
        db.rollback()
        db.execute(ExhibitorInvitation.__table__.update()
                   .where(ExhibitorInvitation.token_hash == secret_hash(terceiro))
                   .values(expires_at=utcnow()))
        db.commit()
        with pytest.raises(AccessError):  # expirado
            access.accept_invitation(db, user, terceiro)
        db.rollback()
        assert db.scalar(select(func.count(ExhibitorMembership.id))) == 0


def test_canal_email_registrado_quando_ha_provedor(base, capsys):
    from app.mailer import MemoryMailer

    settings, public_id = base
    mailer = MemoryMailer()
    code, out = run(settings, capsys, "space-invite-owner", "--space", public_id,
                    "--email", "dono@a.com", "--admin", "adm@x.com", mailer=mailer)
    assert code == 0 and "enviado por e-mail" in out
    assert mailer.last(MailKind.INVITATION).token not in out
    with db_of(settings) as db:
        assert db.scalar(select(ExhibitorSpaceEvent.delivery).where(
            ExhibitorSpaceEvent.kind == SpaceEventKind.CONVITE_EMITIDO)) == "email"


def test_entrega_manual_nao_serve_para_convite_de_funcionario(base, capsys):
    """D-D: o serviço de convite de funcionário com a entrega manual falha
    (nenhum convite fica gravado)."""
    settings, public_id = base
    token = code_from(invite(settings, capsys, public_id)[1])
    with db_of(settings) as db:
        dono = _verified(db, "dono@a.com")
        actor = access.accept_invitation(db, dono, token)
        db.commit()
        antes = db.scalar(select(func.count(ExhibitorInvitation.id)))
        with pytest.raises(MailerUnavailable):
            access.invite_staff(db, ManualDelivery(), actor, "f@a.com", [])
        db.rollback()
        assert db.scalar(select(func.count(ExhibitorInvitation.id))) == antes
        assert db.scalar(select(ExhibitorSpace.status)).value == "ativo"
