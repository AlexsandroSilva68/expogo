"""Criação e publicação de revisões (ADR-F53-001, Fase 7).

Parte do pacote embutido no APK (revisão 1 da ABCasa 2026) como origem; a
planta fica fora do git, e sem ela os testes são pulados. A concorrência
só é exercida no PostgreSQL.
"""

from __future__ import annotations

import hashlib
import tempfile
from datetime import datetime, timezone
from pathlib import Path

import pytest
from sqlalchemy import func, select

from app import package_export as pkg
from app import publication as pub
from app.editions import change_status, create_edition
from app.exhibitors import ExhibitorInput, add_exhibitor
from app.models import (
    EditionRevision,
    EditionStatus,
    IdChangeKind,
    PackageExport,
    RevisionStatus,
)
from app.revision_data import RevisionDataError

from .conftest import TEST_DATABASE_URL, csrf_of
from .exportar_para_app import (
    NO_EXP001,
    NOVO_NOME,
    complete_stand,
    embedded_package,
    publish,
)
from .pg_sync import em_ordem

PLANTA = "assets/map/planta_abcasa_2026.png"
EXP = f"{pkg.FOLDER}/expositores.csv"
POIS = f"{pkg.FOLDER}/pois.csv"
pytestmark = pytest.mark.skipif(
    not (pkg.APP_ROOT / PLANTA).is_file(), reason="planta local ausente (fora do git)"
)
so_postgres = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"), reason="concorrência só no PostgreSQL"
)


@pytest.fixture
def storage(app):
    return app.state.plan_storage


@pytest.fixture
def edicao(db, admin, storage):
    """abcasa-2026 com a revisão 1 (o pacote embutido) publicada."""
    edition = create_edition(db, slug="abcasa-2026", name="ABCasa 2026", created_by=admin)
    rev1 = edition.revisions[0]
    pkg.register_package_source(db, storage, rev1, embedded_package(), created_by=admin)
    publish(db, storage, rev1)
    db.commit()
    return edition


def _rev(db, edition, version) -> EditionRevision:
    return db.scalar(select(EditionRevision).where(
        EditionRevision.edition_id == edition.id,
        EditionRevision.package_version == version))


def _status(db, edition) -> dict[int, RevisionStatus]:
    db.expire_all()
    return {r.package_version: r.status for r in db.scalars(
        select(EditionRevision).where(EditionRevision.edition_id == edition.id))}


def _renomear(db, storage, rev2, nome=NOVO_NOME):
    complete_stand(db, storage, rev2, code="EXP001", node_id=NO_EXP001)
    return add_exhibitor(db, rev2, ExhibitorInput(
        name=nome, external_code="EXP001", stand_codes=("A-1",)))


def _hoje() -> str:
    return datetime.now(timezone.utc).date().isoformat()


# ------------------------------------------------------- revisão 1 e criação


def test_revisao_1_publicada_e_o_pacote_embutido(db, storage, edicao):
    rev1 = _rev(db, edicao, 1)
    assert rev1.status == RevisionStatus.PUBLICADA
    assert edicao.status == EditionStatus.PUBLICADA and edicao.published_at
    publicado = pkg.published_export_of(db, rev1)
    # Revisão 1 = origem: o pacote do APK, byte a byte (publicadoEm dele).
    assert pkg.load_files(storage, publicado.files) == embedded_package()


def test_criacao_da_revisao_2_pela_interface(logged, db, edicao):
    pagina = logged.get(f"/admin/edicoes/{edicao.id}").text
    assert "Criar a revisão 2" in pagina
    r = logged.post(f"/admin/edicoes/{edicao.id}/revisoes",
                    data={"csrf": csrf_of(logged)}, follow_redirects=False)
    assert r.status_code == 303
    rev1, rev2 = _rev(db, edicao, 1), _rev(db, edicao, 2)
    assert r.headers["location"] == f"/admin/edicoes/{edicao.id}/revisoes/{rev2.id}/diferencas"  # Painel Administrativo
    assert (rev2.status, rev2.source_revision_id) == (RevisionStatus.RASCUNHO, rev1.id)
    # A origem da 2 é o pacote publicado da 1 (base espacial e histórico).
    origem = pkg.source_of(db, rev2)
    assert origem.package_hash == pkg.published_export_of(db, rev1).package_hash
    # Uma em preparação por vez; sem CSRF, nada.
    assert logged.post(f"/admin/edicoes/{edicao.id}/revisoes",
                       data={"csrf": "x"}).status_code == 403
    r = logged.post(f"/admin/edicoes/{edicao.id}/revisoes",
                    data={"csrf": csrf_of(logged)}, follow_redirects=True)
    assert "A revisão 2 já está em preparação" in r.text
    assert _status(db, edicao) == {1: RevisionStatus.PUBLICADA, 2: RevisionStatus.RASCUNHO}


def test_sem_revisao_publicada_nao_se_cria_outra(db, admin, storage):
    edition = create_edition(db, slug="nova", name="Nova", created_by=admin)
    with pytest.raises(pub.PublicationError, match="em preparação"):
        pub.create_revision(db, edition, created_by=admin)


def test_revisao_publicada_fica_isolada(db, storage, edicao, client):
    rev1 = _rev(db, edicao, 1)
    antes = pkg.published_export_of(db, rev1).files
    rev2 = pub.create_revision(db, edicao, created_by=None)
    _renomear(db, storage, rev2)
    pkg.export_package(db, storage, rev2, created_by=None)
    db.commit()
    # A publicada não muda e não aceita alterações.
    with pytest.raises(RevisionDataError):
        add_exhibitor(db, rev1, ExhibitorInput(name="X", external_code="EXP002"))
    assert rev1.exhibitors == [] and pkg.published_export_of(db, rev1).files == antes
    # A consulta pública continua na revisão 1 até a 2 ser publicada.
    assert client.get("/api/v1/edicoes/abcasa-2026/publicada").json()["packageVersion"] == 1


# --------------------------------------------------------------- publicação


def test_exportacao_e_publicacao_da_revisao_2_substitui_a_1(logged, db, storage, edicao):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    _renomear(db, storage, rev2)
    db.commit()
    base = f"/admin/edicoes/{edicao.id}/revisoes/{rev2.id}/pacote"
    r = logged.post(f"{base}/exportar", data={"csrf": csrf_of(logged, base)},
                    follow_redirects=False)
    assert r.status_code == 303
    exportado = pkg.exports_of(db, rev2)[0]
    pagina = logged.get(base).text
    assert "Publicar a revisão 2" in pagina
    r = logged.post(f"{base}/publicar", data={"csrf": csrf_of(logged, base),
                                              "export_id": exportado.id},
                    follow_redirects=False)
    assert r.status_code == 303
    assert _status(db, edicao) == {1: RevisionStatus.SUBSTITUIDA, 2: RevisionStatus.PUBLICADA}

    publicado = pkg.published_export_of(db, rev2)
    files = pkg.load_files(storage, publicado.files)
    manifest = pkg._manifest_of(files)
    assert (manifest["packageVersion"], manifest["publicadoEm"]) == (2, _hoje())
    assert manifest["idsRetirados"] == [] and manifest["idsReativados"] == []
    # O publicado é o exportado: os arquivos byte a byte, só a data muda.
    aprovado = pkg.load_files(storage, exportado.files)
    assert {p for p in files if files[p] != aprovado[p]} <= {pkg.MANIFEST}
    assert NOVO_NOME.encode() in files[EXP]
    pkg.certify(files, previous=embedded_package(), confirmed_renames=frozenset({"EXP001"}))
    assert "Pacote publicado" in logged.get(base).text


def test_publicacao_exige_pacote_exportado(db, storage, edicao):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    with pytest.raises(pub.PublicationError, match="ainda não tem pacote exportado"):
        pub.publish_revision(db, storage, rev2, 0, published_by=None)
    assert _rev(db, edicao, 1).status == RevisionStatus.PUBLICADA


def test_alteracao_apos_a_certificacao_bloqueia_a_publicacao(db, storage, edicao):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    expositor = _renomear(db, storage, rev2)
    primeiro = pkg.export_package(db, storage, rev2, created_by=None)
    # Alterado depois da exportação: o pacote aprovado ficou desatualizado.
    expositor.name = "OUTRO NOME"
    db.flush()
    with pytest.raises(pub.PublicationError, match="mudaram depois da exportação"):
        pub.publish_revision(db, storage, rev2, primeiro.id, published_by=None)
    # Nova exportação: a anterior deixa de valer, a nova publica.
    segundo = pkg.export_package(db, storage, rev2, created_by=None)
    with pytest.raises(pub.PublicationError, match="não é a exportação mais recente"):
        pub.publish_revision(db, storage, rev2, primeiro.id, published_by=None)
    pub.publish_revision(db, storage, rev2, segundo.id, published_by=None)
    assert b"OUTRO NOME" in pkg.load_files(
        storage, pkg.published_export_of(db, rev2).files)[EXP]


def test_falha_durante_a_publicacao_nao_deixa_estado_pela_metade(
    app, db, storage, edicao, monkeypatch
):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    exportado = pkg.export_package(db, storage, rev2, created_by=None)
    db.commit()

    def falha(*args, **kwargs):  # depois de a 1 ser marcada substituída
        raise RuntimeError("queda no meio da publicação")

    monkeypatch.setattr(pub, "_activate", falha)
    s = app.state.session_factory()
    try:
        with pytest.raises(RuntimeError):
            pub.publish_revision(s, storage, s.get(EditionRevision, rev2.id),
                                 exportado.id, published_by=None)
        s.rollback()
    finally:
        s.close()
    assert _status(db, edicao) == {1: RevisionStatus.PUBLICADA, 2: RevisionStatus.RASCUNHO}
    assert pkg.published_export_of(db, _rev(db, edicao, 2)) is None


def test_edicao_arquivada_nao_publica_nem_cria(db, storage, edicao):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    exportado = pkg.export_package(db, storage, rev2, created_by=None)
    change_status(db, edicao, EditionStatus.ARQUIVADA)
    with pytest.raises(pub.PublicationError, match="arquivada"):
        pub.publish_revision(db, storage, rev2, exportado.id, published_by=None)


# ------------------------------------------------------------ concorrência


@so_postgres
def test_duas_publicacoes_concorrentes_so_uma_vale(app, db, storage, edicao):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    exportado = pkg.export_package(db, storage, rev2, created_by=None)
    db.commit()

    def publicar(s):
        pub.publish_revision(s, storage, s.get(EditionRevision, rev2.id),
                             exportado.id, published_by=None)

    esperou, segundo = em_ordem(app, publicar, publicar)
    assert esperou, "a segunda publicação não esperou pela primeira"
    assert segundo == {"erro": "PublicationError"}
    assert _status(db, edicao) == {1: RevisionStatus.SUBSTITUIDA, 2: RevisionStatus.PUBLICADA}
    assert db.scalar(select(func.count(PackageExport.id)).where(
        PackageExport.published_at.is_not(None))) == 2  # a da 1 e a da 2


@so_postgres
def test_duas_criacoes_concorrentes_so_uma_revisao_nova(app, db, edicao):
    def criar(s):
        pub.create_revision(s, s.get(type(edicao), edicao.id), created_by=None)

    esperou, segundo = em_ordem(app, criar, criar)
    assert esperou and segundo == {"erro": "PublicationError"}
    assert _status(db, edicao) == {1: RevisionStatus.PUBLICADA, 2: RevisionStatus.RASCUNHO}


# ------------------------------------------------- ids retirados e reativados


def _origem_sem_poi001() -> dict[str, bytes]:
    """Uma origem espacial nova (revisão 2) sem o POI001, montada pela
    ferramenta da Fase 5, sem histórico (o histórico vem do painel)."""
    tool = pkg._tool()
    files = embedded_package()
    with tempfile.TemporaryDirectory() as tmp:
        entrada = Path(tmp) / "entrada"
        entrada.mkdir()
        for nome in pkg.CSVS:
            dados = files[f"{pkg.FOLDER}/{nome}"]
            if nome == "pois.csv":
                dados = b"".join(l for l in dados.splitlines(keepends=True)
                                 if not l.startswith(b"POI001,"))
            (entrada / nome).write_bytes(dados)
        planta = Path(tmp) / "planta_abcasa_2026.png"
        planta.write_bytes(files[PLANTA])
        tool.montar(entrada, planta, Path(tmp) / "saida",
                    declarados={"package_version": 2},
                    regras=pkg._manifest_of(files)["regrasLocais"], app_raiz=pkg.APP_ROOT)
        return pkg.read_package_dir(Path(tmp) / "saida")


def test_ids_retirados_e_reativados_pelo_painel(db, storage, edicao):
    # Revisão 2: a base espacial nova não tem o POI001.
    rev2 = pub.create_revision(db, edicao, created_by=None)
    pkg.register_package_source(db, storage, rev2, _origem_sem_poi001(), created_by=None)
    with pytest.raises(pkg.PackageError, match="POI001 saiu do catálogo sem constar em idsRetirados"):
        pkg.export_package(db, storage, rev2, created_by=None)
    # Retirar o que ainda está na base é recusado; o POI001 sai registrado.
    pkg.add_id_change(db, rev2, place_id="poi002", kind=IdChangeKind.RETIRADO,
                      justification=None, created_by=None)
    with pytest.raises(pkg.PackageError, match="POI002 ainda está na base espacial"):
        pkg.export_package(db, storage, rev2, created_by=None)
    pkg.remove_id_change(db, rev2, pkg.id_changes_of(db, rev2)[0])
    pkg.add_id_change(db, rev2, place_id="POI001", kind=IdChangeKind.RETIRADO,
                      justification=None, created_by=None)
    publish(db, storage, rev2)
    m2 = pkg._manifest_of(pkg.load_files(storage, pkg.published_export_of(db, rev2).files))
    assert m2["idsRetirados"] == ["POI001"]

    # Revisão 3: o POI001 volta na base; sem reativação, não passa.
    rev3 = pub.create_revision(db, edicao, created_by=None)
    pkg.register_package_source(db, storage, rev3, embedded_package(), created_by=None)
    with pytest.raises(pkg.PackageError, match="id retirado POI001 reutilizado sem idsReativados"):
        pkg.export_package(db, storage, rev3, created_by=None)
    with pytest.raises(pkg.PackageError, match="exige uma justificativa"):
        pkg.add_id_change(db, rev3, place_id="POI001", kind=IdChangeKind.REATIVADO,
                          justification=" ", created_by=None)
    pkg.add_id_change(db, rev3, place_id="POI001", kind=IdChangeKind.REATIVADO,
                      justification="Credenciamento reaberto", created_by=None)
    publish(db, storage, rev3)
    m3 = pkg._manifest_of(pkg.load_files(storage, pkg.published_export_of(db, rev3).files))
    assert m3["idsRetirados"] == ["POI001"]  # cumulativo
    assert m3["idsReativados"] == [{"id": "POI001", "justificativa": "Credenciamento reaberto"}]
    assert _status(db, edicao) == {1: RevisionStatus.SUBSTITUIDA, 2: RevisionStatus.SUBSTITUIDA,
                                   3: RevisionStatus.PUBLICADA}


def test_historico_pela_interface(logged, db, edicao):
    rev2 = pub.create_revision(db, edicao, created_by=None)
    db.commit()
    base = f"/admin/edicoes/{edicao.id}/revisoes/{rev2.id}/pacote"
    r = logged.post(f"{base}/historico", data={"csrf": csrf_of(logged, base),
                    "place_id": "EXP001", "kind": "reativado", "justification": ""})
    assert r.status_code == 400 and "exige uma justificativa" in r.text
    r = logged.post(f"{base}/historico", data={"csrf": csrf_of(logged, base),
                    "place_id": "EXP001", "kind": "retirado"}, follow_redirects=True)
    assert "Mudança de id registrada." in r.text and "<code>EXP001</code>" in r.text
    # Na revisão publicada, nada se registra.
    rev1 = _rev(db, edicao, 1)
    outra = f"/admin/edicoes/{edicao.id}/revisoes/{rev1.id}/pacote"
    r = logged.post(f"{outra}/historico", data={"csrf": csrf_of(logged, outra),
                    "place_id": "EXP002", "kind": "retirado"})
    assert r.status_code == 400 and "não pode ser alterada" in r.text


# ------------------------------------------------------- consulta pública


def test_consulta_publica_entrega_so_o_pacote_publicado(client, db, storage, edicao):
    rev1 = _rev(db, edicao, 1)
    publicado = pkg.published_export_of(db, rev1)
    indice = client.get("/api/v1/edicoes/abcasa-2026/publicada")
    assert indice.status_code == 200
    corpo = indice.json()
    assert set(corpo) == {"editionId", "packageVersion", "packageHash", "publicadaEm",
                          "manifesto", "arquivos"}
    assert (corpo["packageVersion"], corpo["packageHash"]) == (1, publicado.package_hash)
    origem = embedded_package()
    assert {a["caminho"] for a in corpo["arquivos"]} == set(origem)
    for item in corpo["arquivos"]:
        r = client.get(item["url"])
        assert r.status_code == 200 and r.content == origem[item["caminho"]]
        assert hashlib.sha256(r.content).hexdigest() == item["sha256"]
        assert r.headers["etag"] == f'"{item["sha256"]}"'
    manifesto = client.get("/api/v1/edicoes/abcasa-2026/publicada/manifest.json")
    assert manifesto.content == origem[pkg.MANIFEST]
    assert hashlib.sha256(manifesto.content).hexdigest() == corpo["packageHash"]
    # Nada além do inventário; caminho fora dele não existe.
    h = publicado.package_hash
    for caminho in ("../app/models.py", "assets/base_espacial/outro.csv", "armazenamento"):
        assert client.get(f"/api/v1/pacotes/{h}/{caminho}").status_code == 404


def test_revisoes_nao_publicadas_nao_sao_expostas(client, db, admin, storage, edicao):
    # Edição sem publicação: 404.
    create_edition(db, slug="nova-2027", name="Nova", created_by=admin)
    db.commit()
    assert client.get("/api/v1/edicoes/nova-2027/publicada").status_code == 404
    assert client.get("/api/v1/edicoes/inexistente/publicada").status_code == 404
    # Revisão 2 exportada, não publicada: o hash dela não é servido.
    rev2 = pub.create_revision(db, edicao, created_by=None)
    _renomear(db, storage, rev2)
    exportado = pkg.export_package(db, storage, rev2, created_by=None)
    db.commit()
    r = client.get(f"/api/v1/pacotes/{exportado.package_hash}/{pkg.MANIFEST}")
    assert r.status_code == 404 and r.json()["error"]["code"] == "not_found"
    assert client.get("/api/v1/edicoes/abcasa-2026/publicada").json()["packageVersion"] == 1
    # Edição arquivada: a publicação sai do ar.
    change_status(db, edicao, EditionStatus.ARQUIVADA)
    db.commit()
    assert client.get("/api/v1/edicoes/abcasa-2026/publicada").status_code == 404
