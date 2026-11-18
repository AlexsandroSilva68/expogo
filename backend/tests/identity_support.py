"""Apoio dos testes de identidade (F6.1): contas, sessões, espaços e
convites montados pela própria API ou pelos serviços."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import timedelta

from fastapi.testclient import TestClient
from sqlalchemy import update
from sqlalchemy.orm import Session

from app import editions
from app import exhibitor_access as access
from app.admins import create_admin
from app.mailer import MailKind, MemoryMailer
from app.models import (
    AdminUser,
    Edition,
    Exhibitor,
    ExhibitorSpace,
    utcnow,
)

PASSWORD = "senha-forte-de-teste"
API = "/api/v1"


def auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def register(client: TestClient, email: str, name: str = "Pessoa", password: str = PASSWORD):
    return client.post(
        f"{API}/auth/register",
        json={"name": name, "email": email, "password": password},
    )


def verify(client: TestClient, mailer: MemoryMailer, email: str):
    token = mailer.last(MailKind.VERIFY_EMAIL, email).token
    return client.post(f"{API}/auth/email/verify", json={"token": token})


def verified_account(client: TestClient, mailer: MemoryMailer, email: str, name: str = "Pessoa") -> None:
    assert register(client, email, name).status_code == 202
    assert verify(client, mailer, email).status_code == 200


def login(client: TestClient, email: str, password: str = PASSWORD) -> str:
    response = client.post(
        f"{API}/auth/login", json={"email": email, "password": password}
    )
    assert response.status_code == 200, response.text
    return response.json()["access_token"]


def reader(client: TestClient, email: str = "leitor@exemplo.com") -> dict[str, str]:
    """Cabeçalho de uma conta de comprador verificada, para ler o feed (que
    exige a sessão do app). Cria a conta na primeira chamada do teste e
    reaproveita a sessão nas seguintes."""
    cache = client.__dict__.setdefault("_leitores", {})
    if email not in cache:
        assert register(client, email, "Leitor").status_code == 202
        assert verify(client, client.app.state.mailer, email).status_code == 200
        cache[email] = auth(login(client, email))
    return cache[email]


def portal_login(client: TestClient, email: str, password: str = PASSWORD):
    return client.post(
        f"{API}/portal/auth/login", json={"email": email, "password": password}
    )


def expire(db: Session, model, **where) -> None:
    """Leva a validade de linhas de [model] para o passado."""
    conditions = [getattr(model, k) == v for k, v in where.items()]
    db.execute(
        update(model).where(*conditions).values(expires_at=utcnow() - timedelta(seconds=1))
    )
    db.commit()


@dataclass
class World:
    """Uma edição com dois expositores cadastrados na revisão 1 e um
    espaço ativo (com cadastro associado) para cada um."""

    admin: AdminUser
    edition: Edition
    exhibitor_a: Exhibitor
    exhibitor_b: Exhibitor
    space_a: ExhibitorSpace
    space_b: ExhibitorSpace


def world(db: Session) -> World:
    admin = create_admin(db, "admin-f61@expogo.test", "senha-de-admin-forte")
    edition = editions.create_edition(
        db, slug="abcasa-2026", name="ABCasa 2026", created_by=admin
    )
    revision = edition.revisions[0]
    exhibitor_a = Exhibitor(revision_id=revision.id, name="EMPRESA A",
                            external_code="EXP001")
    exhibitor_b = Exhibitor(revision_id=revision.id, name="EMPRESA B",
                            external_code="EXP002")
    db.add_all([exhibitor_a, exhibitor_b])
    db.flush()
    space_a = access.create_space(db, edition, "Empresa A", admin)
    space_b = access.create_space(db, edition, "Empresa B", admin)
    access.link_exhibitor(db, space_a, exhibitor_a, admin)
    access.link_exhibitor(db, space_b, exhibitor_b, admin)
    access.enable_space(db, space_a, admin)
    access.enable_space(db, space_b, admin)
    db.commit()
    return World(admin, edition, exhibitor_a, exhibitor_b, space_a, space_b)


def linked_space(db: Session, w: World, name: str, code: str) -> ExhibitorSpace:
    """Espaço novo (pendente) **associado** a um cadastro novo da revisão
    da edição: a associação é exigida para habilitar e convidar."""
    revision = w.edition.revisions[0]
    exhibitor = Exhibitor(revision_id=revision.id, name=name.upper(), external_code=code)
    db.add(exhibitor)
    db.flush()
    space = access.create_space(db, w.edition, name, w.admin)
    access.link_exhibitor(db, space, exhibitor, w.admin)
    db.commit()
    return space


def invite_owner(db: Session, mailer: MemoryMailer, w: World, space: ExhibitorSpace, email: str) -> str:
    access.invite_owner(db, mailer, space, email, w.admin)
    db.commit()
    return mailer.last(MailKind.INVITATION, email).token


def accept(client: TestClient, token: str, invitation_token: str):
    return client.post(
        f"{API}/invitations/accept",
        json={"token": invitation_token},
        headers=auth(token),
    )


def owner_with_portal(
    client: TestClient, db: Session, mailer: MemoryMailer, w: World,
    space: ExhibitorSpace, email: str,
) -> str:
    """Conta verificada, aceite do convite do administrador e sessão de
    portal. Devolve o token do portal."""
    verified_account(client, mailer, email, "Acesso principal")
    mobile = login(client, email)
    assert accept(client, mobile, invite_owner(db, mailer, w, space, email)).status_code == 200
    response = portal_login(client, email)
    assert response.status_code == 200, response.text
    return response.json()["access_token"]


def staff(
    client: TestClient, mailer: MemoryMailer, portal_token: str,
    space: ExhibitorSpace, email: str, permissions: list[str],
) -> tuple[str, int]:
    """Funcionário convidado pelo responsável, com conta pessoal verificada.
    Devolve o token do app e o id do vínculo."""
    response = client.post(
        f"{API}/portal/exhibitors/{space.public_id}/invitations",
        json={"email": email, "permissions": permissions},
        headers=auth(portal_token),
    )
    assert response.status_code == 201, response.text
    verified_account(client, mailer, email, "Funcionário")
    token = login(client, email)
    accepted = accept(client, token, mailer.last(MailKind.INVITATION, email).token)
    assert accepted.status_code == 200, accepted.text
    team = client.get(
        f"{API}/portal/exhibitors/{space.public_id}/team", headers=auth(portal_token)
    ).json()["members"]
    membership_id = next(m["membership_id"] for m in team if m["email"] == email)
    return token, membership_id
