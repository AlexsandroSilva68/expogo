#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gera os cartões de cenário do teste de usabilidade em bancada.

Cada cenário usa dados reais da base da ABCasa (nada inventado):
  - origem: um cruzamento (Rua × Avenida), escolhido no app pela seleção
    "ruas e avenidas";
  - destino: um expositor, escolhido pela busca por nome;
  - desvio (T4): um cruzamento vizinho de um cruzamento da rota, que não
    pertence a ela, informado ao participante como a posição em que ele está.

Os cenários saem dos pares do benchmark (mesma semente, mesma base), em ordem
de arquivo, filtrando origens que sejam cruzamento com rua e avenida
nomeadas e rotas com 2 a 4 mudanças de via à tolerância de 2%. A sequência de
vias é uma referência do avaliador: o que vale como gabarito é a rota que o
aplicativo exibe, conferida na sessão de referência.

Uso:
  python gerar_cenarios.py PARES_CSV SAIDA_MD [quantidade]
"""
import csv
import heapq
import sys
from collections import defaultdict

PROIBIDOS = {"POI", "POI_WC", "CONTROLE"}


def carregar():
    nos, expositores = {}, {}
    with open("assets/base_espacial/nos.csv", newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            nos[r["id"]] = r
    with open("assets/base_espacial/expositores.csv", newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            expositores[r["id_expositor"]] = r
    adj = defaultdict(list)
    with open("assets/base_espacial/arestas.csv", newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            u, v, w = r["origem"], r["destino"], float(r["peso"])
            via = (r.get("via") or "").strip() or None
            adj[u].append((v, w, via)); adj[v].append((u, w, via))
    return nos, expositores, adj


def pode(n, origem, nos):
    return n == origem or nos[n]["tipo"].strip().upper() not in PROIBIDOS


def dmin(adj, nos, origem, alvos):
    dist, pq, fechados = {origem: 0.0}, [(0.0, origem)], set()
    while pq:
        c, u = heapq.heappop(pq)
        if u in fechados:
            continue
        fechados.add(u)
        if u in alvos:
            return c
        if not pode(u, origem, nos):
            continue
        for v, w, _ in adj[u]:
            if c + w < dist.get(v, 1e18):
                dist[v] = c + w
                heapq.heappush(pq, (c + w, v))
    return None


def rota(adj, nos, origem, alvos, dm, tol_pct):
    """Mesmo critério da seção 4.5, devolvendo o caminho (lista de (nó, via))."""
    teto = dm * (1 + tol_pct / 100.0) * (1 + 1e-9)
    rotulos = defaultdict(list)
    rotulos[(origem, None)] = [(0.0, 0)]
    pais = {}  # id do rótulo -> (id do pai, nó, via da aresta)
    seq = 0
    pq = [(0, 0.0, seq, origem, None)]
    pais[0] = (None, origem, None)
    while pq:
        m, c, rid, u, ult = heapq.heappop(pq)
        if u in alvos:
            caminho, cur = [], rid
            while cur is not None:
                pai, no, via = pais[cur]
                caminho.append((no, via))
                cur = pai
            return c, m, caminho[::-1]
        if (c, m) not in rotulos[(u, ult)] or not pode(u, origem, nos):
            continue
        for v, w, via in adj[u]:
            nc = c + w
            if nc > teto:
                continue
            if via is None:
                nult, nm = ult, m
            elif ult is None or via == ult:
                nult, nm = via, m
            else:
                nult, nm = via, m + 1
            est = (v, nult)
            if any(cc <= nc and mm <= nm for cc, mm in rotulos[est]):
                continue
            rotulos[est] = [(cc, mm) for cc, mm in rotulos[est]
                            if not (nc <= cc and nm <= mm)] + [(nc, nm)]
            seq += 1
            pais[seq] = (rid, v, via)
            heapq.heappush(pq, (nm, nc, seq, v, nult))
    return None


def cruzamento_nomeado(no):
    return (no["tipo"].strip().upper() == "CRUZAMENTO" and no.get("rua") and no.get("avenida"))


def main():
    pares_csv, saida = sys.argv[1], sys.argv[2]
    quantidade = int(sys.argv[3]) if len(sys.argv) > 3 else 5
    nos, expositores, adj = carregar()
    por_exp = defaultdict(set)
    for i, n in nos.items():
        if n.get("id_expositor"):
            por_exp[n["id_expositor"]].add(i)

    vistos_o, vistos_d, cenarios = set(), set(), []
    with open(pares_csv, newline="", encoding="utf-8") as f:
        linhas = [r for r in csv.DictReader(f) if r["configuracao"] == "Tolerancia_2"]
    for r in linhas:
        o, e = r["origem"], r["destino"]
        if o not in nos or not cruzamento_nomeado(nos[o]) or not 2 <= int(r["mudancas_via"]) <= 4:
            continue
        if o in vistos_o or e in vistos_d:
            continue
        alvos = por_exp[e]
        dm = dmin(adj, nos, o, alvos)
        res = rota(adj, nos, o, alvos, dm, 2)
        if res is None:
            continue
        custo, mud, caminho = res
        ids = [n for n, _ in caminho]
        # desvio: cruzamento nomeado vizinho de um cruzamento da segunda metade
        desvio = None
        for n in ids[len(ids) // 2:]:
            for v, _, _ in sorted(adj[n]):
                if v not in ids and cruzamento_nomeado(nos[v]):
                    desvio = v
                    break
            if desvio:
                break
        if not desvio:
            continue
        vias = []
        for _, via in caminho:
            if via and (not vias or vias[-1] != via):
                vias.append(via)
        cenarios.append((o, e, mud, vias, desvio))
        vistos_o.add(o); vistos_d.add(e)
        if len(cenarios) == quantidade:
            break

    linhas_md = [
        "# Cartões de cenário — teste de usabilidade em bancada",
        "",
        "Gerados a partir da base real da ABCasa (pares do benchmark, semente 2026). "
        "O avaliador entrega ao participante **somente a parte \"Para o participante\"**. "
        "A parte \"Para o avaliador\" é referência: o gabarito é a rota que o aplicativo exibe, "
        "conferida na sessão de referência antes das sessões.",
        "",
    ]
    for k, (o, e, mud, vias, desvio) in enumerate(cenarios, 1):
        rot_o = nos[o]["rotulo"]; rot_d = nos[desvio]["rotulo"]
        nome = expositores[e]["nome"]
        linhas_md += [
            f"## Cenário C{k}", "",
            "**Para o participante**", "",
            f"- **T1:** você está no cruzamento **{rot_o}**. Quer ir até o estande de **{nome}**. "
            "Escolha a origem e o destino e inicie a rota.",
            "- **T2:** leia a primeira instrução, mostre na planta onde essa etapa termina e confirme o primeiro checkpoint.",
            "- **T3:** continue até o destino; antes de confirmar cada checkpoint, mostre na planta onde ele fica.",
            f"- **T4:** (lido pelo avaliador no momento certo) \"Você percebe que, na verdade, está no cruzamento **{rot_d}**. "
            "Use a ajuda do aplicativo para informar onde está e refazer a rota.\"", "",
            "**Para o avaliador**", "",
            f"- Origem (id): `{o}`; destino: {nome} (`{e}`); desvio (id): `{desvio}`.",
            f"- Mudanças de via esperadas (tolerância de 2%): {mud}; vias na ordem: {' → '.join(vias)}.",
            "- Anotar no cronômetro de cada tarefa: do comando do avaliador até a conclusão declarada pelo participante.", "",
        ]
    open(saida, "w", encoding="utf-8").write("\n".join(linhas_md) + "\n")
    print(f"{len(cenarios)} cenários gerados em {saida}")


if __name__ == "__main__":
    main()
