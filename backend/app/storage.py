"""Armazenamento das imagens das plantas.

Os arquivos são **endereçados pelo conteúdo** (SHA-256) e imutáveis: o mesmo
arquivo pode ser usado por várias revisões (duplicar uma edição não copia
bytes), e nenhuma revisão consegue alterar a imagem de outra. O banco guarda
só os metadados (hash, tamanho, tipo e dimensões).
"""

from __future__ import annotations

import hashlib
import os
import struct
import tempfile
from dataclasses import dataclass
from pathlib import Path

#: Tamanho máximo aceito para uma planta (30 MB).
MAX_PLAN_BYTES = 30 * 1024 * 1024
#: Maior lado aceito, em pixels.
MAX_DIMENSION = 20000


class ImageError(ValueError):
    """Arquivo recusado; a mensagem é mostrada ao administrador."""


@dataclass(frozen=True)
class ImageInfo:
    content_type: str
    width: int
    height: int


def _png_info(data: bytes) -> ImageInfo | None:
    if not data.startswith(b"\x89PNG\r\n\x1a\n") or len(data) < 24:
        return None
    if data[12:16] != b"IHDR":
        return None
    width, height = struct.unpack(">II", data[16:24])
    return ImageInfo("image/png", width, height)


#: Marcadores JPEG que trazem as dimensões (SOF0–SOF15, menos DHT/JPG/DAC).
_SOF_MARKERS = set(range(0xC0, 0xD0)) - {0xC4, 0xC8, 0xCC}


def _jpeg_info(data: bytes) -> ImageInfo | None:
    if not data.startswith(b"\xff\xd8"):
        return None
    i = 2
    while i + 4 <= len(data):
        if data[i] != 0xFF:
            return None
        marker = data[i + 1]
        if marker == 0xFF:  # preenchimento
            i += 1
            continue
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        length = struct.unpack(">H", data[i + 2 : i + 4])[0]
        if marker in _SOF_MARKERS:
            if i + 9 > len(data):
                return None
            height, width = struct.unpack(">HH", data[i + 5 : i + 9])
            return ImageInfo("image/jpeg", width, height)
        i += 2 + length
    return None


def inspect_image(data: bytes) -> ImageInfo:
    """Tipo e dimensões de uma planta PNG ou JPEG, ou [ImageError]."""
    if not data:
        raise ImageError("Envie o arquivo da planta.")
    if len(data) > MAX_PLAN_BYTES:
        raise ImageError("A planta pode ter no máximo 30 MB.")
    info = _png_info(data) or _jpeg_info(data)
    if info is None:
        raise ImageError("Formato não suportado: envie a planta em PNG ou JPEG.")
    if not (0 < info.width <= MAX_DIMENSION and 0 < info.height <= MAX_DIMENSION):
        raise ImageError("Dimensões da imagem inválidas.")
    return info


class PlanStorage:
    def __init__(self, root: Path) -> None:
        self.root = root

    def path_for(self, sha256: str) -> Path:
        return self.root / sha256[:2] / f"{sha256}.bin"

    def save(self, data: bytes) -> str:
        """Grava (se ainda não existir) e devolve o SHA-256 do conteúdo."""
        sha256 = hashlib.sha256(data).hexdigest()
        target = self.path_for(sha256)
        if target.exists():
            return sha256
        target.parent.mkdir(parents=True, exist_ok=True)
        # Escrita atômica: arquivo temporário na mesma pasta, depois rename.
        fd, tmp = tempfile.mkstemp(dir=target.parent, suffix=".tmp")
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, target)
        except BaseException:
            Path(tmp).unlink(missing_ok=True)
            raise
        return sha256
