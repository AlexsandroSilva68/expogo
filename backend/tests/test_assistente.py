"""Assistente "Pergunte": base da feira, conferência da resposta do modelo
e a rota da API. Nenhum teste chama o Gemini de verdade."""

import io
import json
from pathlib import Path

import pytest

from app import assistant
from app.assistant import AssistantError, GeminiModel, answer, build_catalog, build_prompt

BASE = Path(__file__).resolve().parents[2] / "assets" / "base_espacial"

EXPOSITORES = (
    "id_expositor,nome,categoria,regiao,referencia_proxima\n"
    "EXP001,3UD PLASTIC,Utilidades,Norte / Leste,Cruzamento Rua 11 × Avenida P\n"
    "EXP002,FLORES DA SERRA,Flores,Sul / Leste,Cruzamento Rua 6 × Avenida Q\n"
).encode()
POIS = (
    "id_poi,nome,nome_curto,tipo_funcional,zona,modelo_wc,via_acesso,rua,avenida\n"
    'POI002,Praça de Alimentação,Praça de Alimentação,ALIMENTAÇÃO,FEIRA,,,Rua 15,"Avenida H"\n'
).encode()


def catalogo():
    return build_catalog("ABCasa 2026", EXPOSITORES, POIS)


class FakeModel:
    def __init__(self, reply=None, error=None):
        self.reply = reply
        self.error = error
        self.prompts = []

    def generate(self, prompt):
        self.prompts.append(prompt)
        if self.error:
            raise self.error
        return self.reply


# ------------------------------------------------------------------ base


def test_base_real_do_pacote_entra_inteira():
    c = build_catalog(
        "ABCasa 2026",
        (BASE / "expositores.csv").read_bytes(),
        (BASE / "pois.csv").read_bytes(),
    )
    expositores = [p for p in c.places.values() if p.kind == "expositor"]
    assert len(expositores) == 372
    assert c.places[("expositor", "EXP001")].name == "3UD PLASTIC"
    assert any(p.kind == "poi" for p in c.places.values())


def test_prompt_traz_regras_base_e_pergunta_e_nada_do_visitante():
    prompt = build_prompt(catalogo(), "onde tem flores?")
    assert "SOMENTE a base" in prompt
    assert "distância" in prompt and "perto de você" in prompt
    assert "EXP002 | FLORES DA SERRA | Flores" in prompt
    assert "POI002 | Praça de Alimentação" in prompt
    assert prompt.endswith("Pergunta do visitante: onde tem flores?")


# ------------------------------------------------------- conferência


def test_lugares_inventados_ou_repetidos_sao_descartados():
    model = FakeModel({
        "resposta": "Encontrei um expositor de flores.",
        "lugares": [
            {"tipo": "expositor", "codigo": "EXP002"},
            {"tipo": "expositor", "codigo": "EXP999"},  # não existe
            {"tipo": "poi", "codigo": "EXP001"},  # tipo errado
            {"tipo": "expositor", "codigo": "EXP002"},  # repetido
            "lixo",
        ],
    })
    r = answer(model, catalogo(), "flores")
    assert r["resposta"] == "Encontrei um expositor de flores."
    assert r["lugares"] == [
        {"tipo": "expositor", "codigo": "EXP002", "nome": "FLORES DA SERRA", "detalhe": "Flores"},
    ]


def test_no_maximo_oito_lugares():
    linhas = "id_expositor,nome,categoria,regiao,referencia_proxima\n" + "".join(
        f"EXP{i:03d},LOJA {i},Decoração,,\n" for i in range(1, 21))
    c = build_catalog("ABCasa", linhas.encode(), None)
    model = FakeModel({"resposta": "Várias.", "lugares": [
        {"tipo": "expositor", "codigo": f"EXP{i:03d}"} for i in range(1, 21)]})
    assert len(answer(model, c, "decoração")["lugares"]) == assistant.MAX_PLACES


def test_resposta_sem_texto_e_erro():
    with pytest.raises(AssistantError):
        answer(FakeModel({"resposta": " ", "lugares": []}), catalogo(), "x")
    with pytest.raises(AssistantError):
        answer(FakeModel(["não é objeto"]), catalogo(), "x")


# ---------------------------------------------------------------- Gemini


def test_gemini_manda_a_chave_no_cabecalho_e_le_o_json(monkeypatch):
    seen = {}

    class Resp(io.BytesIO):
        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    def fake_urlopen(request, timeout):
        seen["url"] = request.full_url
        seen["headers"] = dict(request.header_items())
        seen["body"] = json.loads(request.data)
        inner = json.dumps({"resposta": "ok", "lugares": []})
        return Resp(json.dumps(
            {"candidates": [{"content": {"parts": [{"text": inner}]}}]}).encode())

    monkeypatch.setattr(assistant.urllib.request, "urlopen", fake_urlopen)
    out = GeminiModel("CHAVE-SECRETA", "gemini-teste").generate("pergunta")
    assert out == {"resposta": "ok", "lugares": []}
    assert "CHAVE-SECRETA" not in seen["url"]
    assert "gemini-teste:generateContent" in seen["url"]
    assert seen["headers"]["X-goog-api-key"] == "CHAVE-SECRETA"
    assert seen["body"]["generationConfig"]["responseMimeType"] == "application/json"


def test_gemini_fora_do_ar_vira_erro_do_assistente(monkeypatch):
    def boom(request, timeout):
        raise assistant.urllib.error.URLError("sem rede")

    monkeypatch.setattr(assistant.urllib.request, "urlopen", boom)
    with pytest.raises(AssistantError):
        GeminiModel("k", "m").generate("p")


# ------------------------------------------------------------------- API


URL = "/api/v1/assistente/abcasa-2026"


def test_sem_chave_responde_503_sem_simular(client):
    r = client.post(URL, json={"pergunta": "onde tem flores?"})
    assert r.status_code == 503
    assert r.json()["error"]["code"] == "assistant_unavailable"


@pytest.fixture
def com_modelo(app):
    model = FakeModel({"resposta": "Há um expositor de flores.", "lugares": [
        {"tipo": "expositor", "codigo": "EXP002"}, {"tipo": "expositor", "codigo": "EXP404"}]})
    app.state.assistant_model = model
    app.state.assistant_catalog = lambda request, db, slug: catalogo()
    return model


def test_pergunta_responde_so_com_lugares_da_base(client, com_modelo):
    r = client.post(URL, json={"pergunta": "  onde   tem flores? "})
    assert r.status_code == 200
    assert r.json() == {
        "resposta": "Há um expositor de flores.",
        "lugares": [{"tipo": "expositor", "codigo": "EXP002",
                     "nome": "FLORES DA SERRA", "detalhe": "Flores"}],
    }
    assert com_modelo.prompts[0].endswith("Pergunta do visitante: onde tem flores?")


def test_pergunta_vazia_longa_ou_com_campo_extra_e_recusada(client, com_modelo):
    assert client.post(URL, json={"pergunta": ""}).status_code == 422
    assert client.post(URL, json={"pergunta": "x" * 301}).status_code == 422
    assert client.post(URL, json={"pergunta": "oi", "email": "a@b.c"}).status_code == 422
    assert com_modelo.prompts == []


def test_modelo_falhando_responde_502(client, app):
    app.state.assistant_model = FakeModel(error=AssistantError("caiu"))
    app.state.assistant_catalog = lambda request, db, slug: catalogo()
    r = client.post(URL, json={"pergunta": "flores"})
    assert r.status_code == 502
    assert r.json()["error"]["code"] == "assistant_failed"


def test_limite_por_ip(client, com_modelo):
    for _ in range(30):
        assert client.post(URL, json={"pergunta": "flores"}).status_code == 200
    r = client.post(URL, json={"pergunta": "flores"})
    assert r.status_code == 429
    assert len(com_modelo.prompts) == 30


def test_edicao_sem_pacote_publicado_responde_404(client, app):
    app.state.assistant_model = FakeModel({"resposta": "x", "lugares": []})
    r = client.post("/api/v1/assistente/nao-existe", json={"pergunta": "flores"})
    assert r.status_code == 404


def test_gemini_usa_raciocinio_baixo_e_cai_na_reserva_se_o_principal_falhar(monkeypatch):
    chamados = []

    class Resp(io.BytesIO):
        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    def fake_urlopen(request, timeout):
        body = json.loads(request.data)
        chamados.append((request.full_url.rsplit("/", 1)[1], timeout,
                         body["generationConfig"].get("thinkingConfig")))
        if "principal" in request.full_url:
            raise assistant.urllib.error.HTTPError(
                request.full_url, 503, "Service Unavailable", {}, None)
        inner = json.dumps({"resposta": "ok", "lugares": []})
        return Resp(json.dumps(
            {"candidates": [{"content": {"parts": [{"text": inner}]}}]}).encode())

    monkeypatch.setattr(assistant.urllib.request, "urlopen", fake_urlopen)
    out = GeminiModel("k", "principal", fallback_model="reserva").generate("p")
    assert out == {"resposta": "ok", "lugares": []}
    assert chamados == [
        ("principal:generateContent", 8.0, {"thinkingLevel": "low"}),
        ("reserva:generateContent", 5.0, None),
    ]
    # Os dois prazos somados cabem no prazo de resposta do app (15 s).
    assert sum(c[1] for c in chamados) < 15
