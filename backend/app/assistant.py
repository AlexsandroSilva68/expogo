"""Assistente "Pergunte" do app: perguntas em linguagem natural sobre a
feira, respondidas **só** com a base publicada da edição.

Fluxo:

1. A base vem do pacote publicado da edição (`expositores.csv` e
   `pois.csv`), o mesmo que o app baixa. Nada de tabela nova.
2. O modelo de linguagem (Gemini, por padrão) recebe a pergunta, a base
   em texto compacto e regras fixas: responder só com a base, nunca
   inventar estande, distância ou tempo, devolver JSON.
3. Cada lugar devolvido é **conferido contra a base**; o que não existe é
   descartado. O texto da resposta não carrega códigos internos.

O app usa os lugares para "Como chegar", no fluxo de rota que já existe:
o assistente nunca calcula rota nem afirma posição do visitante.

Só a pergunta e os dados públicos da feira vão ao provedor — nada da
conta, favoritos, visitas ou gastos.
"""

from __future__ import annotations

import csv
import io
import json
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Protocol

MAX_QUESTION = 300
MAX_PLACES = 8

PROMPT = """Você é o assistente do ExpoGo, app de navegação da feira {feira}.
Responda em português do Brasil, em no máximo 3 frases curtas.

Regras obrigatórias:
- Use SOMENTE a base abaixo (expositores e pontos de interesse). Se a resposta
  não estiver nela, diga que não encontrou na base da feira.
- Nunca invente expositor, estande, categoria, produto, horário, preço,
  distância, tempo de caminhada ou posição do visitante.
- O app não sabe onde o visitante está: não diga "perto de você".
- Não mostre códigos internos (como EXP001 ou POI001) no texto da resposta.
- Em "lugares", liste até {max_lugares} lugares da base que respondem à
  pergunta, com o tipo ("expositor" ou "poi") e o código exato da base.
- Para chegar a um lugar, o visitante toca em "Como chegar" no cartão: não
  descreva caminhos.

Base de expositores (código | nome | categoria | referência):
{expositores}

Base de pontos de interesse (código | nome | tipo | rua | avenida):
{pois}

Pergunta do visitante: {pergunta}"""

#: Formato da resposta pedido ao modelo (JSON Schema do Gemini).
RESPONSE_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "resposta": {"type": "STRING"},
        "lugares": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "properties": {
                    "tipo": {"type": "STRING", "enum": ["expositor", "poi"]},
                    "codigo": {"type": "STRING"},
                },
                "required": ["tipo", "codigo"],
            },
        },
    },
    "required": ["resposta", "lugares"],
}


class AssistantError(RuntimeError):
    """O modelo não respondeu ou respondeu fora do formato."""


class AssistantModel(Protocol):
    """Quem gera a resposta: recebe o prompt e devolve o JSON já lido."""

    def generate(self, prompt: str) -> dict: ...


@dataclass(frozen=True)
class Place:
    kind: str  # "expositor" ou "poi"
    code: str
    name: str
    detail: str | None


@dataclass(frozen=True)
class Catalog:
    fair: str
    places: dict[tuple[str, str], Place]
    exhibitor_lines: str
    poi_lines: str


def _rows(data: bytes) -> list[dict[str, str]]:
    text = data.decode("utf-8-sig")
    return list(csv.DictReader(io.StringIO(text)))


def _clean(value: str | None) -> str:
    return " ".join((value or "").split())


def build_catalog(fair: str, expositores_csv: bytes, pois_csv: bytes | None) -> Catalog:
    """A base em texto compacto (para o modelo) e indexada (para conferir
    a resposta)."""
    places: dict[tuple[str, str], Place] = {}
    exhibitor_lines = []
    for row in _rows(expositores_csv):
        code = _clean(row.get("id_expositor"))
        name = _clean(row.get("nome"))
        if not code or not name:
            continue
        category = _clean(row.get("categoria")) or None
        reference = _clean(row.get("referencia_proxima")) or None
        places[("expositor", code)] = Place("expositor", code, name, category)
        exhibitor_lines.append(" | ".join([code, name, category or "", reference or ""]))
    poi_lines = []
    for row in _rows(pois_csv) if pois_csv else []:
        code = _clean(row.get("id_poi"))
        name = _clean(row.get("nome_curto")) or _clean(row.get("nome"))
        if not code or not name:
            continue
        kind = _clean(row.get("tipo_funcional")) or None
        places[("poi", code)] = Place("poi", code, name, kind)
        poi_lines.append(" | ".join([
            code, name, kind or "", _clean(row.get("rua")), _clean(row.get("avenida")),
        ]))
    return Catalog(fair, places, "\n".join(exhibitor_lines), "\n".join(poi_lines))


def build_prompt(catalog: Catalog, question: str) -> str:
    return PROMPT.format(
        feira=catalog.fair,
        max_lugares=MAX_PLACES,
        expositores=catalog.exhibitor_lines or "(nenhum)",
        pois=catalog.poi_lines or "(nenhum)",
        pergunta=question,
    )


def answer(model: AssistantModel, catalog: Catalog, question: str) -> dict[str, object]:
    """Pergunta ao modelo e devolve só o que a base confirma."""
    raw = model.generate(build_prompt(catalog, question))
    text = raw.get("resposta") if isinstance(raw, dict) else None
    if not isinstance(text, str) or not text.strip():
        raise AssistantError("resposta sem texto")
    found: list[Place] = []
    seen: set[tuple[str, str]] = set()
    items = raw.get("lugares") if isinstance(raw.get("lugares"), list) else []
    for item in items:
        if not isinstance(item, dict):
            continue
        key = (str(item.get("tipo", "")).strip(), str(item.get("codigo", "")).strip())
        place = catalog.places.get(key)
        # Lugar fora da base (inventado ou com código errado): descartado.
        if place is None or key in seen:
            continue
        seen.add(key)
        found.append(place)
        if len(found) == MAX_PLACES:
            break
    return {
        "resposta": text.strip(),
        "lugares": [
            {"tipo": p.kind, "codigo": p.code, "nome": p.name, "detalhe": p.detail}
            for p in found
        ],
    }


class GeminiModel:
    """Gemini pela API REST (`generateContent`), com resposta em JSON.

    - **Modelo principal** com raciocínio reduzido (`thinkingLevel`):
      responde em poucos segundos, dentro do prazo do app.
    - **Reserva:** se o principal estiver sobrecarregado (503/429), falhar
      ou estourar o prazo, uma única nova tentativa vai ao modelo de
      reserva (mais leve). Os dois prazos somados ficam abaixo do prazo de
      resposta do app (15 s).

    Só a biblioteca padrão: nenhuma dependência nova no servidor."""

    URL = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"

    def __init__(
        self,
        api_key: str,
        model: str,
        *,
        fallback_model: str | None = "gemini-3.5-flash-lite",
        thinking_level: str | None = "low",
        timeout: float = 8.0,
        fallback_timeout: float = 5.0,
    ):
        self._key = api_key
        self._model = model
        self._fallback = fallback_model if fallback_model != model else None
        self._thinking = thinking_level
        self._timeout = timeout
        self._fallback_timeout = fallback_timeout

    def generate(self, prompt: str) -> dict:
        try:
            return self._call(self._model, prompt, self._thinking, self._timeout)
        except AssistantError:
            if self._fallback is None:
                raise
            return self._call(self._fallback, prompt, None, self._fallback_timeout)

    def _call(self, model: str, prompt: str, thinking: str | None, timeout: float) -> dict:
        config: dict = {
            "temperature": 0.2,
            "responseMimeType": "application/json",
            "responseSchema": RESPONSE_SCHEMA,
        }
        if thinking:
            config["thinkingConfig"] = {"thinkingLevel": thinking}
        body = json.dumps({
            "contents": [{"role": "user", "parts": [{"text": prompt}]}],
            "generationConfig": config,
        }).encode()
        request = urllib.request.Request(
            self.URL.format(model=model),
            data=body,
            method="POST",
            # A chave vai no cabeçalho, nunca na URL (que pode parar em log).
            headers={"Content-Type": "application/json", "x-goog-api-key": self._key},
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                payload = json.loads(response.read().decode())
        except (urllib.error.URLError, TimeoutError, ValueError) as error:
            raise AssistantError(
                f"falha na chamada ao Gemini ({model}): {type(error).__name__}") from error
        try:
            text = payload["candidates"][0]["content"]["parts"][0]["text"]
            return json.loads(text)
        except (KeyError, IndexError, TypeError, ValueError) as error:
            raise AssistantError(f"resposta do Gemini ({model}) fora do formato") from error
