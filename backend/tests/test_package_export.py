"""Exportação do pacote espacial pela retaguarda (ADR-F53-001, Fase 6).

Usa o pacote embutido no APK (revisão 1 da ABCasa 2026) como origem; a
planta fica fora do git, e sem ela os testes são pulados.
"""

from __future__ import annotations

import hashlib
from datetime import date

import pytest
from sqlalchemy import func, select

from app import package_export as pkg
from app.editions import create_edition, duplicate_edition
from app.exhibitors import ExhibitorInput, add_exhibitor
from app.models import Exhibitor, PackageExport
from app.revision_data import add_stand

from .conftest import csrf_of
from .exportar_para_app import NOVO_NOME, embedded_package, next_revision

PLANTA = "assets/map/planta_abcasa_2026.png"
EXP = f"{pkg.FOLDER}/expositores.csv"
pytestmark = pytest.mark.skipif(
    not (pkg.APP_ROOT / PLANTA).is_file(), reason="planta local ausente (fora do git)"
)


@pytest.fixture
def storage(app):
    return app.state.plan_storage


@pytest.fixture
def origem():
    return embedded_package()


@pytest.fixture
def rev1(db, admin, storage, origem):
    edition = create_edition(db, slug="abcasa-2026", name="ABCasa 2026", created_by=admin)
    revision = edition.revisions[0]
    pkg.register_package_source(db, storage, revision, origem, created_by=admin)
    db.commit()
    return revision


def _expositor(db, revision, name, code=None, stand="A-1", category=None):
    if stand and stand not in {s.code for s in revision.stands}:
        add_stand(db, revision, code=stand, label=None, plan_id=None)
    return add_exhibitor(
        db, revision,
        ExhibitorInput(name=name, category=category, external_code=code,
                       stand_codes=(stand,) if stand else ()),
    )


def _export(db, storage, revision, admin):
    export = pkg.export_package(
        db, storage, revision, created_by=admin, published_on=date(2026, 11, 4)
    )
    return pkg.load_files(storage, export.files)


def _exports(db) -> int:
    return db.scalar(select(func.count(PackageExport.id)))


# ------------------------------------------------------------- revisão 1


def test_revisao_1_sem_alteracoes_reproduz_o_pacote_certificado_byte_a_byte(
    db, storage, rev1, admin, origem
):
    files = _export(db, storage, rev1, admin)
    assert files == origem  # os 8 arquivos, byte a byte
    export = db.scalar(select(PackageExport))
    assert export.package_hash == hashlib.sha256(origem[pkg.MANIFEST]).hexdigest()
    assert export.package_version == 1


def test_revisao_1_com_cadastro_igual_ao_da_origem_continua_identica(
    db, storage, rev1, admin, origem
):
    _expositor(db, rev1, "  3UD   PLASTIC ", "exp001", category="Utilidades")
    _expositor(db, rev1, "A5 IMPORTADORA", "EXP002", stand="A-2")
    _expositor(db, rev1, "Cadastro incompleto", None, stand=None)
    assert _export(db, storage, rev1, admin) == origem


def test_alteracao_na_revisao_da_origem_exige_revisao_nova(db, storage, rev1, admin):
    _expositor(db, rev1, NOVO_NOME, "EXP001")
    with pytest.raises(pkg.PackageError, match="packageVersion maior que 1"):
        pkg.export_package(db, storage, rev1, created_by=admin)
    assert _exports(db) == 0


# ------------------------------------------------- revisão editada (2)


def test_revisao_2_com_expositor_alterado_preserva_os_dados_espaciais(
    db, storage, rev1, admin, origem
):
    rev2 = next_revision(db, storage, rev1)
    assert pkg.source_of(db, rev2).package_hash == pkg.source_of(db, rev1).package_hash
    _expositor(db, rev2, NOVO_NOME, "EXP001", category="Utilidades e Casa")
    files = _export(db, storage, rev2, admin)

    # Só a linha do EXP001 mudou; os outros 5 CSVs e a planta são a origem.
    assert set(files) == set(origem)
    differ = sorted(p for p in files if files[p] != origem[p])
    assert differ == [EXP, pkg.MANIFEST]
    antes = origem[EXP].split(b"\r\n")
    depois = files[EXP].split(b"\r\n")
    assert [i for i, (a, b) in enumerate(zip(antes, depois)) if a != b] == [1]
    assert depois[1] == (
        f"EXP001,{NOVO_NOME},Utilidades e Casa,Norte / Leste,"
        "Cruzamento Rua 11 × Avenida P"
    ).encode("utf-8")
    nos = files[f"{pkg.FOLDER}/nos.csv"].split(b"\r\n")[0].decode()
    assert nos == "id,tipo,rotulo,x,y,rua,avenida,id_expositor,lado,modelo_wc,zona"

    manifest = pkg._manifest_of(files)
    assert (manifest["editionId"], manifest["packageVersion"]) == ("abcasa-2026", 2)
    assert manifest["publicadoEm"] == "2026-11-04"
    assert manifest["planta"] == pkg._manifest_of(origem)["planta"]
    assert manifest["regrasLocais"] == pkg._manifest_of(origem)["regrasLocais"]
    # O mesmo contrato da Fase 5: certifica contra a origem (D3), com o
    # renome confirmado pelo painel.
    pkg.certify(files, previous=origem, confirmed_renames=frozenset({"EXP001"}))
    with pytest.raises(pkg.PackageError, match="EXP001 mudou de nome"):
        pkg.certify(files, previous=origem)


def test_categoria_vazia_no_painel_nao_apaga_a_da_origem(db, storage, rev1, admin, origem):
    rev2 = next_revision(db, storage, rev1)
    _expositor(db, rev2, NOVO_NOME, "EXP001")
    linha = _export(db, storage, rev2, admin)[EXP].split(b"\r\n")[1]
    assert linha.decode().split(",")[2] == "Utilidades"


# --------------------------------------------------------- ids estáveis


def test_ids_ausentes_duplicados_e_fora_da_base_bloqueiam(db, storage, rev1, admin):
    rev2 = next_revision(db, storage, rev1)
    _expositor(db, rev2, "Sem código com estande", None)
    _expositor(db, rev2, "Novo", "EXP999", stand="A-2")
    _expositor(db, rev2, "Primeiro", "EXP003", stand="A-3")
    # Código repetido (só pela caixa): gravado direto, sem o formulário.
    db.add(Exhibitor(revision_id=rev2.id, name="Segundo", external_code="exp003"))
    db.flush()
    db.expire(rev2, ["exhibitors"])
    antes = _exports(db)
    with pytest.raises(pkg.PackageError) as e:
        pkg.export_package(db, storage, rev2, created_by=admin)
    texto = " ".join(e.value.problems)
    assert "código EXP003 usado por mais de um expositor" in texto
    assert "'Sem código com estande' tem estande, mas não tem código" in texto
    assert "EXP999 (Novo) não existe na base espacial" in texto
    assert _exports(db) == antes


def test_cadastro_incompleto_nao_exige_codigo(db, storage, rev1, admin):
    rev2 = next_revision(db, storage, rev1)
    _expositor(db, rev2, "Ainda sem estande", None, stand=None)
    _expositor(db, rev2, "Futuro", "EXP998", stand=None)
    pkg.export_package(db, storage, rev2, created_by=admin)


def test_codigo_retirado_nao_volta_sem_reativacao(db, storage, rev1, origem):
    rev2 = next_revision(db, storage, rev1)
    _expositor(db, rev2, "Outro", "EXP001")
    with pytest.raises(pkg.PackageError, match="EXP001 .* foi retirado"):
        pkg.apply_exhibitors(rev2, origem[EXP], {"EXP001"})


# ------------------------------------------------- origem e certificação


def test_origem_sem_planta_ou_com_planta_invalida_e_recusada(db, storage, admin, origem):
    revision = create_edition(db, slug="abcasa-2026", name="ABCasa 2026",
                              created_by=admin).revisions[0]
    sem_planta = {p: d for p, d in origem.items() if p != PLANTA}
    with pytest.raises(pkg.PackageError, match=f"arquivo ausente: {PLANTA}"):
        pkg.register_package_source(db, storage, revision, sem_planta, created_by=admin)
    invalida = {**origem, PLANTA: b"nao e png"}
    with pytest.raises(pkg.PackageError, match="planta"):
        pkg.register_package_source(db, storage, revision, invalida, created_by=admin)
    assert pkg.source_of(db, revision) is None


def test_origem_com_csv_em_lf_ou_de_outra_edicao_e_recusada(db, storage, admin, origem):
    revision = create_edition(db, slug="abcasa-2026", name="ABCasa 2026",
                              created_by=admin).revisions[0]
    lf = {**origem, EXP: origem[EXP].replace(b"\r\n", b"\n")}
    with pytest.raises(pkg.PackageError, match="CRLF"):
        pkg.register_package_source(db, storage, revision, lf, created_by=admin)
    outra = create_edition(db, slug="abcasa-2027", name="ABCasa 2027",
                           created_by=admin).revisions[0]
    with pytest.raises(pkg.PackageError, match="edição abcasa-2026, não de abcasa-2027"):
        pkg.register_package_source(db, storage, outra, origem, created_by=admin)


def test_planta_ausente_no_armazenamento_bloqueia_a_exportacao(db, storage, rev1, admin):
    info = pkg.source_of(db, rev1).files[PLANTA]
    storage.path_for(info["sha256"]).unlink()
    with pytest.raises(pkg.PackageError, match=f"{PLANTA}: arquivo ausente no armazenamento"):
        pkg.export_package(db, storage, rev1, created_by=admin)


def test_falha_de_certificacao_nao_grava_exportacao(
    db, storage, rev1, admin, tmp_path, monkeypatch
):
    # Um app com outro esquema de base: o manifesto deixa de ser compatível.
    app_root = tmp_path / "app"
    (app_root / "lib/data/db").mkdir(parents=True)
    (app_root / "lib/data/db/app_database.dart").write_text(
        "static const int schemaVersion = 99;", encoding="utf-8")
    (app_root / "pubspec.yaml").write_text("version: 1.0.0+1\n", encoding="utf-8")
    monkeypatch.setattr(pkg, "APP_ROOT", app_root)
    with pytest.raises(pkg.PackageError) as e:
        pkg.export_package(db, storage, rev1, created_by=admin)
    assert any("schemaBase 4 incompatível" in p for p in e.value.problems)
    assert not any(str(tmp_path) in p or "expogo_pacote_" in p for p in e.value.problems)
    assert _exports(db) == 0


def test_duplicacao_para_outra_edicao_exporta_como_edicao_nova(db, storage, rev1, admin):
    nova = duplicate_edition(db, rev1.edition, slug="abcasa-2027", name="ABCasa 2027",
                             created_by=admin)
    files = _export(db, storage, nova.revisions[0], admin)
    manifest = pkg._manifest_of(files)
    assert (manifest["editionId"], manifest["packageVersion"]) == ("abcasa-2027", 1)
    assert manifest["nomes"]["edicao"] == "ABCasa 2027"
    assert manifest["idsRetirados"] == [] and manifest["idsReativados"] == []


# --------------------------------------------------- painel e isolamento


def test_painel_exporta_com_login_e_csrf_e_isola_as_edicoes(
    client, logged, db, storage, rev1, app
):
    base = f"/admin/edicoes/{rev1.edition_id}/revisoes/{rev1.id}/pacote"
    outra = create_edition(db, slug="outra", name="Outra", created_by=None)
    db.commit()

    # Revisão de outra edição no endereço: 404.
    assert logged.get(f"/admin/edicoes/{outra.id}/revisoes/{rev1.id}/pacote").status_code == 404
    token = csrf_of(logged, base)
    response = logged.post(f"/admin/edicoes/{outra.id}/revisoes/{rev1.id}/pacote/exportar",
                           data={"csrf": token}, follow_redirects=False)
    assert response.status_code == 404
    # Sem CSRF: recusado.
    assert logged.post(f"{base}/exportar", data={"csrf": "x"}).status_code == 403
    assert _exports(db) == 0

    response = logged.post(f"{base}/exportar", data={"csrf": token}, follow_redirects=False)
    assert response.status_code == 303
    page = logged.get(base).text
    assert "Pacote exportado e certificado: revisão 1" in page
    assert pkg.source_of(db, rev1).package_hash in page
    assert app.state.settings.storage_dir not in page
    assert _exports(db) == 1

    # Sem login: vai para o login, nada é exportado.
    client.cookies.clear()
    response = client.post(f"{base}/exportar", data={"csrf": token}, follow_redirects=False)
    assert response.status_code == 303 and "/admin/login" in response.headers["location"]
    assert _exports(db) == 1


def test_painel_mostra_os_motivos_da_recusa(logged, db, rev1):
    _expositor(db, rev1, NOVO_NOME, "EXP001")
    db.commit()
    base = f"/admin/edicoes/{rev1.edition_id}/revisoes/{rev1.id}/pacote"
    response = logged.post(f"{base}/exportar", data={"csrf": csrf_of(logged, base)})
    assert response.status_code == 422
    assert "packageVersion maior que 1" in response.text
    assert _exports(db) == 0
