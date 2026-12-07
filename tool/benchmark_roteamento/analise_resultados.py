#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Análise dos resultados do benchmark de sensibilidade (M6.1, M1.3, M4.1).

Entradas (geradas pelo benchmark em Dart):
  --pares   resultados_pares.csv  (custo e mudanças de via por par e configuração)
  --tempos  tempos_brutos_*.csv   (tempos individuais; do dispositivo físico para M4.1)
  --nos / --arestas  CSVs da base espacial (para a conferência independente)

Faz três coisas:
  1. CONFERÊNCIA INDEPENDENTE: reimplementa o critério da seção 4.5 do TCC em
     Python (sem usar o código Dart) sobre os mesmos pares e compara custo e
     mudanças de via com o que o app calculou. Qualquer divergência é listada.
  2. TABELA 3 do TCC (seção 6.4), a partir dos números do app.
  3. Teste de postos sinalizados de Wilcoxon (mudanças de via, 0% x 2%, α = 0,05)
     e a decisão do critério M6.1.

Definições fixadas antes da coleta (documentadas no TCC):
  - acréscimo de custo (%) = (custo / Dmin - 1) x 100, com Dmin o custo do Dijkstra;
  - "rota distinta do Dijkstra" = custo maior que Dmin OU menos mudanças de via
    que o Dijkstra (o Dijkstra desempata de forma fixa: primeiro caminho achado);
  - percentil 95 pelo método do posto mais próximo: elemento de posição
    ceil(0,95 n) na lista ordenada;
  - estatísticas de tempo sobre todas as medições individuais (pares x repetições).
"""
import argparse
import sys
import csv
import heapq
import math
import statistics
from collections import defaultdict

PROIBIDOS = {"POI", "POI_WC", "CONTROLE"}
EPS_REL = 1e-9  # mesma folga relativa do app (RoutingConstants)


# ----------------------------------------------------------------- base
def carregar_base(nos_csv, arestas_csv):
    tipo, expositor = {}, defaultdict(set)
    with open(nos_csv, newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            tipo[r["id"]] = r["tipo"].strip().upper()
            if r.get("id_expositor"):
                expositor[r["id_expositor"]].add(r["id"])
    adj = defaultdict(list)
    with open(arestas_csv, newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            if r["sentido"].strip().lower() != "bidirecional":
                raise SystemExit("A conferência assume arestas bidirecionais: " + r["id"])
            u, v, w = r["origem"], r["destino"], float(r["peso"])
            via = (r.get("via") or "").strip() or None
            adj[u].append((v, w, via))
            adj[v].append((u, w, via))
    return tipo, adj, expositor


def pode_expandir(n, origem, tipo):
    return n == origem or tipo.get(n) not in PROIBIDOS


def dmin_global(adj, tipo, origem, alvos):
    dist, pq = {origem: 0.0}, [(0.0, origem)]
    fechados = set()
    while pq:
        c, u = heapq.heappop(pq)
        if u in fechados:
            continue
        fechados.add(u)
        if u in alvos:
            return c
        if not pode_expandir(u, origem, tipo):
            continue
        for v, w, _ in adj[u]:
            nc = c + w
            if nc < dist.get(v, math.inf):
                dist[v] = nc
                heapq.heappush(pq, (nc, v))
    return None


def roteador(adj, tipo, origem, alvos, dmin, tol_pct):
    """Critério da seção 4.5: menor número de mudanças de via entre as rotas de
    custo <= (1 + tol) x Dmin; empate pelo menor custo. Estados (nó, última via
    nomeada); rótulos equivalentes ou dominados são descartados."""
    limite = dmin * (1 + tol_pct / 100.0)
    teto = limite + abs(limite) * EPS_REL
    rotulos = defaultdict(list)
    rotulos[(origem, None)] = [(0.0, 0)]
    pq = [(0, 0.0, origem, None)]  # (mudanças, custo, nó, última via)
    while pq:
        m, c, u, ult = heapq.heappop(pq)
        if u in alvos:
            return c, m  # primeiro destino retirado já é o ótimo (chave monótona)
        if (c, m) not in rotulos[(u, ult)]:
            continue
        if not pode_expandir(u, origem, tipo):
            continue
        for v, w, via in adj[u]:
            nc = c + w
            if nc > teto:
                continue
            if via is None:
                nult, nm = ult, m
            elif ult is None:
                nult, nm = via, m
            elif via == ult:
                nult, nm = ult, m
            else:
                nult, nm = via, m + 1
            est = (v, nult)
            if any(cc <= nc and mm <= nm for cc, mm in rotulos[est]):
                continue
            rotulos[est] = [(cc, mm) for cc, mm in rotulos[est]
                            if not (nc <= cc and nm <= mm)] + [(nc, nm)]
            heapq.heappush(pq, (nm, nc, v, nult))
    return None


# ------------------------------------------------------------ resultados
def ler_pares(caminho):
    dados = defaultdict(dict)  # (origem, destino) -> configuração -> (custo, mudanças)
    with open(caminho, newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            dados[(r["origem"], r["destino"])][r["configuracao"]] = (
                float(r["custo"]), int(r["mudancas_via"]))
    return dados


def ler_tempos(caminho):
    tempos = defaultdict(list)  # configuração -> [ms]
    with open(caminho, newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            tempos[r["configuracao"]].append(float(r["tempo_ms"]))
    return tempos


def p95(valores):
    ordenados = sorted(valores)
    return ordenados[math.ceil(0.95 * len(ordenados)) - 1]


def wilcoxon(x, y):
    from scipy.stats import wilcoxon as w
    dif = [a - b for a, b in zip(x, y) if a != b]
    if not dif:
        return None, 1.0, 0, "sem diferenças"
    r = w(x, y, zero_method="wilcox", method="auto")
    metodo = "exato" if len(dif) <= 50 and len(set(abs(d) for d in dif)) == len(dif) else "aproximação normal"
    return float(r.statistic), float(r.pvalue), len(dif), metodo


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser()
    ap.add_argument("--pares", required=True)
    ap.add_argument("--tempos", required=True)
    ap.add_argument("--nos", default="assets/base_espacial/nos.csv")
    ap.add_argument("--arestas", default="assets/base_espacial/arestas.csv")
    ap.add_argument("--saida", required=True, help="prefixo dos arquivos de saída")
    a = ap.parse_args()

    dados = ler_pares(a.pares)
    tipo, adj, expositor = carregar_base(a.nos, a.arestas)
    configs = ["Dijkstra", "Tolerancia_0", "Tolerancia_1", "Tolerancia_2",
               "Tolerancia_5", "Tolerancia_10"]

    # 1. Conferência independente
    divergencias, conferidos = [], 0
    for (origem, exp), medidas in dados.items():
        alvos = expositor[exp]
        dmin = dmin_global(adj, tipo, origem, alvos)
        if dmin is None or abs(dmin - medidas["Dijkstra"][0]) > 1e-6:
            divergencias.append((origem, exp, "Dijkstra", medidas["Dijkstra"][0], dmin))
        for cfg in configs[1:]:
            esperado = roteador(adj, tipo, origem, alvos, dmin, int(cfg.split("_")[1]))
            obtido = medidas[cfg]
            conferidos += 1
            if esperado is None or abs(esperado[0] - obtido[0]) > 1e-6 or esperado[1] != obtido[1]:
                divergencias.append((origem, exp, cfg, obtido, esperado))

    # 2. Tabela 3
    tempos = ler_tempos(a.tempos)
    mud_dij = {k: v["Dijkstra"][1] for k, v in dados.items()}
    custo_dij = {k: v["Dijkstra"][0] for k, v in dados.items()}
    linhas = []
    for cfg in configs:
        acr = [(v[cfg][0] / custo_dij[k] - 1) * 100 for k, v in dados.items()]
        mud = [v[cfg][1] for v in dados.values()]
        dist = [1 for k, v in dados.items()
                if v[cfg][0] > custo_dij[k] * (1 + EPS_REL) or v[cfg][1] < mud_dij[k]]
        le = [1 for k, v in dados.items() if v[cfg][1] <= mud_dij[k]]
        t = tempos.get(cfg, [])
        linhas.append({
            "configuracao": cfg,
            "acrescimo_medio_custo_pct": round(statistics.mean(acr), 3),
            "acrescimo_max_custo_pct": round(max(acr), 3),
            "mudancas_via_media": round(statistics.mean(mud), 3),
            "reducao_media_vs_dijkstra": round(statistics.mean(mud_dij[k] - v[cfg][1] for k, v in dados.items()), 3),
            "pares_rota_distinta_pct": round(100 * len(dist) / len(dados), 1),
            "pares_mudancas_menor_ou_igual_pct": round(100 * len(le) / len(dados), 1),
            "tempo_medio_ms": round(statistics.mean(t), 3) if t else "",
            "tempo_mediana_ms": round(statistics.median(t), 3) if t else "",
            "tempo_p95_ms": round(p95(t), 3) if t else "",
            "n_medicoes_tempo": len(t),
        })
    with open(a.saida + "_tabela3.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(linhas[0]))
        w.writeheader()
        w.writerows(linhas)

    # 3. Wilcoxon 0% x 2% e decisão M6.1
    m0 = [v["Tolerancia_0"][1] for v in dados.values()]
    m2 = [v["Tolerancia_2"][1] for v in dados.values()]
    estat, p, n_dif, metodo = wilcoxon(m0, m2)
    acr2 = next(l for l in linhas if l["configuracao"] == "Tolerancia_2")["acrescimo_medio_custo_pct"]
    reduz = statistics.mean(m2) < statistics.mean(m0)
    m61 = reduz and p < 0.05 and acr2 <= 1.0
    m13 = all(l["pares_mudancas_menor_ou_igual_pct"] == 100.0 for l in linhas)

    resumo = [
        f"Pares: {len(dados)}",
        f"Conferência independente (Python x app): {conferidos} rotas conferidas, "
        f"{len(divergencias)} divergência(s)",
        f"Mudanças de via, tolerância 0%: média {statistics.mean(m0):.3f}",
        f"Mudanças de via, tolerância 2%: média {statistics.mean(m2):.3f}",
        f"Wilcoxon 0% x 2%: estatística W = {estat}; p = {p:.6g}; "
        f"pares com diferença = {n_dif}; método = {metodo}",
        f"Acréscimo médio de custo a 2%: {acr2}%",
        f"M1.3 (mudanças <= Dijkstra em todos os pares e configurações): {'SIM' if m13 else 'NÃO'}",
        f"M6.1 (reduz mudanças vs 0% com p<0,05 e acréscimo médio <= 1%): "
        f"{'ATENDIDO' if m61 else 'NÃO ATENDIDO'}",
    ]
    for d in divergencias[:20]:
        resumo.append(f"  divergência: {d}")
    with open(a.saida + "_resumo.txt", "w", encoding="utf-8") as f:
        f.write("\n".join(resumo) + "\n")
    print("\n".join(resumo))


if __name__ == "__main__":
    main()
