"""Conferência LOCAL da base contra a planta oficial (só leitura).

    python tool/geometry_campaign/validar_planta.py            # resumo
    python tool/geometry_campaign/validar_planta.py --detalhe  # arestas sinalizadas

A planta (``assets/reference/PLANTA-ABCASA-2026.png``) fica fora do git; sem
ela, esta ferramenta recusa rodar (código 4) e os testes que a usam são
pulados. Os testes normais do projeto NÃO dependem dela.

Mede, para cada aresta desenhada como o app desenha (nós + traçado), o maior
trecho contínuo sobre preenchimento de estande, ignorando 12 px em cada ponta
(o ponto de aproximação fica encostado no estande, de propósito). Pixel de
estande: cor saturada (max-min > 40) ou escura e não cinza; texto e linhas
cinzas são neutros. É triagem para revisão humana, não prova absoluta.
"""
from __future__ import annotations

import argparse
import csv
import io
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import campaign as C  # noqa: E402

PLANTA = os.path.join(C.PROJECT_ROOT, 'assets', 'reference', 'PLANTA-ABCASA-2026.png')
MARGEM = 12
LIMITE = 15  # px contínuos sobre estande para sinalizar

# Recorte da Fase 5.1A: Anexo Oeste, Rua 4 e Rua 5 entre as Avenidas C e F.
RECORTE_X = (387.0, 800.0)
RECORTE_VIAS = ('Rua 4', 'Rua 5')


def planta_disponivel() -> bool:
    return os.path.exists(PLANTA)


class Planta:
    def __init__(self, path: str = PLANTA):
        from PIL import Image  # só aqui: Pillow só é exigido com a planta
        im = Image.open(path).convert('RGB')
        self.w, self.h = im.size
        self.px = im.load()

    def estande(self, x: float, y: float) -> bool:
        xi, yi = int(round(x)), int(round(y))
        if not (0 <= xi < self.w and 0 <= yi < self.h):
            return False
        p = self.px[xi, yi]
        mx, mn = max(p), min(p)
        return mx - mn > 40 or (mx < 170 and mx - mn >= 15)

    def maior_trecho(self, pts, margem: int = MARGEM) -> int:
        amostras = []
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            n = max(1, int(math.hypot(x1 - x0, y1 - y0)))
            amostras += [(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n) for i in range(n)]
        amostras.append(pts[-1])
        melhor = corrida = 0
        for i, (x, y) in enumerate(amostras):
            if i < margem or i > len(amostras) - 1 - margem or not self.estande(x, y):
                corrida = 0
                continue
            corrida += 1
            melhor = max(melhor, corrida)
        return melhor


def carregar(root: str):
    raw = C.read_files(root)
    base = C.parse(raw)
    geo = {}
    for row in csv.DictReader(io.StringIO(raw[C.GEOMETRIA].decode('utf-8'), newline='')):
        geo.setdefault(row['id_aresta'], []).append((int(row['ordem']), float(row['x']), float(row['y'])))
    return base, {k: [(x, y) for _, x, y in sorted(v)] for k, v in geo.items()}


def percurso(base, geo, eid):
    e = base.edges[eid]
    a, b = base.nodes[e['origem']], base.nodes[e['destino']]
    return [(float(a['x']), float(a['y']))] + geo.get(eid, []) + [(float(b['x']), float(b['y']))]


def no_recorte(base, eid) -> bool:
    """Aresta da Rua 4 ou Rua 5 com as duas pontas entre as Avenidas C e F."""
    e = base.edges[eid]
    if e['via'] not in RECORTE_VIAS:
        return False
    xs = [float(base.nodes[n]['x']) for n in (e['origem'], e['destino'])]
    return all(RECORTE_X[0] <= x <= RECORTE_X[1] for x in xs)


def _rua_sobre_estande(planta, base, geo, nid, passo: float = 25.0) -> bool:
    """O cruzamento está fora do eixo da rua se, saindo dele 25 px ao longo de
    qualquer CORREDOR da própria rua (seguindo o traçado), cai em estande. O
    pixel do próprio cruzamento não serve: ele fica na avenida."""
    rua = base.nodes[nid]['rua']
    for eid, e in base.edges.items():
        if e['tipo'] != 'CORREDOR' or e['via'] != rua or nid not in (e['origem'], e['destino']):
            continue
        pts = percurso(base, geo, eid)
        if e['destino'] == nid:
            pts = pts[::-1]
        resto = passo
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            seg = math.hypot(x1 - x0, y1 - y0)
            if seg >= resto:
                t = resto / seg
                if planta.estande(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t):
                    return True
                break
            resto -= seg
    return False


def conferir(root: str = C.PROJECT_ROOT, planta: Planta | None = None) -> dict:
    planta = planta or Planta()
    base, geo = carregar(root)
    trechos = {eid: planta.maior_trecho(percurso(base, geo, eid)) for eid in base.edges}
    sinalizadas = {eid for eid, t in trechos.items() if t >= LIMITE}
    recorte = {eid for eid in base.edges if no_recorte(base, eid)}
    cruz_recorte = [n for n, r in base.nodes.items()
                    if r['tipo'] == 'CRUZAMENTO' and r['rua'] in RECORTE_VIAS
                    and RECORTE_X[0] <= float(r['x']) <= RECORTE_X[1]]
    return {
        'trechos': trechos,
        'sinalizadas': sinalizadas,
        'recorte': recorte,
        'sinalizadas_recorte': sinalizadas & recorte,
        'sinalizadas_fora': sinalizadas - recorte,
        'cruzamentos_recorte': {n: _rua_sobre_estande(planta, base, geo, n) for n in cruz_recorte},
        'com_tracado': {eid: trechos[eid] for eid in geo},
    }


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--detalhe', action='store_true')
    ap.add_argument('--raiz', default=C.PROJECT_ROOT, help=argparse.SUPPRESS)
    args = ap.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):
        if stream.encoding and stream.encoding.lower() != 'utf-8':
            stream.reconfigure(encoding='utf-8')
    if not planta_disponivel():
        print('Planta de referência ausente (%s): conferência local indisponível.' % PLANTA, file=sys.stderr)
        return 4
    r = conferir(args.raiz)
    print('arestas sinalizadas (>= %d px sobre estande): %d' % (LIMITE, len(r['sinalizadas'])))
    print('  no recorte 5.1A (Rua 4/Rua 5, Av. C-F): %d de %d arestas'
          % (len(r['sinalizadas_recorte']), len(r['recorte'])))
    print('  fora do recorte: %d' % len(r['sinalizadas_fora']))
    print('cruzamentos do recorte fora do eixo da rua (25 px ao longo dela caem em estande): %d de %d'
          % (sum(r['cruzamentos_recorte'].values()), len(r['cruzamentos_recorte'])))
    print('arestas com traçado: %d (maior trecho sobre estande: %d px)'
          % (len(r['com_tracado']), max(r['com_tracado'].values(), default=0)))
    if args.detalhe:
        for eid in sorted(r['sinalizadas'], key=lambda e: -r['trechos'][e]):
            print('  %s %s %dpx%s' % (eid, 'RECORTE' if eid in r['recorte'] else 'fora',
                                      r['trechos'][eid], ''))
    return 0


if __name__ == '__main__':
    sys.exit(main())
