"""F6.2 / E4.4: custo em consultas do detalhe do espaço.

O histórico de convites (`space_overview.invitation_history`) carrega as
permissões de todos os convites de uma vez: o número de consultas do
detalhe não cresce com o número de convites. O conteúdo (ordem dos
convites, permissões em ordem alfabética, situação) é conferido também.
"""

from __future__ import annotations

from app import exhibitor_access as access
from app import space_overview as overview
from app.identity import secret_hash
from app.models import ExhibitorInvitation, InvitationPermission, MembershipRole, utcnow

from .identity_support import world
from .test_web_spaces import counting, url


def _convites_de_funcionario(db, space, n: int, start: int = 0) -> None:
    for i in range(start, start + n):
        inv = ExhibitorInvitation(
            space_id=space.id, email=f"f{i}@x.com", role=MembershipRole.FUNCIONARIO,
            token_hash=secret_hash(f"t{i}"), expires_at=utcnow() + access.INVITATION_TTL)
        inv.permission_rows = [InvitationPermission(permission=p)
                               for p in ("publicacoes.publicar", "estatisticas.ver")]
        db.add(inv)
    db.commit()


def test_detalhe_nao_cresce_com_os_convites(app, db, logged, mailer):
    w = world(db)
    detalhe = url(w.edition, w.space_a.public_id)
    _convites_de_funcionario(db, w.space_a, 2)
    access.invite_owner(db, mailer, w.space_a, "dono@a.com", w.admin)
    db.commit()

    def medir():
        db.expire_all()
        with counting(app.state.engine) as servico:
            overview.space_detail(db, w.edition, w.space_a.public_id)
        with counting(app.state.engine) as pagina:
            assert logged.get(detalhe).status_code == 200
        return servico["n"], pagina["n"]

    poucos = medir()
    _convites_de_funcionario(db, w.space_a, 30, start=2)
    for i in range(10):  # reemissões: convites de acesso principal revogados
        access.invite_owner(db, mailer, w.space_a, f"dono{i}@a.com", w.admin)
        db.commit()
    muitos = medir()
    print(f"\nconsultas (serviço, página) com 3 e com 43 convites: {poucos} -> {muitos}")
    assert muitos == poucos

    db.expire_all()
    detalhe_ = overview.space_detail(db, w.edition, w.space_a.public_id)
    assert len(detalhe_.staff_invitations) == 32
    assert all(i.permissions == ("estatisticas.ver", "publicacoes.publicar")
               for i in detalhe_.staff_invitations)
    donos = detalhe_.owner_invitations
    assert len(donos) == 11 and [i.state for i in donos].count("pendente") == 1
    assert donos[0].email == "dono9@a.com"  # do mais recente ao mais antigo
    assert all(i.permissions == () for i in donos)
