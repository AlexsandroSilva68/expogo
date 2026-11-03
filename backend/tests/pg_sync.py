"""Sincronização determinística dos testes de concorrência (PostgreSQL).

A espera conferida é **da transação certa, pela transação certa**: o PID
de cada conexão participante é lido antes de ela agir, e a espera só
conta quando `pg_blocking_pids(<segunda>)` contém a primeira. Uma trava
pendente de qualquer outra conexão (o que a consulta genérica a
`pg_locks WHERE NOT granted` aceitava) não serve. O prazo é só proteção
contra teste travado; ele nunca substitui a confirmação da espera.
"""

from __future__ import annotations

import queue
import threading
import time
from collections.abc import Callable

from sqlalchemy import text
from sqlalchemy.orm import Session

from app.access_errors import AccessError

#: Proteção contra teste travado (não é sincronização).
PRAZO = 10.0


def pid_de(session: Session) -> int:
    """PID da conexão da transação de [session] (abre a transação)."""
    return session.execute(text("SELECT pg_backend_pid()")).scalar_one()


def esperando_por(
    app,
    esperando: int,
    bloqueador: int,
    *,
    viva: Callable[[], bool] = lambda: True,
    prazo: float = PRAZO,
) -> bool:
    """Se a conexão [esperando] está parada numa trava mantida pela conexão
    [bloqueador]. Para cedo (falso) se a transação que deveria esperar já
    terminou ([viva])."""
    fim = time.monotonic() + prazo
    while time.monotonic() < fim and viva():
        with app.state.engine.connect() as conn:
            if conn.execute(
                text("SELECT CAST(:b AS integer) = ANY(pg_blocking_pids(:w))"),
                {"b": bloqueador, "w": esperando},
            ).scalar():
                return True
        time.sleep(0.02)
    return False


def rodar_capturando(app, passo: Callable[[Session], None], resultado: dict,
                     pids: queue.Queue) -> None:
    """Roda [passo] numa sessão nova, publica o PID antes e grava o
    resultado (`{"ok": True}` ou `{"erro": código}`)."""
    s = app.state.session_factory()
    try:
        pids.put(pid_de(s))
        passo(s)
        s.commit()
        resultado["ok"] = True
    except AccessError as e:
        s.rollback()
        resultado["erro"] = e.code
    except Exception as e:  # noqa: BLE001 — registra qualquer outra falha
        s.rollback()
        resultado["erro"] = type(e).__name__
    finally:
        s.close()


def em_ordem(app, primeiro, segundo) -> tuple[bool, dict]:
    """[primeiro] roda e segura a transação aberta; [segundo] roda em outra
    thread. Só depois de confirmar que [segundo] está bloqueada **por
    [primeiro]**, [primeiro] confirma. Devolve se a espera foi confirmada e
    o resultado de [segundo]."""
    resultado: dict = {}
    pids: queue.Queue[int] = queue.Queue()
    s1 = app.state.session_factory()
    try:
        p1 = pid_de(s1)
        primeiro(s1)
        t = threading.Thread(target=rodar_capturando, args=(app, segundo, resultado, pids))
        t.start()
        p2 = pids.get(timeout=PRAZO)
        esperou = esperando_por(app, p2, p1, viva=t.is_alive)
        s1.commit()
    finally:
        s1.close()
    t.join(30)
    assert not t.is_alive(), "a segunda transação não terminou"
    return esperou, resultado
