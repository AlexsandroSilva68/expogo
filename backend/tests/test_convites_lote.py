"""Convites e acessos em lote: preparar acessos, planilha de contatos,
envio de convites e validade para vários expositores de uma vez."""

from __future__ import annotations

import re
from datetime import date

from sqlalchemy import select

from app import exhibitor_access as access
from app.mailer import MailKind
from app.models import Exhibitor, ExhibitorInvitation, ExhibitorSpace, SpaceStatus

from .identity_support import linked_space, world
from .test_web_space_actions import csrf_of, mensagem, post
from .test_web_spaces import url


def _space(db, public_id) -> ExhibitorSpace:
    db.expire_all()
    return db.scalar(select(ExhibitorSpace).where(ExhibitorSpace.public_id == public_id))


def _contatos(logged, w, conteudo: bytes, filename="contatos.csv"):
    return logged.post(
        f"{url(w.edition)}/contatos",
        data={"csrf": csrf_of(logged)},
        files={"arquivo": (filename, conteudo, "text/csv")},
        follow_redirects=False,
    )


def test_pagina_mostra_integracoes_passos_e_previa(logged, db):
    w = world(db)
    pagina = logged.get(url(w.edition)).text
    for texto in ("Convites e acessos", "Link de ativação", "Validade padrão",
                  "Novo expositor", "Importar e-mails", "Prontos para convidar",
                  "Ver o e-mail do convite", "CODIGO-DE-EXEMPLO", "Baixar modelo"):
        assert texto in pagina, texto
    # Sem datas da feira, a validade padrão avisa em vez de inventar.
    assert "Datas da feira não cadastradas" in pagina
    # Caixas de seleção ligadas ao formulário do lote.
    assert pagina.count('name="ids" value=') == 2


def test_preparar_cria_e_associa_os_cadastros_sem_acesso(logged, db):
    w = world(db)
    revision = w.edition.revisions[0]
    db.add_all([Exhibitor(revision_id=revision.id, name="EMPRESA C", external_code="EXP003"),
                Exhibitor(revision_id=revision.id, name="EMPRESA D", external_code="EXP004")])
    db.commit()
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/preparar"))
    assert "2 acesso(s) criado(s)" in texto
    db.expire_all()
    nomes = set(db.scalars(select(ExhibitorSpace.display_name)))
    assert {"EMPRESA C", "EMPRESA D"} <= nomes
    # De novo: nada a criar.
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/preparar"))
    assert "já têm acesso" in texto


def test_modelo_traz_os_expositores_da_revisao(logged, db):
    w = world(db)
    w.space_a.contact_email = "contato@a.com"
    db.commit()
    r = logged.get(f"{url(w.edition)}/contatos/modelo.csv")
    assert r.status_code == 200 and r.headers["cache-control"] == "no-store"
    linhas = r.content.decode("utf-8-sig").splitlines()
    assert linhas[0] == "codigo;expositor;email"
    assert "EXP001;EMPRESA A;contato@a.com" in linhas
    assert "EXP002;EMPRESA B;" in linhas


def test_planilha_com_erro_nao_grava_nada(logged, db):
    w = world(db)
    conteudo = ("codigo;expositor;email\n"
                "EXP001;A;a@a.com\n"
                "EXP999;X;x@x.com\n"
                "EXP002;B;nao-e-email\n").encode()
    r = _contatos(logged, w, conteudo)
    assert r.status_code == 200
    assert "nada foi gravado" in r.text
    assert "Código não cadastrado na revisão atual." in r.text
    assert "E-mail inválido." in r.text
    assert _space(db, w.space_a.public_id).contact_email is None


def test_planilha_valida_grava_contatos_e_cria_acessos(logged, db):
    w = world(db)
    revision = w.edition.revisions[0]
    db.add(Exhibitor(revision_id=revision.id, name="EMPRESA C", external_code="EXP003"))
    db.commit()
    conteudo = ("Código;Expositor;E-mail\n"
                "EXP001;A;A@Empresa.com\n"
                "exp003;C;c@c.com\n"
                "EXP002;B;\n").encode()
    r = _contatos(logged, w, conteudo)
    assert r.status_code == 200 and "2 contato(s) gravado(s)" in r.text
    assert _space(db, w.space_a.public_id).contact_email == "a@empresa.com"
    assert _space(db, w.space_b.public_id).contact_email is None
    novo = db.scalar(select(ExhibitorSpace).where(ExhibitorSpace.display_name == "EMPRESA C"))
    assert novo.contact_email == "c@c.com" and novo.status == SpaceStatus.PENDENTE


def test_contato_manual_no_detalhe(logged, db):
    w = world(db)
    destino = f"{url(w.edition, w.space_a.public_id)}/contato"
    texto = mensagem(logged, post(logged, destino, email="dono@a.com"))
    assert "Empresa A: contato gravado." in texto
    assert _space(db, w.space_a.public_id).contact_email == "dono@a.com"
    assert 'value="dono@a.com"' in texto
    texto = mensagem(logged, post(logged, destino, email="invalido"))
    assert "Informe um e-mail válido." in texto


def test_lote_envia_convites_e_relata_os_ignorados(logged, db, mailer):
    w = world(db)
    w.edition.fair_starts_on, w.edition.fair_ends_on = date(2027, 3, 15), date(2027, 3, 18)
    pendente = linked_space(db, w, "Empresa C", "EXP003")
    w.space_a.contact_email = "a@a.com"
    pendente.contact_email = "c@c.com"
    db.commit()
    r = post(logged, f"{url(w.edition)}/lote",
             ids=[w.space_a.public_id, w.space_b.public_id, pendente.public_id],
             acao="convite", validade="manter")
    assert r.status_code == 200
    assert "Convite enviado para a@a.com" in r.text
    assert "Sem e-mail de contato." in r.text
    enviados = {m.to for m in mailer.outbox if m.kind == MailKind.INVITATION}
    assert enviados == {"a@a.com", "c@c.com"}
    # O acesso pendente foi liberado com a validade padrão (último dia).
    c = _space(db, pendente.public_id)
    assert c.status == SpaceStatus.ATIVO and c.access_ends_at is not None
    # Sem "reenviar", quem já tem convite pendente fica de fora.
    r = post(logged, f"{url(w.edition)}/lote", ids=[w.space_a.public_id], acao="convite")
    assert "Já tem convite pendente" in r.text
    r = post(logged, f"{url(w.edition)}/lote", ids=[w.space_a.public_id], acao="convite",
             reenviar="sim")
    assert "Convite reenviado para a@a.com" in r.text
    db.expire_all()
    pendentes = db.scalars(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == w.space_a.id,
        ExhibitorInvitation.revoked_at.is_(None))).all()
    assert len(pendentes) == 1


def test_lote_muda_a_validade(logged, db):
    w = world(db)
    w.edition.fair_starts_on, w.edition.fair_ends_on = date(2027, 3, 15), date(2027, 3, 18)
    db.commit()
    r = post(logged, f"{url(w.edition)}/lote",
             ids=[w.space_a.public_id, w.space_b.public_id],
             acao="validade", validade="data", ate="2027-03-25")
    assert r.status_code == 200 and r.text.count("Válido até 25/03/2027") == 2
    r = post(logged, f"{url(w.edition)}/lote", ids=[w.space_a.public_id],
             acao="validade", validade="data", ate="2027-03-25")
    assert "A validade já era essa." in r.text


def test_lote_recusa_sem_selecao_sem_email_e_acima_do_limite(logged, db, app):
    w = world(db)
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/lote", acao="convite"))
    assert "Marque pelo menos um expositor." in texto
    muitos = [f"x{i}" for i in range(31)]
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/lote", ids=muitos, acao="convite"))
    assert "no máximo 30" in texto
    app.state.mailer = type("Sem", (), {"available": False})()
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/lote",
                                  ids=[w.space_a.public_id], acao="convite"))
    assert "não está configurado" in texto
    assert access.active_owner(db, w.space_a) is None


def test_novo_expositor_cria_cadastro_acesso_e_contato(logged, db):
    w = world(db)
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/novo", nome="Casa Nova",
                                  codigo="EXP900", categoria="Decoração",
                                  email="contato@casanova.com"))
    assert "Expositor CASA NOVA cadastrado" in texto or "Expositor Casa Nova cadastrado" in texto
    db.expire_all()
    space = db.scalar(select(ExhibitorSpace).where(ExhibitorSpace.contact_email == "contato@casanova.com"))
    assert space is not None and space.status == SpaceStatus.PENDENTE
    assert db.scalar(select(Exhibitor).where(Exhibitor.external_code == "EXP900")) is not None
    # Código repetido é recusado e nada é criado.
    texto = mensagem(logged, post(logged, f"{url(w.edition)}/novo", nome="Outra", codigo="EXP900"))
    assert "EXP900" in texto
    db.expire_all()
    assert db.scalar(select(Exhibitor).where(Exhibitor.name == "OUTRA")) is None


def test_excluir_so_acesso_nunca_usado(logged, db, mailer):
    w = world(db)
    novo = linked_space(db, w, "Empresa C", "EXP003")
    db.commit()
    voltar = f"{url(w.edition)}?filtro=sem_email"
    r = post(logged, f"{url(w.edition, novo.public_id)}/excluir", confirmar="sim", voltar=voltar)
    assert r.headers["location"] == voltar
    assert "Acesso de Empresa C excluído" in mensagem(logged, r)
    assert _space(db, novo.public_id) is None
    # O cadastro continua.
    assert db.scalar(select(Exhibitor).where(Exhibitor.external_code == "EXP003")) is not None
    # Acesso já habilitado (com histórico de uso) não se exclui.
    texto = mensagem(logged, post(logged, f"{url(w.edition, w.space_a.public_id)}/excluir",
                                  confirmar="sim"))
    assert "suspenda em vez de excluir" in texto
    assert _space(db, w.space_a.public_id) is not None


def test_filtros_rapidos_e_categoria(logged, db, mailer):
    w = world(db)
    w.exhibitor_a.category = "Utilidades"
    w.exhibitor_b.category = "Decoração"
    w.space_a.contact_email = "a@a.com"
    db.commit()

    def nomes(**params):
        pagina = logged.get(url(w.edition), params=params).text
        return sorted(set(re.findall(r">(Empresa [AB])</a>", pagina)))

    assert nomes(filtro="pronto") == ["Empresa A"]
    assert nomes(filtro="sem_email") == ["Empresa B"]
    assert nomes(categoria="Decoração") == ["Empresa B"]
    assert nomes(filtro="convidado") == []
    pagina = logged.get(url(w.edition)).text
    assert re.search(r"Prontos para convidar <span>1</span>", pagina)
    assert re.search(r"Sem e-mail <span>1</span>", pagina)


def test_enviar_pela_linha_volta_para_a_lista(logged, db, mailer):
    w = world(db)
    w.space_a.contact_email = "a@a.com"
    db.commit()
    voltar = f"{url(w.edition)}?filtro=pronto"
    r = post(logged, f"{url(w.edition)}/lote", ids=[w.space_a.public_id], acao="convite",
             voltar=voltar)
    assert r.status_code == 303 and r.headers["location"] == voltar
    assert "Empresa A: Convite enviado para a@a.com" in mensagem(logged, r)
    # Endereço de volta de fora da lista é ignorado.
    r = post(logged, f"{url(w.edition)}/lote", ids=[w.space_a.public_id], acao="convite",
             voltar="https://outro.site/")
    # (volta para a lista sem filtro, nunca para fora do painel)
    assert r.status_code == 303 and r.headers["location"] == url(w.edition)


def test_pagina_de_cadastros_em_cartoes(logged, db):
    w = world(db)
    w.space_a.contact_email = "a@a.com"
    db.commit()
    r = logged.get("/admin/expositores", follow_redirects=False)
    assert r.headers["location"] == f"/admin/edicoes/{w.edition.id}/cadastros"
    pagina = logged.get(r.headers["location"]).text
    for cartao in ("Expositores", "Importação", "Exportação", "Estandes", "Cadastro completo"):
        assert f"<b>{cartao}</b>" in pagina, cartao
    assert "2 expositor(es) · 1 com e-mail" in pagina
    assert f'href="/admin/edicoes/{w.edition.id}/acessos"' in pagina


def test_tabela_por_codigo_com_icones(logged, db):
    w = world(db)
    w.space_b.contact_email = "b@b.com"
    db.commit()
    pagina = logged.get(url(w.edition)).text
    for coluna in ("Código", "Nome", "E-mail", "Categoria", "Acesso", "Convite", "Ações"):
        assert f">{coluna}</th>" in pagina, coluna
    # Em ordem de código, com o e-mail na coluna própria.
    assert pagina.index(">EXP001<") < pagina.index(">EXP002<")
    assert "b@b.com" in pagina
    # Editar (lápis), enviar convite (só para quem tem e-mail) e excluir.
    assert pagina.count('aria-label="Editar ') == 2
    assert 'aria-label="Enviar convite para Empresa B"' in pagina
    assert 'aria-label="Enviar convite para Empresa A"' not in pagina
