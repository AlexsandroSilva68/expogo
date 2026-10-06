"""Conferência LOCAL da base contra a planta oficial (só leitura).

    python tool/geometry_campaign/validar_planta.py            # resumo
    python tool/geometry_campaign/validar_planta.py --detalhe  # arestas sinalizadas
    python tool/geometry_campaign/validar_planta.py --fachadas [--xmin 2594]

A planta (``assets/reference/PLANTA-ABCASA-2026.png``) fica fora do git; sem
ela, esta ferramenta recusa rodar (código 4) e os testes que a usam são
pulados. Os testes normais do projeto NÃO dependem dela.

Mede, para cada aresta desenhada como o app desenha (nós + traçado), o maior
trecho contínuo sobre preenchimento de estande, ignorando 12 px em cada ponta
(o ponto de aproximação fica encostado no estande, de propósito). Pixel de
estande: cor saturada (max-min > 40) ou escura e não cinza; texto e linhas
cinzas são neutros. É triagem para revisão humana, não prova absoluta.

Oráculo de fachada (F5.1B.1, ``conferir_fachadas``): "o ponto não está em cima
de um estande" não basta — ele precisa encarar, na direção do ``lado``
cadastrado, um estande só do próprio expositor. Acusa ponto sem fachada à
frente (longe, do lado errado da via, ou lado incoerente) e estande encarado
por expositores diferentes (ponto no lugar do vizinho).
"""
from __future__ import annotations

import argparse
import csv
import io
import math
import os
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import campaign as C  # noqa: E402

PLANTA = os.path.join(C.PROJECT_ROOT, 'assets', 'reference', 'PLANTA-ABCASA-2026.png')
MARGEM = 12
LIMITE = 15  # px contínuos sobre estande para sinalizar

# Oráculo de fachada (F5.1B.1): o ponto de aproximação precisa encarar, na
# direção do 'lado' cadastrado, um estande que seja SÓ do próprio expositor.
# 'Norte (voltado para a Rua X)' = fachada norte: o estande fica ao sul.
DIRECAO = {'Norte': (0, 1), 'Sul': (0, -1), 'Leste': (-1, 0), 'Oeste': (1, 0)}
ALCANCE_FACHADA = 80
FOLGA_TEXTO = 6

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

    def classe(self, x: int, y: int) -> str:
        """'S' estande (preenchimento saturado), 'D' borda/linha escura, 'W'
        branco (área externa ou texto), '.' piso cinza."""
        if not (0 <= x < self.w and 0 <= y < self.h):
            return 'W'
        p = self.px[x, y]
        if min(p) > 245:
            return 'W'
        if max(p) - min(p) > 40:
            return 'S'
        if max(p) < 120:
            return 'D'
        return '.'

    def _estende(self, x: int, y: int, dx: int, dy: int) -> tuple:
        """Último pixel 'S' andando em (dx, dy): atravessa o texto do rótulo
        (até FOLGA_TEXTO px sem 'S') e para na borda escura ou no piso."""
        last, gap = (x, y), 0
        while True:
            x, y = x + dx, y + dy
            c = self.classe(x, y)
            if c == 'S':
                last, gap = (x, y), 0
            elif c == 'D':
                return last
            else:
                gap += 1
                if gap > FOLGA_TEXTO:
                    return last

    def retangulo(self, x: int, y: int) -> tuple:
        """Caixa (x0, y0, x1, y1) do estande que contém o pixel (x, y)."""
        return (self._estende(x, y, -1, 0)[0], self._estende(x, y, 0, -1)[1],
                self._estende(x, y, 1, 0)[0], self._estende(x, y, 0, 1)[1])

    def fachada(self, x: float, y: float, lado: str):
        """(estande, distância) que o ponto encara na direção da fachada
        cadastrada, ou (None, motivo) — sem estande até ALCANCE_FACHADA px, ou
        área externa antes dele."""
        d = DIRECAO.get(lado.split()[0])
        if d is None:
            return None, 'lado %r' % lado
        x, y = int(round(x)), int(round(y))
        for k in range(ALCANCE_FACHADA + 1):
            c = self.classe(x + d[0] * k, y + d[1] * k)
            if c == 'S':
                return self.retangulo(x + d[0] * k, y + d[1] * k), k
            if c == 'W':
                return None, 'área externa a %d px' % k
        return None, 'sem estande até %d px' % ALCANCE_FACHADA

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


def _dono(nome: str) -> str:
    return unicodedata.normalize('NFKD', nome).encode('ascii', 'ignore').decode().upper().strip()


def conferir_fachadas(root: str = C.PROJECT_ROOT, planta: Planta | None = None,
                      xmin: float = 0.0) -> dict:
    """Cada ponto de aproximação (x >= xmin) encara o estande do PRÓPRIO
    expositor? Determinístico, a partir da planta e da base — sem nomes fixos.

    - 'esquinas': ponto empilhado num cruzamento (a fachada não é sondável
      dali; validado à parte);
    - 'sem_fachada': {ponto: motivo} — nada na direção do lado cadastrado
      (ponto longe da fachada, do lado errado, ou lado incoerente);
    - 'disputados': {caixa: [(ponto, expositor)]} — o mesmo estande encarado
      por pontos de expositores diferentes (um deles está no lugar errado).
    """
    planta = planta or Planta()
    base, _ = carregar(root)
    caminho = os.path.join(root, 'assets', 'base_espacial', 'expositores.csv')
    if not os.path.exists(caminho):
        caminho = os.path.join(C.PROJECT_ROOT, 'assets', 'base_espacial', 'expositores.csv')
    with open(caminho, encoding='utf-8', newline='') as f:
        nomes = {r['id_expositor']: r['nome'] for r in csv.DictReader(f)}
    cruz = {(float(n['x']), float(n['y'])) for n in base.nodes.values() if n['tipo'] == 'CRUZAMENTO'}
    esquinas, sem, encarado = set(), {}, {}
    for nid, n in base.nodes.items():
        if n['tipo'] != 'APROXIMACAO' or not n['lado'] or float(n['x']) < xmin:
            continue
        if (float(n['x']), float(n['y'])) in cruz:
            esquinas.add(nid)
            continue
        caixa, info = planta.fachada(float(n['x']), float(n['y']), n['lado'])
        if caixa is None:
            sem[nid] = info
            continue
        encarado.setdefault(caixa, []).append((nid, nomes.get(n['id_expositor'], n['id_expositor'])))
    disputados = {cx: sorted(v) for cx, v in encarado.items() if len({_dono(e) for _, e in v}) > 1}
    return {'esquinas': esquinas, 'sem_fachada': sem, 'disputados': disputados, 'encarado': encarado}


OPOSTO = {'Norte': 'Sul', 'Sul': 'Norte', 'Leste': 'Oeste', 'Oeste': 'Leste'}
FOLGA_AMBIGUIDADE = 3   # px: diferença abaixo disto é "empate visual"
CORREDOR_LARGO = 30     # px até a própria fachada: acima disto, longe dos dois lados


def conferir_ambiguidade(root: str = C.PROJECT_ROOT, planta: Planta | None = None,
                         xmin: float = 0.0) -> dict:
    """TRIAGEM visual (F5.1B.1): o ponto parece do próprio stand? Mede, na
    planta, a distância até a fachada encarada (direção do `lado`) e até o
    primeiro stand na direção OPOSTA (o vizinho do outro lado do corredor).

    - 'vizinho_mais_perto': o stand do outro lado está mais perto que o
      próprio (o pin parece do vizinho);
    - 'empate_largo': os dois a quase a mesma distância, num corredor largo
      (longe de ambos) — o pin não se associa a nenhum.
    Heurística de triagem, não verdade: a decisão é de revisão humana."""
    planta = planta or Planta()
    base, _ = carregar(root)
    cruz = {(float(n['x']), float(n['y'])) for n in base.nodes.values() if n['tipo'] == 'CRUZAMENTO'}
    out = {'vizinho_mais_perto': {}, 'empate_largo': {}}
    for nid, n in base.nodes.items():
        if n['tipo'] != 'APROXIMACAO' or not n['lado'] or float(n['x']) < xmin:
            continue
        x, y = float(n['x']), float(n['y'])
        if (x, y) in cruz:
            continue  # esquina: sem corredor dos dois lados
        cardinal = n['lado'].split()[0]
        proprio, dp = planta.fachada(x, y, n['lado'])
        if proprio is None or cardinal not in OPOSTO:
            continue
        outro, do = planta.fachada(x, y, OPOSTO[cardinal])
        if outro is None or outro == proprio:
            continue
        if do + FOLGA_AMBIGUIDADE < dp:
            out['vizinho_mais_perto'][nid] = (dp, do)
        elif abs(do - dp) <= FOLGA_AMBIGUIDADE and dp > CORREDOR_LARGO:
            out['empate_largo'][nid] = (dp, do)
    return out


def _angulo(a, b, c) -> float:
    v1, v2 = (b[0] - a[0], b[1] - a[1]), (c[0] - b[0], c[1] - b[1])
    n1, n2 = math.hypot(*v1), math.hypot(*v2)
    if not n1 or not n2:
        return 0.0
    return math.degrees(math.acos(max(-1.0, min(1.0, (v1[0] * v2[0] + v1[1] * v2[1]) / (n1 * n2)))))


def conferir_semantica(root: str = C.PROJECT_ROOT) -> dict:
    """TRIAGEM semântica, só com a base (sem a planta):

    - 'curva_escondida': curva > 45° DENTRO de uma aresta (vértice do traçado).
      Numa CORREDOR o gerador não anuncia (curva na mesma via não é
      instrução); numa ACESSO é o gancho final de chegada ao ponto;
    - 'via_x_direcao': CORREDOR de 'Rua' predominantemente vertical, ou de
      'Avenida' predominantemente horizontal (o nome não descreve o trecho);
    - 'coincidentes_opostos': pontos de expositores diferentes na mesma
      coordenada, com fachadas opostas (convenção da base; vira ambiguidade só
      em corredor largo — ver conferir_ambiguidade)."""
    base, geo = carregar(root)
    curvas, incoerentes, coincid = [], [], {}
    for eid, e in base.edges.items():
        pts = percurso(base, geo, eid)
        for a, b, c in zip(pts, pts[1:], pts[2:]):
            ang = _angulo(a, b, c)
            if ang > 45:
                curvas.append((eid, e['tipo'], e['via'], round(ang), b))
        if e['tipo'] == 'CORREDOR':
            dx = sum(abs(q[0] - p[0]) for p, q in zip(pts, pts[1:]))
            dy = sum(abs(q[1] - p[1]) for p, q in zip(pts, pts[1:]))
            if (e['via'].startswith('Rua') and dy > dx) or (e['via'].startswith('Avenida') and dx > dy):
                incoerentes.append((eid, e['via'], dx, dy))
    for nid, n in base.nodes.items():
        if n['tipo'] == 'APROXIMACAO' and n['lado']:
            coincid.setdefault((n['x'], n['y']), []).append(nid)
    pares = []
    for ids in coincid.values():
        for i in ids:
            for j in ids:
                a, b = base.nodes[i], base.nodes[j]
                if i < j and a['id_expositor'] != b['id_expositor'] and \
                        OPOSTO.get(a['lado'].split()[0]) == b['lado'].split()[0]:
                    pares.append((i, j))
    return {'curva_escondida': curvas, 'via_x_direcao': incoerentes, 'coincidentes_opostos': sorted(pares)}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--detalhe', action='store_true')
    ap.add_argument('--fachadas', action='store_true', help='oráculo de fachada dos pontos de aproximação')
    ap.add_argument('--ambiguidade', action='store_true',
                    help='triagem: ponto visualmente mais perto do stand vizinho que do próprio')
    ap.add_argument('--semantica', action='store_true',
                    help='triagem só com a base: curva escondida, via x direção, coincidentes opostos')
    ap.add_argument('--xmin', type=float, default=0.0, help='só pontos com x >= XMIN (com --fachadas/--ambiguidade)')
    ap.add_argument('--raiz', default=C.PROJECT_ROOT, help=argparse.SUPPRESS)
    args = ap.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):
        if stream.encoding and stream.encoding.lower() != 'utf-8':
            stream.reconfigure(encoding='utf-8')
    if args.semantica:
        s = conferir_semantica(args.raiz)
        print('curvas > 45 graus dentro de uma aresta: %d' % len(s['curva_escondida']))
        for eid, tipo, via, ang, (vx, vy) in s['curva_escondida']:
            print('  %s %s %s: %d graus no vértice (%g, %g)' % (eid, tipo, via, ang, vx, vy))
        print('corredores com via incoerente com a direção: %d' % len(s['via_x_direcao']))
        for eid, via, dx, dy in s['via_x_direcao']:
            print('  %s %s: dx=%g dy=%g' % (eid, via, dx, dy))
        print('pares coincidentes de expositores opostos: %d' % len(s['coincidentes_opostos']))
        return 0
    if not planta_disponivel():
        print('Planta de referência ausente (%s): conferência local indisponível.' % PLANTA, file=sys.stderr)
        return 4
    if args.ambiguidade:
        a = conferir_ambiguidade(args.raiz, xmin=args.xmin)
        for chave, titulo in (('vizinho_mais_perto', 'stand vizinho mais perto que o próprio'),
                              ('empate_largo', 'empate em corredor largo')):
            print('%s: %d' % (titulo, len(a[chave])))
            for nid, (dp, do) in sorted(a[chave].items()):
                print('  %s: própria fachada %d px, oposta %d px' % (nid, dp, do))
        return 0
    if args.fachadas:
        f = conferir_fachadas(args.raiz, xmin=args.xmin)
        print('pontos de esquina (empilhados em cruzamento, não sondados): %d' % len(f['esquinas']))
        print('sem fachada à frente: %d' % len(f['sem_fachada']))
        for nid, motivo in sorted(f['sem_fachada'].items()):
            print('  %s: %s' % (nid, motivo))
        print('estandes encarados por expositores diferentes: %d' % len(f['disputados']))
        for caixa, v in sorted(f['disputados'].items()):
            print('  %s: %s' % (caixa, ', '.join('%s (%s)' % p for p in v)))
        return 0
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
