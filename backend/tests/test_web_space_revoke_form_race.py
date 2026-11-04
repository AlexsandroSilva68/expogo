"""F6.2 / E4.3: o formulário de revogação do acesso principal mostra o
responsável e envia a concessão **dele**, mesmo que o responsável troque
durante a montagem da página (só PostgreSQL, `READ COMMITTED`).

O teste intercala a troca do responsável (João ⇄ Maria) antes de **cada**
consulta que o GET do detalhe faz, um ponto por vez, por um gancho
`before_cursor_execute`: na posição escolhida, a troca é feita numa conexão
separada e confirmada, e a consulta seguinte do GET já vê o novo
responsável. A troca alterna entre as mesmas duas contas (os vínculos são
reaproveitados), então o número de consultas do GET fica constante e todos
os pontos são cobertos. Para cada ponto:

- a página nunca combina o e-mail de um responsável com a concessão de
  outro (nem entre o card "Situação" e o formulário);
- se o formulário mostra o responsável anterior, o POST é recusado e o
  atual continua, sem histórico de revogação;
- se mostra o novo, a concessão enviada é a do novo.
"""

from __future__ import annotations

import re
import threading

import pytest
from sqlalchemy import event, select

from app import exhibitor_access as access
from app import identity
from app.mailer import MailKind
from app.models import (
    AdminUser,
    AppUser,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    SpaceEventKind,
    utcnow,
)

from .conftest import TEST_DATABASE_URL
from .identity_support import world
from .test_web_space_actions import mensagem, post
from .test_web_spaces import url

pytestmark = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"),
    reason="intercalação real de transações só no PostgreSQL descartável",
)

JOAO, MARIA = "joao@a.com", "maria@a.com"
LABEL = re.compile(r"Confirmo revogar o acesso principal de (\S+@\S+?)\. ")
CONCESSAO = re.compile(r'name="concessao" value="([^"]*)"')
SITUACAO = re.compile(r"<dt>Acesso principal</dt><dd>([^<]+)</dd>")


def _trocar(app, mailer, space_id, admin_id, email) -> None:
    """Faz de [email] o responsável, numa transação própria (confirmada):
    revoga o atual (se houver), convida e faz [email] aceitar."""
    s = app.state.session_factory()
    try:
        user = s.scalar(select(AppUser).where(AppUser.email == email))
        if user is None:
            user = AppUser(email=email, name="X", password_hash="h",
                           email_verified_at=utcnow())
            s.add(user)
            s.flush()
        space = s.get(ExhibitorSpace, space_id)
        admin = s.get(AdminUser, admin_id)
        # Duas operações numa transação só (revogar o atual e aceitar com o
        # novo): as contas envolvidas são travadas juntas, em ordem
        # crescente, como a regra das travas exige de quem trava mais de
        # uma conta (o aceite trava a conta do destinatário, F6.2/E5-A).
        identity.lock_accounts(s, s.scalars(
            select(AppUser.id).where(AppUser.email.in_([JOAO, MARIA]))).all())
        access.revoke_owner(s, space, admin)
        access.invite_owner(s, mailer, space, email, admin)
        access.accept_invitation(s, user, mailer.last(MailKind.INVITATION, email).token)
        s.commit()
    finally:
        s.close()


def _email_da_concessao(db, grant: str) -> str | None:
    vinculo_id, convite_id = (int(x) for x in grant.split(":"))
    m = db.get(ExhibitorMembership, vinculo_id)
    if m is None or (m.invitation_id or 0) != convite_id:
        return None
    return m.user.email


def _revogacoes(db, space_id) -> int:
    db.expire_all()
    return len(list(db.scalars(select(ExhibitorSpaceEvent.id).where(
        ExhibitorSpaceEvent.space_id == space_id,
        ExhibitorSpaceEvent.kind == SpaceEventKind.ACESSO_REVOGADO))))


def _consultas_do_get(engine, logged, detalhe) -> int:
    n = {"n": 0}

    def contar(*args, **kwargs):
        n["n"] += 1

    event.listen(engine, "before_cursor_execute", contar)
    try:
        assert logged.get(detalhe).status_code == 200
    finally:
        event.remove(engine, "before_cursor_execute", contar)
    return n["n"]


def test_troca_do_responsavel_durante_a_montagem_do_formulario(app, db, logged, mailer):
    w = world(db)
    sid, aid = w.space_a.id, w.admin.id
    # João e Maria já tiveram, cada um, um vínculo: as trocas seguintes só
    # reaproveitam as linhas, e o GET faz sempre o mesmo número de consultas.
    _trocar(app, mailer, sid, aid, MARIA)
    _trocar(app, mailer, sid, aid, JOAO)
    detalhe = url(w.edition, w.space_a.public_id)
    engine = app.state.engine
    total = _consultas_do_get(engine, logged, detalhe)
    assert total > 10

    combinacoes = set()
    for ponto in range(total):
        db.expire_all()
        anterior = access.active_owner(db, db.get(ExhibitorSpace, sid)).user.email
        novo = MARIA if anterior == JOAO else JOAO
        estado = {"i": 0, "trocou": False, "dentro": False, "thread": None}

        def antes(conn, cursor, statement, params, context, executemany,
                  ponto=ponto, novo=novo, estado=estado):
            if estado["dentro"]:
                return  # as consultas da própria troca
            if estado["thread"] is None:
                estado["thread"] = threading.get_ident()
            if estado["thread"] != threading.get_ident():
                return
            if estado["i"] == ponto:
                estado["dentro"] = True
                try:
                    _trocar(app, mailer, sid, aid, novo)
                finally:
                    estado["dentro"] = False
                estado["trocou"] = True
            estado["i"] += 1

        event.listen(engine, "before_cursor_execute", antes)
        try:
            pagina = logged.get(detalhe).text
        finally:
            event.remove(engine, "before_cursor_execute", antes)
        assert estado["trocou"], ponto  # a troca caiu dentro do GET

        label = LABEL.search(pagina)
        grant = CONCESSAO.search(pagina)
        assert label and grant, ponto
        mostrado = label.group(1)
        db.expire_all()
        # O e-mail mostrado e a concessão enviada são do mesmo responsável,
        # e o card "Situação" mostra o mesmo.
        assert _email_da_concessao(db, grant.group(1)) == mostrado, (
            ponto, mostrado, grant.group(1))
        assert SITUACAO.search(pagina).group(1) == mostrado, ponto
        assert mostrado in (anterior, novo), ponto
        combinacoes.add(mostrado == novo)

        atual = access.active_owner(db, db.get(ExhibitorSpace, sid))
        assert atual.user.email == novo
        if mostrado == anterior:
            # Formulário do responsável anterior: o POST é recusado e nada
            # muda (nem histórico, nem o responsável atual).
            antes_rev = _revogacoes(db, sid)
            r = post(logged, f"{detalhe}/revogar-acesso",
                     concessao=grant.group(1), confirmar="sim")
            assert "Este formulário está desatualizado" in mensagem(logged, r), ponto
            assert _revogacoes(db, sid) == antes_rev
            db.expire_all()
            ainda = access.active_owner(db, db.get(ExhibitorSpace, sid))
            assert ainda is not None and access.owner_grant(ainda) == access.owner_grant(atual)
        else:
            assert grant.group(1) == access.owner_grant(atual), ponto
    # As duas situações aconteceram: troca antes e depois da leitura do
    # responsável. Os pontos cobrem todas as consultas do primeiro GET; cada
    # troca acrescenta um convite, e o histórico de convites faz uma
    # consulta por convite (N+1 preexistente da E3), sempre **depois** da
    # leitura do responsável, então os pontos a mais não mudam o resultado.
    assert combinacoes == {False, True}
    assert _consultas_do_get(engine, logged, detalhe) >= total
