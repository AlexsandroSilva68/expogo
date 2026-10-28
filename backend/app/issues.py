"""Pendência de publicação: o texto mostrado ao administrador e, quando
existe, o endereço da tela que a resolve."""

from __future__ import annotations

from dataclasses import dataclass

from .models import EditionRevision


@dataclass(frozen=True)
class Issue:
    text: str
    url: str | None = None


def revision_base(revision: EditionRevision) -> str:
    return f"/admin/edicoes/{revision.edition_id}/revisoes/{revision.id}"
