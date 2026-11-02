"""F6.2 / E1: concorrência das ações administrativas sobre os espaços.

Só no PostgreSQL descartável: o SQLite serializa as escritas e não
reproduz a disputa real. O que se confere é o **estado final**, não só a
ausência de erro.
"""

from __future__ import annotations

import pytest
from sqlalchemy import func, select

from app import exhibitor_access as access
from app.access_errors import AccessError  # noqa: F401 (usado por race)
from app.admins import create_admin
from app.mailer import MailKind
from app.models import (
    AdminUser,
    AppUser,
    EditionRevision,
    Exhibitor,
    ExhibitorInvitation,
    ExhibitorMembership,
    ExhibitorSpace,
    ExhibitorSpaceEvent,
    ExhibitorSpaceLink,
    MembershipRole,
    MembershipStatus,
    SpaceEventKind,
)

from .conftest import TEST_DATABASE_URL
from .identity_support import world
from .test_identity_concurrency import RODADAS, _verified, race

pytestmark = pytest.mark.skipif(
    TEST_DATABASE_URL.startswith("sqlite"),
    reason="concorrência real só no PostgreSQL descartável",
)


def _pending_owner(db, space_id) -> list[ExhibitorInvitation]:
    db.expire_all()
    return list(db.scalars(select(ExhibitorInvitation).where(
        ExhibitorInvitation.space_id == space_id,
        ExhibitorInvitation.role == MembershipRole.RESPONSAVEL,
        ExhibitorInvitation.accepted_at.is_(None),
        ExhibitorInvitation.revoked_at.is_(None),
    )))


def _active_owner_count(db, space_id) -> int:
    db.expire_all()
    return db.scalar(select(func.count(ExhibitorMembership.id)).where(
        ExhibitorMembership.space_id == space_id,
        ExhibitorMembership.role == MembershipRole.RESPONSAVEL,
        ExhibitorMembership.status == MembershipStatus.ATIVO,
    ))


def test_dois_administradores_emitem_ao_mesmo_tempo(app, db, mailer):
    """Vários convites de acesso principal emitidos ao mesmo tempo, por
    administradores diferentes e para e-mails diferentes: no fim, um só
    pendente, e um evento de emissão por convite criado."""
    w = world(db)
    admins = [w.admin] + [create_admin(db, f"adm{i}@x.com", "senha-de-admin-forte")
                          for i in range(3)]
    db.commit()
    for rodada in range(RODADAS):
        def work(session, i, rodada=rodada):
            space = session.get(ExhibitorSpace, w.space_a.id)
            admin = session.get(AdminUser, admins[i].id)
            access.invite_owner(session, mailer, space, f"r{rodada}-{i}@a.com", admin)

        ok, errors = race(app, work, len(admins))
        assert (ok, errors) == (len(admins), []), errors
        assert len(_pending_owner(db, w.space_a.id)) == 1, rodada
    emitidos = db.scalar(select(func.count(ExhibitorSpaceEvent.id)).where(
        ExhibitorSpaceEvent.space_id == w.space_a.id,
        ExhibitorSpaceEvent.kind.in_([SpaceEventKind.CONVITE_EMITIDO,
                                      SpaceEventKind.CONVITE_REEMITIDO])))
    assert emitidos == RODADAS * len(admins)


def test_emissao_concorrente_com_aceite(app, db, mailer):
    """Um convite pendente é aceito enquanto o administrador emite outro,
    para outro e-mail. Nunca termina com acesso principal ativo **e**
    convite pendente, nem com dois responsáveis."""
    w = world(db)
    for rodada in range(RODADAS):
        space = w.space_a if rodada % 2 == 0 else w.space_b
        # Começa sem acesso principal e sem convite pendente.
        access.revoke_owner(db, db.get(ExhibitorSpace, space.id), w.admin)
        for inv in _pending_owner(db, space.id):
            access.revoke_owner_invitation(db, db.get(ExhibitorSpace, space.id), inv.id, w.admin)
        db.commit()
        user = _verified(db, f"aceita{rodada}@a.com")
        access.invite_owner(db, mailer, db.get(ExhibitorSpace, space.id), user.email, w.admin)
        db.commit()
        token = mailer.last(MailKind.INVITATION, user.email).token

        def work(session, i, uid=user.id, token=token, sid=space.id, rodada=rodada):
            if i == 0:
                access.accept_invitation(session, session.get(AppUser, uid), token)
            else:
                access.invite_owner(session, mailer, session.get(ExhibitorSpace, sid),
                                    f"outro{rodada}@a.com", session.get(AdminUser, w.admin.id))

        ok, errors = race(app, work, 2)
        assert ok == 1 and errors in (["invalid_invitation"], ["owner_exists"]), errors
        owners = _active_owner_count(db, space.id)
        pendentes = _pending_owner(db, space.id)
        if errors == ["owner_exists"]:  # o aceite venceu
            assert (owners, pendentes) == (1, [])
        else:  # a emissão venceu e revogou o convite aceito
            assert owners == 0 and len(pendentes) == 1
            assert pendentes[0].email == f"outro{rodada}@a.com"


def test_revogacao_de_convite_concorrente_com_aceite(app, db, mailer):
    w = world(db)
    for rodada in range(RODADAS):
        space = w.space_a if rodada % 2 == 0 else w.space_b
        access.revoke_owner(db, db.get(ExhibitorSpace, space.id), w.admin)
        db.commit()
        user = _verified(db, f"rv{rodada}@a.com")
        access.invite_owner(db, mailer, db.get(ExhibitorSpace, space.id), user.email, w.admin)
        db.commit()
        token = mailer.last(MailKind.INVITATION, user.email).token
        invitation_id = _pending_owner(db, space.id)[0].id
        resultados: list = []

        def work(session, i, uid=user.id, token=token, sid=space.id, iid=invitation_id):
            if i == 0:
                access.accept_invitation(session, session.get(AppUser, uid), token)
            else:
                resultados.append(access.revoke_owner_invitation(
                    session, session.get(ExhibitorSpace, sid), iid,
                    session.get(AdminUser, w.admin.id)))

        ok, errors = race(app, work, 2)
        assert ok == 1 and errors in (["invalid_invitation"], ["invitation_closed"]), errors
        db.expire_all()
        convite = db.get(ExhibitorInvitation, invitation_id)
        if errors == ["invitation_closed"]:  # o aceite venceu
            assert convite.accepted_at is not None and convite.revoked_at is None
            assert _active_owner_count(db, space.id) == 1
        else:  # a revogação venceu
            assert convite.revoked_at is not None and convite.accepted_at is None
            assert _active_owner_count(db, space.id) == 0
            assert resultados == [True]


# ================================== revisão da E1: B1 e M1 sob concorrência


def test_b1_mesmo_cadastro_associado_a_dois_espacos_ao_mesmo_tempo(app, db, mailer):
    """Um só vence; o outro recebe um erro de domínio, sem violação de
    integridade escapando."""
    w = world(db)
    rev = w.edition.revisions[0]
    for rodada in range(RODADAS):
        cadastro = Exhibitor(revision_id=rev.id, name=f"LIVRE {rodada}")
        db.add(cadastro)
        db.flush()
        espacos = [access.create_space(db, w.edition, f"S{rodada}-{i}", w.admin)
                   for i in range(2)]
        db.commit()

        def work(session, i, cid=cadastro.id, sids=[e.id for e in espacos]):
            access.link_exhibitor(session, session.get(ExhibitorSpace, sids[i]),
                                  session.get(Exhibitor, cid),
                                  session.get(AdminUser, w.admin.id))

        ok, errors = race(app, work, 2)
        assert (ok, errors) == (1, ["exhibitor_already_linked"]), errors
        db.expire_all()
        assert db.scalar(select(func.count(ExhibitorSpaceLink.id)).where(
            ExhibitorSpaceLink.exhibitor_id == cadastro.id)) == 1


def _race_preloaded(app, load, act) -> dict[int, str]:
    """Duas transações simultâneas. Cada uma carrega os seus objetos
    **antes** da largada (como o chamador real, que carrega o cadastro e
    depois chama o serviço) e então age. Devolve, por transação, `"ok"` ou
    o código do erro (o nome da exceção, se não for de domínio)."""
    import threading

    from app.revision_data import RevisionDataError

    barrier = threading.Barrier(2)
    results: dict[int, str] = {}

    def run(i: int) -> None:
        session = app.state.session_factory()
        try:
            objects = load(session, i)
            barrier.wait()
            act(session, i, objects)
            session.commit()
            results[i] = "ok"
        except AccessError as e:
            session.rollback()
            results[i] = e.code
        except RevisionDataError:
            session.rollback()
            results[i] = "RevisionDataError"
        except Exception as e:  # noqa: BLE001 — aparece na asserção
            session.rollback()
            results[i] = type(e).__name__
        finally:
            session.close()

    threads = [threading.Thread(target=run, args=(i,)) for i in range(2)]
    for t in threads:
        t.start()
    for t in threads:
        t.join(30)
    return results


def test_b1_remocao_concorrente_com_associacao(app, db, mailer):
    """Remover o cadastro × associá-lo, com o cadastro já carregado pelos
    dois lados: só há dois desfechos válidos, cada um com o seu estado.

    - A associação vence: a remoção é recusada (`RevisionDataError`, o
      cadastro está associado); o cadastro existe e está associado.
    - A remoção vence: a associação encontra o cadastro removido ao
      travá-lo (`exhibitor_missing`, contrato de `link_exhibitor`); o
      cadastro não existe e não há associação.
    """
    from app import exhibitors as exhibitor_svc

    w = world(db)
    rev_id, admin_id = w.edition.revisions[0].id, w.admin.id
    desfechos = set()
    for rodada in range(RODADAS):
        cadastro = Exhibitor(revision_id=rev_id, name=f"ALVO {rodada}")
        db.add(cadastro)
        db.flush()
        espaco = access.create_space(db, w.edition, f"T{rodada}", w.admin)
        db.commit()
        cadastro_id, espaco_id = cadastro.id, espaco.id

        def load(session, i, cid=cadastro_id, sid=espaco_id):
            exhibitor = session.get(Exhibitor, cid)
            assert exhibitor is not None  # carregado antes da largada
            if i == 0:
                return (session.get(ExhibitorSpace, sid), exhibitor,
                        session.get(AdminUser, admin_id))
            return session.get(EditionRevision, rev_id), exhibitor

        def act(session, i, objects):
            if i == 0:
                access.link_exhibitor(session, *objects)
            else:
                exhibitor_svc.remove_exhibitor(session, *objects)

        resultado = _race_preloaded(app, load, act)
        db.expire_all()
        existe = db.get(Exhibitor, cadastro_id) is not None
        associado = db.scalar(select(func.count(ExhibitorSpaceLink.id)).where(
            ExhibitorSpaceLink.exhibitor_id == cadastro_id))
        if resultado == {0: "ok", 1: "RevisionDataError"}:
            assert (existe, associado) == (True, 1), rodada
        elif resultado == {0: "exhibitor_missing", 1: "ok"}:
            assert (existe, associado) == (False, 0), rodada
        else:
            raise AssertionError(f"rodada {rodada}: desfecho inválido {resultado}")
        desfechos.add(resultado[0])
    print(f"\ndesfechos da associação em {RODADAS} rodadas: {sorted(desfechos)}")


def test_m1_arquivamento_concorrente_com_aceite(app, db, mailer):
    """Arquivar a edição × aceitar o convite: ou o aceite termina antes (e a
    edição é arquivada depois), ou é recusado; nunca há vínculo criado com a
    edição já arquivada."""
    from app import editions
    from app.models import Edition, EditionStatus

    admin = create_admin(db, "adm-arq@x.com", "senha-de-admin-forte")
    db.commit()
    for rodada in range(RODADAS):
        edicao = editions.create_edition(db, slug=f"arq-{rodada}", name="A", created_by=admin)
        espaco = access.create_space(db, edicao, "E", admin)
        access.enable_space(db, espaco, admin)
        user = _verified(db, f"arq{rodada}@a.com")
        access.invite_owner(db, mailer, espaco, user.email, admin)
        db.commit()
        token = mailer.last(MailKind.INVITATION, user.email).token

        def work(session, i, uid=user.id, token=token, eid=edicao.id):
            if i == 0:
                access.accept_invitation(session, session.get(AppUser, uid), token)
            else:
                editions.change_status(session, session.get(Edition, eid),
                                       EditionStatus.ARQUIVADA)

        ok, errors = race(app, work, 2)
        assert set(errors) <= {"edition_archived"}, errors
        db.expire_all()
        assert db.get(Edition, edicao.id).status == EditionStatus.ARQUIVADA
        vinculos = db.scalar(select(func.count(ExhibitorMembership.id)).where(
            ExhibitorMembership.space_id == espaco.id))
        assert vinculos == (0 if errors else 1)


def _b1_cenario(db, w, nome):
    cadastro = Exhibitor(revision_id=w.edition.revisions[0].id, name=nome)
    db.add(cadastro)
    db.flush()
    espaco = access.create_space(db, w.edition, nome, w.admin)
    db.commit()
    return cadastro.id, espaco.id


def _b1_associar(cid, sid, aid):
    def f(session):
        access.link_exhibitor(session, session.get(ExhibitorSpace, sid),
                              session.get(Exhibitor, cid), session.get(AdminUser, aid))
    return f


def _b1_remover(cid, rid):
    def f(session):
        from app import exhibitors as exhibitor_svc

        exhibitor_svc.remove_exhibitor(session, session.get(EditionRevision, rid),
                                       session.get(Exhibitor, cid))
    return f


def test_b1_associacao_antes_da_remocao_em_ordem(app, db, mailer):
    """Determinístico: a associação trava o cadastro e fica aberta; a
    remoção espera (conferido em `pg_locks`) e, depois, é recusada."""
    from .test_web_space_actions_concurrency import _em_ordem

    w = world(db)
    cid, sid = _b1_cenario(db, w, "ORDEM A")
    esperou, resultado = _em_ordem(
        app, _b1_associar(cid, sid, w.admin.id),
        _b1_remover(cid, w.edition.revisions[0].id))
    assert esperou and resultado == {"erro": "RevisionDataError"}
    db.expire_all()
    assert db.get(Exhibitor, cid) is not None
    assert db.scalar(select(func.count(ExhibitorSpaceLink.id)).where(
        ExhibitorSpaceLink.exhibitor_id == cid)) == 1


def test_b1_remocao_antes_da_associacao_em_ordem(app, db, mailer):
    """Determinístico: a remoção trava o cadastro e fica aberta; a
    associação (com o cadastro já carregado) espera e encontra o cadastro
    removido: `exhibitor_missing`."""
    from .test_web_space_actions_concurrency import _em_ordem

    w = world(db)
    cid, sid = _b1_cenario(db, w, "ORDEM B")
    esperou, resultado = _em_ordem(
        app, _b1_remover(cid, w.edition.revisions[0].id),
        _b1_associar(cid, sid, w.admin.id))
    assert esperou and resultado == {"erro": "exhibitor_missing"}
    db.expire_all()
    assert db.get(Exhibitor, cid) is None
    assert db.scalar(select(func.count(ExhibitorSpaceLink.id)).where(
        ExhibitorSpaceLink.exhibitor_id == cid)) == 0
