"""Sobe o painel real (FastAPI + uvicorn) com as revisões 1 e 2 da ABCasa
2026 publicadas, para o teste ponta a ponta da sincronização do app
(ADR-F53-001, Fase 8: `test/data/sync/package_sync_e2e_test.dart`).

Banco SQLite em memória e armazenamento numa pasta indicada; escuta só em
127.0.0.1, numa porta livre. Escreve ``PRONTO <porta>`` quando a consulta
pública responde e serve até ser encerrado.

    python -m tests.servidor_para_app <pasta nova>
"""

from __future__ import annotations

import socket
import sys
import threading
import time
import urllib.request
from pathlib import Path

import uvicorn

from .exportar_para_app import published_app


def main(out: Path) -> None:
    app = published_app(out / "armazenamento")
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    server = uvicorn.Server(uvicorn.Config(app, host="127.0.0.1", port=port, log_level="warning"))
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    url = f"http://127.0.0.1:{port}/api/v1/edicoes/abcasa-2026/publicada"
    for _ in range(200):
        try:
            with urllib.request.urlopen(url, timeout=1) as r:
                if r.status == 200:
                    break
        except OSError:
            time.sleep(0.05)
    print(f"PRONTO {port}", flush=True)
    try:
        while thread.is_alive():
            thread.join(0.5)
    except KeyboardInterrupt:
        server.should_exit = True


if __name__ == "__main__":
    main(Path(sys.argv[1]))
