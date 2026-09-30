"""Fixture de TESTE: a base espacial no estado PRE-L0, materializada do Git.

Os testes do aplicador precisam começar de um estado determinístico ANTERIOR a
qualquer lote (aplicar o L0, rollback, recovery, conflito...). A base oficial do
projeto é mutável (o L0 já foi aplicado nela), então esses testes não podem
copiá-la. Esta fixture extrai do commit auditado PRE-L0 todos os CSVs de
``assets/base_espacial`` e XLSXs de ``docs/base_espacial`` para um diretório
temporário, confere o SHA-256 dos três arquivos oficiais e entrega cópias.

Convenção de bytes (explícita, independente do checkout de quem roda):
o repositório não tem ``.gitattributes``; os CSVs estão no índice como texto
com LF e o XLSX como binário (``-text``). Os arquivos oficiais auditados — os
hashes PRE-L0 abaixo — são os do checkout com ``core.autocrlf=true`` (padrão do
Git for Windows): CSV com CRLF, XLSX intocado. A fixture materializa com
``git -c core.autocrlf=true cat-file --filters``, só no próprio comando (nada é
persistido), então ``true``/``false``/``input`` na configuração externa geram os
mesmos bytes. Os hashes continuam sendo conferidos: qualquer outra diferença
(ex.: um ``.gitattributes`` futuro) falha fechado.

Dependência: o commit PRE-L0 precisa existir no repositório local (um clone raso
sem ele não serve); a falha é fechada e com mensagem explícita.

Só escreve em diretório temporário; nunca toca a working tree nem o índice.
"""
from __future__ import annotations

import atexit
import hashlib
import os
import shutil
import subprocess
import tempfile

import sources

PRE_L0_COMMIT = '92ccd8223ec714783d968da5698ac31221725f1b'
PRE_L0_SHA256 = {
    'assets/base_espacial/nos.csv': '90ee241370f2b6940b301f8b4906e48d8b70e8078cc6130fc119778e0e7c2b76',
    'assets/base_espacial/arestas.csv': '770075359c4804a66a11e33d43a47aa8352bbdf2cc3b46a724e22dfbcb6a3882',
    'docs/base_espacial/ExpoGo_Grafo.xlsx': '37d590eb79767b2dc19a4ccd7840dab31dad5a226b4fc5b709ccd7b06406b9e5',
}
# Configuração histórica do checkout que produziu os hashes auditados (só no comando).
CHECKOUT_CONFIG = ('-c', 'core.autocrlf=true')
_DIRS = (('assets/base_espacial', '.csv'), ('docs/base_espacial', '.xlsx'))
_template = None


def _git(*args, env=None) -> bytes:
    return subprocess.run(['git', *CHECKOUT_CONFIG, '-C', sources.PROJECT_ROOT, *args],
                          capture_output=True, check=True, env=env).stdout


def sha256_file(path: str) -> str:
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def verify(root: str) -> None:
    """Falha (AssertionError) se os três oficiais da raiz não forem os PRE-L0."""
    for rel, expected in PRE_L0_SHA256.items():
        got = sha256_file(os.path.join(root, *rel.split('/')))
        if got != expected:
            raise AssertionError('fixture PRE-L0: %s com SHA-256 %s, esperado %s' % (rel, got, expected))


def materialize(root: str, env=None) -> None:
    """Grava em ``root`` a base PRE-L0 do commit auditado e confere os hashes.
    ``env`` só existe para os testes simularem outra configuração Git externa."""
    try:
        _git('cat-file', '-e', PRE_L0_COMMIT + '^{commit}', env=env)
    except (subprocess.CalledProcessError, OSError) as exc:
        raise AssertionError('fixture PRE-L0: commit %s indisponível no repositório local (clone raso? '
                             'git ausente?) — %s' % (PRE_L0_COMMIT, exc))
    for d, ext in _DIRS:
        os.makedirs(os.path.join(root, *d.split('/')))
        names = _git('ls-tree', '--name-only', PRE_L0_COMMIT, d + '/', env=env).decode('utf-8').splitlines()
        for rel in names:
            if rel.endswith(ext):
                with open(os.path.join(root, *rel.split('/')), 'wb') as f:
                    f.write(_git('cat-file', '--filters', '%s:%s' % (PRE_L0_COMMIT, rel), env=env))
    verify(root)


def template() -> str:
    """Materializa uma vez por processo (a partir do commit PRE-L0)."""
    global _template
    if _template is None:
        root = tempfile.mkdtemp(prefix='expogo_pre_l0_')
        atexit.register(shutil.rmtree, root, True)
        materialize(root)
        _template = root
    return _template


def make_copy() -> str:
    """Cópia nova e independente da base PRE-L0 (o chamador remove quando terminar)."""
    root = tempfile.mkdtemp(prefix='expogo_m2_')
    for d, _ext in _DIRS:
        shutil.copytree(os.path.join(template(), *d.split('/')), os.path.join(root, *d.split('/')))
    verify(root)
    return root
