#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Separa a saída de console do benchmark do dispositivo em arquivos CSV.

Uso:
  python capturar_saida_dispositivo.py saida_console.txt PASTA_DE_SAIDA

Lê as linhas com os prefixos BENCH_PARAM, BENCH_PARES, BENCH_TEMPOS e
BENCH_FIM (ignorando o resto do log do Flutter) e grava:
  resultados_pares_dispositivo.csv, tempos_brutos_dispositivo.csv e
  parametros_dispositivo.txt.
Falha se o experimento não chegou ao BENCH_FIM (execução incompleta).
"""
import re
import sys
from pathlib import Path

CAB_PARES = ("origem,destino,configuracao,custo,mudancas_via,tempo_medio_ms,"
             "tempos_ms_repeticoes")
CAB_TEMPOS = "origem,destino,configuracao,repeticao,tempo_ms"


def main():
    entrada, pasta = Path(sys.argv[1]), Path(sys.argv[2])
    pasta.mkdir(parents=True, exist_ok=True)
    pares, tempos, params, fim = [], [], [], None
    for linha in entrada.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.search(r"(BENCH_(?:PARAM|PARES|TEMPOS|FIM)),(.*)$", linha)
        if not m:
            continue
        tipo, resto = m.group(1), m.group(2).strip()
        if tipo == "BENCH_PARES":
            pares.append(resto)
        elif tipo == "BENCH_TEMPOS":
            tempos.append(resto)
        elif tipo == "BENCH_PARAM":
            params.append(resto)
        else:
            fim = int(resto)
    if fim is None or fim != len(pares):
        raise SystemExit(f"Saída incompleta: FIM={fim}, linhas de pares={len(pares)}")
    (pasta / "resultados_pares_dispositivo.csv").write_text(
        CAB_PARES + "\n" + "\n".join(pares) + "\n", encoding="utf-8")
    (pasta / "tempos_brutos_dispositivo.csv").write_text(
        CAB_TEMPOS + "\n" + "\n".join(tempos) + "\n", encoding="utf-8")
    (pasta / "parametros_dispositivo.txt").write_text(
        "\n".join(params) + "\n", encoding="utf-8")
    print(f"ok: {len(pares)} linhas de pares, {len(tempos)} tempos")


if __name__ == "__main__":
    main()
