"""Proveniência do APK: a base espacial DENTRO do APK é a da versão em teste?

Regra (F5.1B.1): nenhum teste Android de campanha espacial é válido se os
assets espaciais do APK instalado não tiverem os hashes da versão sob teste.
Na rodada anterior, a investigação no aparelho rodou um APK antigo (F5.1B)
enquanto a working tree já era F5.1B.1 — só a conferência dos bytes dentro do
APK revelou.

Compara o SHA-256 dos 4 arquivos espaciais (nos, arestas, arestas_geometria,
referencias_ponto) empacotados em `assets/flutter_assets/` com:
- a `saida` do manifesto da campanha (padrão: lote_f51c1.json, a versão em teste);
- e com a working tree (o que `flutter build` empacotaria agora).

Uso:
    python conferir_apk.py [APK] [--manifesto lote_f51c1.json]
    python conferir_apk.py --adb           # puxa o APK INSTALADO no aparelho

Saída 0 = APK conforme; 1 = divergente (o teste no aparelho não vale); 2 =
erro de uso/arquivo. Só leitura: não grava nada no projeto.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import subprocess
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import campaign as C  # noqa: E402

PACOTE = 'com.expogo.expogo'
APK_PADRAO = os.path.join(C.PROJECT_ROOT, 'build', 'app', 'outputs', 'flutter-apk', 'app-release.apk')
PREFIXO = 'assets/flutter_assets/'


def hashes_do_apk(apk: str) -> dict:
    """SHA-256 dos arquivos espaciais dentro do APK (None se ausente)."""
    out = {}
    with zipfile.ZipFile(apk) as z:
        nomes = set(z.namelist())
        for rel in C.ALL_FILES:
            nome = PREFIXO + rel
            out[rel] = hashlib.sha256(z.read(nome)).hexdigest() if nome in nomes else None
    return out


def hashes_da_working_tree(root: str = C.PROJECT_ROOT) -> dict:
    out = {}
    for rel in C.ALL_FILES:
        with open(os.path.join(root, *rel.split('/')), 'rb') as f:
            out[rel] = hashlib.sha256(f.read()).hexdigest()
    return out


def conferir(apk: str, manifesto: str, root: str = C.PROJECT_ROOT) -> list:
    """Lista de divergências (vazia = conforme).

    Certificação completa exige os QUATRO arquivos espaciais no manifesto e no
    APK: manifesto de campanha que não versiona algum deles (ex.: F5.1B, só 3)
    não certifica — o arquivo ausente é recusado, nunca ignorado."""
    try:
        esperado = C.load_manifest(manifesto)['saida']['sha256']
    except C.CampaignError as e:
        return ['manifesto inválido (%s) — certificação completa recusada' % e]
    no_apk = hashes_do_apk(apk)
    wt = hashes_da_working_tree(root)
    erros = []
    for rel in C.ALL_FILES:
        if rel not in esperado:
            erros.append('%s: sem hash no manifesto — certificação completa recusada' % rel)
            if no_apk[rel] is None:
                erros.append('%s: ausente no APK' % rel)
            continue
        if no_apk[rel] is None:
            erros.append('%s: ausente no APK' % rel)
        elif no_apk[rel] != esperado[rel]:
            erros.append('%s: APK %s != manifesto %s' % (rel, no_apk[rel][:16], esperado[rel][:16]))
        if wt[rel] != esperado[rel]:
            erros.append('%s: working tree %s != manifesto %s' % (rel, wt[rel][:16], esperado[rel][:16]))
    return erros


def puxar_apk_instalado(destino: str) -> str:
    adb = os.path.join(os.environ.get('LOCALAPPDATA', ''), 'Android', 'Sdk', 'platform-tools', 'adb.exe')
    adb = adb if os.path.exists(adb) else 'adb'
    caminho = subprocess.run([adb, 'shell', 'pm', 'path', PACOTE], capture_output=True, text=True,
                             check=True).stdout.strip().splitlines()
    base = next((linha[len('package:'):] for linha in caminho if linha.endswith('base.apk')), None)
    if not base:
        raise RuntimeError('%s não está instalado no aparelho' % PACOTE)
    local = os.path.join(destino, 'instalado.apk')
    subprocess.run([adb, 'pull', base, local], capture_output=True, check=True)
    return local


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('apk', nargs='?', default=APK_PADRAO)
    ap.add_argument('--manifesto', default=os.path.join(HERE, 'lote_f51c1.json'))
    ap.add_argument('--adb', action='store_true', help='confere o APK instalado no aparelho')
    args = ap.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):
        if stream.encoding and stream.encoding.lower() != 'utf-8':
            stream.reconfigure(encoding='utf-8')
    with tempfile.TemporaryDirectory() as tmp:
        try:
            apk = puxar_apk_instalado(tmp) if args.adb else args.apk
            if not os.path.exists(apk):
                print('APK não encontrado: %s' % apk, file=sys.stderr)
                return 2
            erros = conferir(apk, args.manifesto)
            no_apk = hashes_do_apk(apk)
        except (zipfile.BadZipFile, KeyError, RuntimeError, subprocess.CalledProcessError) as e:
            print('erro: %s' % e, file=sys.stderr)
            return 2
    for rel in C.ALL_FILES:
        print('%-45s %s' % (rel, no_apk[rel] or 'AUSENTE'))
    if erros:
        print('APK DIVERGENTE — teste no aparelho NÃO vale para %s:' % os.path.basename(args.manifesto))
        for e in erros:
            print('  ' + e)
        return 1
    print('APK conforme: base espacial = saída de %s' % os.path.basename(args.manifesto))
    return 0


if __name__ == '__main__':
    sys.exit(main())
