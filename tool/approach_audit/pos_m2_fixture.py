"""Fixture de TESTE: a base espacial no estado PÓS-M2, materializada do Git.

A campanha M2 é histórica e terminou no lote L3 (commit ``af1e402``). Desde o
M3.2.3B a base operacional do projeto (working tree) é ``pós-M2 + campanhas
geométricas``, então a suíte histórica do M2 não pode mais ler a working tree
para provar o estado pós-M2 — e também não pode depender de um revert do M3.

Esta fixture extrai do commit pós-L3 os mesmos arquivos da fixture PRE-L0
(``pre_l0_fixture``: CSVs de ``assets/base_espacial`` e XLSXs de
``docs/base_espacial``), com a mesma convenção de bytes (``core.autocrlf=true``
só no comando), e confere os SHA-256 dos três artefatos do M2.

Só escreve em diretório temporário; nunca toca a working tree nem o índice.
"""
from __future__ import annotations

import atexit
import os
import shutil
import subprocess
import tempfile

import pre_l0_fixture as PRE

POS_M2_COMMIT = 'af1e4020c3e015398d15397a86f5301c68de0fe3'
# SHA-256 dos artefatos do M2 no estado pós-L3 (checkpoint histórico; eram os
# da classe EstadoOficialVigente antes do M3.2.3B).
POS_M2_SHA256 = {
    'assets/base_espacial/nos.csv': '8fe5da2284fde3ee09eeeae68f5de6e5252e22fd7f3579b98079f613c7951135',
    'assets/base_espacial/arestas.csv': '10096e7c746a22fd983cd82d7675641a585795c1e65798fd8a27ef6588f22739',
    'docs/base_espacial/ExpoGo_Grafo.xlsx': 'ccf696fdd4f7ffb41db051d179ab736325000fd9dbed56be431105894d36e3f2',
}
_DIRS = (('assets/base_espacial', '.csv'), ('docs/base_espacial', '.xlsx'))
_template = None


def verify(root: str) -> None:
    for rel, expected in POS_M2_SHA256.items():
        got = PRE.sha256_file(os.path.join(root, *rel.split('/')))
        if got != expected:
            raise AssertionError('fixture PÓS-M2: %s com SHA-256 %s, esperado %s' % (rel, got, expected))


def materialize(root: str) -> None:
    try:
        PRE._git('cat-file', '-e', POS_M2_COMMIT + '^{commit}')
    except (subprocess.CalledProcessError, OSError) as exc:
        raise AssertionError('fixture PÓS-M2: commit %s indisponível no repositório local — %s'
                             % (POS_M2_COMMIT, exc))
    for d, ext in _DIRS:
        os.makedirs(os.path.join(root, *d.split('/')))
        names = PRE._git('ls-tree', '--name-only', POS_M2_COMMIT, d + '/').decode('utf-8').splitlines()
        for rel in names:
            if rel.endswith(ext):
                with open(os.path.join(root, *rel.split('/')), 'wb') as f:
                    f.write(PRE._git('cat-file', '--filters', '%s:%s' % (POS_M2_COMMIT, rel)))
    verify(root)


def template() -> str:
    global _template
    if _template is None:
        root = tempfile.mkdtemp(prefix='expogo_pos_m2_')
        atexit.register(shutil.rmtree, root, True)
        materialize(root)
        _template = root
    return _template


def make_copy() -> str:
    """Cópia nova e independente da base pós-M2 (o chamador remove)."""
    root = tempfile.mkdtemp(prefix='expogo_pos_m2_c_')
    for d, _ext in _DIRS:
        shutil.copytree(os.path.join(template(), *d.split('/')), os.path.join(root, *d.split('/')))
    verify(root)
    return root
