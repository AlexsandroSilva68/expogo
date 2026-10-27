"""Administradores: criação (só pela linha de comando) e autenticação."""

from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import AdminUser, utcnow
from .security import hash_password, verify_password


def normalize_email(email: str) -> str:
    return (email or "").strip().lower()


def create_admin(session: Session, email: str, password: str) -> AdminUser:
    email = normalize_email(email)
    if "@" not in email:
        raise ValueError("e-mail inválido")
    if session.scalar(select(AdminUser.id).where(AdminUser.email == email)):
        raise ValueError("já existe um administrador com esse e-mail")
    admin = AdminUser(email=email, password_hash=hash_password(password))
    session.add(admin)
    session.flush()
    return admin


def authenticate(session: Session, email: str, password: str) -> AdminUser | None:
    """O administrador ativo com essa senha, ou `None` (sem dizer por quê)."""
    admin = session.scalar(
        select(AdminUser).where(AdminUser.email == normalize_email(email))
    )
    ok = verify_password(admin.password_hash if admin else None, password)
    if not ok or admin is None or not admin.is_active:
        return None
    admin.last_login_at = utcnow()
    session.flush()
    return admin
