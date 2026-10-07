"""Gera o manifesto ``lote_f51c1.json`` (Fase 5.1C.1 — topologia crítica) a
partir das DECISÕES PRIMÁRIAS abaixo e da base operacional pós-M2 + M3.2.3B +
F5.1A + F5.1B + F5.1B.1.

    python tool/geometry_campaign/gerar_lote_f51c1.py            # confere
    python tool/geometry_campaign/gerar_lote_f51c1.py --write    # grava o JSON

Escopo fechado (plano F5.1C aprovado; só a subfase .1):

A) Rua 12 entre as Avenidas J e K: o bloco do WC ocupa a largura toda do
   quarteirão. A Rua 12 termina em J e recomeça em K; a E0068 sai. Os contornos
   físicos (Rua 13 e Rua 11 entre J e K) já existem na base.
B) Rua 16 entre P e Q / cabeça da Avenida Q / JMD: a Rua 16 termina na face
   oeste do JMD; o "Rua 16 x Avenida Q" (2594, 291) fica fora da parede
   diagonal. O nó falso sai; a cabeça da Avenida Q vira nó de circulação (só
   com a avenida, não selecionável) dentro do piso; o acesso da JMD pela
   Avenida Q vai para a face leste do próprio JMD.
C) CLINK IMPORT: a E1270 ligava o ponto da Avenida R (entre a Rua 13 e a Rua
   12) à Rua 14 x R, pulando a Rua 13 x R. Passa a ligar aos dois cruzamentos
   do próprio trecho.

Só lê os CSVs; não lê a planta. As medidas (``EVIDENCIAS``) são conferidas na
imagem local por ``test_campaign_f51c1.py`` (``ContraAPlanta``).
"""
from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import campaign as C  # noqa: E402

SAIDA = os.path.join(HERE, 'lote_f51c1.json')
F51B1 = os.path.join(HERE, 'lote_f51b1.json')

# ---------------------------------------------------------------------------
# Medidas da planta
# ---------------------------------------------------------------------------
AV_Q = 2594                 # eixo da Avenida Q
JMD = (2505, 34, 2533, 295)  # preenchimento do JMD (coluna estreita sob a parede diagonal)
JMD_FACE_LESTE = JMD[2]     # 2533: depois dela, borda (2534) e piso do triângulo (2535-)
DIST_FACHADA = 7            # folga até a própria fachada, a mesma da F5.1B.1 (2735 - 2728)
# Cabeça da Avenida Q: em x 2594 o piso começa em y 302 (parede diagonal). O nó
# fica no primeiro y do eixo com folga de 14 px até a parede (piso até x 2608
# em y 320), para a linha não ser desenhada sobre a parede.
CABECA_Q_Y = 320
# Acesso da JMD pela Avenida Q: ponto a 7 px da face leste, na metade inferior
# da face alcançável pelo triângulo de piso (y 247-295); em y 285 o triângulo
# tem piso de x 2535 a 2576 para o gancho. O gancho sobe pelo x 2560 (piso de
# y 268 para baixo) até a altura da cabeça e segue para leste até ela.
PA0780_XY = (JMD_FACE_LESTE + DIST_FACHADA, 285)
GANCHO_X = 2560

NO_FALSO = 'X|Rua 16|Avenida Q'
CABECA = 'X|Avenida Q|Fim norte'
CABECA_LINHA = {'id': CABECA, 'tipo': 'CRUZAMENTO', 'rotulo': 'Avenida Q — fim norte (parede diagonal)',
                'x': str(AV_Q), 'y': str(CABECA_Q_Y), 'rua': '', 'avenida': 'Avenida Q', 'id_expositor': '',
                'lado': '', 'modelo_wc': '', 'zona': 'FEIRA'}

REMOVIDAS = {
    'E0068': 'Rua 12 J->K: o bloco do WC ocupa a largura toda do quarteirão (x 1532-1615, y 736-911). Em '
             'y 797 o piso existe a oeste de J (até x 1531) e a leste de K (desde x 1616), não entre eles. A '
             'Rua 12 termina em J e recomeça em K; os contornos físicos são a Rua 13 (E0236) e a Rua 11 '
             '(E0198), já existentes.',
    'E0139': 'Rua 16 P->"Q": em y 291 o JMD ocupa x 2505-2533 e, depois do triângulo, a parede começa em '
             'x 2584. A Rua 16 termina na face oeste do JMD; não chega à Avenida Q.',
    'E0464': 'Acesso GRUPO MB (Rua 16) -> falso "Rua 16 x Q": atravessaria o JMD. O ponto fica ligado só à '
             'Rua 16 x P (E0463), no fim da Rua 16.',
    'E1503': 'Acesso PLASDURAN (Rua 16) -> falso "Rua 16 x Q": idem E0464; fica a E1504 (Rua 16 x P).',
    'E1850': 'Acesso JMD (Rua 16) -> falso "Rua 16 x Q": idem; fica a E1849 (Rua 16 x P), chegando à face '
             'oeste do JMD.',
    'E0022': 'Avenida Q Rua 15 -> falso "Rua 16 x Q" (2594, 291, fora da parede): vira E2137, até o fim '
             'norte da Avenida Q dentro do piso (y 320).',
    'E0467': 'Acesso GRUPO MB (Avenida Q) -> falso nó: religado ao fim norte da Avenida Q (E2138). O ponto '
             'não se move.',
    'E1847': 'Acesso JMD (Avenida Q) -> falso nó: o ponto (2594, 352) ficava em frente à GRUPO MB; vai à '
             'face leste do JMD e se liga ao fim norte da Avenida Q (E2139).',
    'E1848': 'Acesso JMD (Avenida Q) -> Rua 15 x Q: com o ponto além do fim norte da avenida, a ligação '
             'direta passaria pelo fim da avenida sem ligar a ele.',
    'E2066': 'Acesso WC007 -> falso nó: religado ao fim norte da Avenida Q (E2140), mesmo percurso vertical.',
    'E2067': 'Acesso WC008 -> falso nó: religado ao fim norte da Avenida Q (E2141), mesmo percurso vertical.',
    'E1270': 'Acesso CLINK IMPORT (Avenida R, entre a Rua 13 e a Rua 12) -> Rua 14 x R: passava por cima '
             'da Rua 13 x R sem se ligar a ele. Vira E2135 (Rua 13 x R) + E2136 (Rua 12 x R).',
}
ADICIONADAS = {
    'E2135': {'origem': 'P|PA0490', 'destino': 'X|Rua 13|Avenida R', 'tipo': 'ACESSO', 'via': 'Avenida R',
              'geometria': [], 'formato': '189.5',
              'justificativa': 'CLINK IMPORT (Avenida R, y 740.5) até o cruzamento norte do próprio trecho.'},
    'E2136': {'origem': 'P|PA0490', 'destino': 'X|Rua 12|Avenida R', 'tipo': 'ACESSO', 'via': 'Avenida R',
              'geometria': [], 'formato': '189.5',
              'justificativa': 'CLINK IMPORT (Avenida R, y 740.5) até o cruzamento sul do próprio trecho.'},
    'E2137': {'origem': 'X|Rua 15|Avenida Q', 'destino': CABECA, 'tipo': 'CORREDOR', 'via': 'Avenida Q',
              'geometria': [], 'formato': '122',
              'justificativa': 'Avenida Q da Rua 15 até o fim norte dela, sob a parede diagonal (substitui '
                               'E0022).'},
    'E2138': {'origem': 'P|PA0088', 'destino': CABECA, 'tipo': 'ACESSO', 'via': 'Avenida Q', 'geometria': [],
              'formato': '61.0',
              'justificativa': 'GRUPO MB (Avenida Q, y 352): o cruzamento norte do trecho passa a ser o fim '
                               'da avenida (substitui E0467). O ponto não se move.'},
    'E2139': {'origem': 'P|PA0780', 'destino': CABECA, 'tipo': 'ACESSO', 'via': 'Avenida Q',
              'geometria': [[GANCHO_X, PA0780_XY[1]], [GANCHO_X, CABECA_Q_Y]], 'formato': '61.0',
              'justificativa': 'JMD pela Avenida Q: do fim norte da avenida, pelo triângulo de piso sob a '
                               'parede, até a face leste do JMD. Ponto sem saída (substitui E1847/E1848).'},
    'E2140': {'origem': 'W|WC007', 'destino': CABECA, 'tipo': 'ACESSO_WC', 'via': 'Avenida Q', 'geometria': [],
              'formato': '120',
              'justificativa': 'WC007 religado ao fim norte da Avenida Q (substitui E2066); mesmo percurso '
                               'vertical, o WC não muda.'},
    'E2141': {'origem': 'W|WC008', 'destino': CABECA, 'tipo': 'ACESSO_WC', 'via': 'Avenida Q', 'geometria': [],
              'formato': '120',
              'justificativa': 'WC008 religado ao fim norte da Avenida Q (substitui E2067).'},
}

# Lado cadastrado: o modelo só afirma esquerda/direita para fachada PARALELA à
# via; fachada perpendicular (stand à frente de quem chega) dá frase neutra.
LADOS = {
    'P|PA0780': ('Leste (voltado para a Avenida Q)',
                 'O ponto passa à face leste do JMD (x 2533), que dá para o triângulo de piso no fim da '
                 'Avenida Q. "Oeste" descrevia a fachada da GRUPO MB, em frente ao ponto antigo.'),
}
# PA0781 (JMD pela Rua 16) fica como está: chega 17 px a oeste da face oeste do
# JMD, no fim da Rua 16, sem atravessar o stand. O texto atual ("à sua
# esquerda") não é claramente falso — o JMD sobe para o norte a partir dali —;
# rever o lado fica para a subfase de pontos (.3/.4).

DESEMPILHADOS = {
    'P|PA0088': (['P|PA0780'], 'GRUPO MB (Avenida Q, y 352): fica, em frente à própria fachada; o ponto da '
                               'JMD vai à face leste do JMD.'),
}

EVIDENCIAS = {
    'planta': 'assets/reference/PLANTA-ABCASA-2026.png (local, fora do git); medidas por corrida de pixels.',
    'investigacao': 'Auditoria visual global e teste no Android (2026-10-06): Rua 12 x J -> Rua 12 x K '
                    'atravessando o WC, confirmado. Plano F5.1C aprovado; esta é só a subfase .1.',
    'rua12_jk': 'Coluna x 1573: RESIMETAL 695-734, WC 736-911 (branco), Rua 11 913-947; Rua 13 670-694. '
                'Linha y 797: piso até 1531, WC 1532-1615, piso desde 1616. Linhas y 681 e y 930: piso '
                'contínuo de J a K.',
    'rua16_jmd': 'Linha y 291: piso 2470-2503, JMD 2505-2533, piso 2535-2583, área externa desde 2584. '
                 'Coluna x 2594: área externa até 301, piso desde 302. Sob o JMD (y 295) e o quarteirão '
                 'PLASDURAN/GRUPO MB (y 304) há fresta de 8 px — espaçamento entre contornos, não corredor '
                 '(as ruas têm 35-50 px).',
    'triangulo_q': 'Face leste do JMD alcançável de y 247 a 295 pelo triângulo sob a parede; em y 285 piso de '
                   'x 2535 a 2576; coluna x 2558 piso desde y 268; linha y 320 piso de 2544 a 2608.',
    'clink': 'PA0490 em (2728, 740.5), entre Rua 13 x R (681) e Rua 12 x R (797); CLINK IMPORT ocupa '
             'y 575-877 a leste da Avenida R.',
    'fora_do_escopo': 'Não tocados: Rua 1, Rua 7, Rua 9, Food Truck Park, ruas fantasmas, Rua 6 N-O, NIX '
                      'HOUSE e demais pontos das subfases .2/.3/.4.',
}


# ---------------------------------------------------------------------------
def _fmt(previous: str, value: float) -> str:
    return C.fmt_like(previous, value)


def _geo_atual(base) -> dict:
    out = {}
    for line in base.geometry.decode('utf-8').splitlines()[1:]:
        eid, _, x, y = line.split(',')
        out.setdefault(eid, []).append([int(float(x)) if float(x).is_integer() else float(x),
                                        int(float(y)) if float(y).is_integer() else float(y)])
    return out


def gerar(root: str = C.PROJECT_ROOT) -> dict:
    """Manifesto a partir da baseline do lote (saída da F5.1B.1). Se em [root]
    houver campanha acima dela aplicada, a baseline é reconstruída em memória
    pelo revert puro da ferramenta (nada é escrito)."""
    f51b1 = C.load_manifest(F51B1)
    base = C.reverter_ate(C.parse(C.read_files(root)), f51b1['saida']['sha256'])
    refs = C._referencias(base)
    assert NO_FALSO in base.nodes and CABECA not in base.nodes

    # Único nó com mudança: PA0780 (posição + lado).
    pos = {'P|PA0780': PA0780_XY}
    nos = []
    for nid, (x, y) in sorted(pos.items()):
        row = base.nodes[nid]
        assert row['tipo'] == 'APROXIMACAO' and row['id_expositor'] == 'EXP324', nid  # JMD IMPORTS
        x_new, y_new = _fmt(row['x'], x), _fmt(row['y'], y)
        fora = {'id', 'y', 'lado'} | ({'x'} if x_new != row['x'] else set())
        entry = {'id': nid, 'identidade': {k: row[k] for k in C.NOS_COLS if k not in fora}}
        if x_new != row['x']:
            entry.update({'x_antes': row['x'], 'x_depois': x_new})
        assert refs[nid]['lado'] == row['lado'], nid
        entry.update({'lado_antes': row['lado'], 'lado_depois': LADOS[nid][0]})
        j = ('JMD IMPORTS (Avenida Q): estava em (2594, 352), em frente à GRUPO MB (quarteirão x 2395-2543); '
             'vai a 7 px da face leste do JMD (x 2533), no triângulo de piso sob a parede diagonal. '
             + LADOS[nid][1])
        entry.update({'y_antes': row['y'], 'y_depois': y_new, 'justificativa': j})
        nos.append(entry)

    moves = {n['id'] for n in nos}
    xy = {k: (float(v['x']), float(v['y'])) for k, v in base.nodes.items()}
    new_xy = dict(xy)
    for nid, p in pos.items():
        new_xy[nid] = (float(p[0]), float(p[1]))
    new_xy[CABECA] = (float(CABECA_LINHA['x']), float(CABECA_LINHA['y']))

    achadas = {}
    for pid, p in xy.items():
        if pid in moves:
            continue
        co = sorted(m for m in moves if xy[m] == p and new_xy[m] != p)
        if co:
            achadas[pid] = co
    if achadas != {k: sorted(v[0]) for k, v in DESEMPILHADOS.items()}:
        raise SystemExit('Coincidências desfeitas %s != declaradas %s' % (
            achadas, {k: sorted(v[0]) for k, v in DESEMPILHADOS.items()}))

    geo = _geo_atual(base)
    falsas = {eid for eid, e in base.edges.items() if NO_FALSO in (e['origem'], e['destino'])}
    assert falsas <= set(REMOVIDAS), sorted(falsas - set(REMOVIDAS))
    assert {eid for eid, e in base.edges.items() if 'P|PA0780' in (e['origem'], e['destino'])} <= set(REMOVIDAS)
    assert base.edges['E0068']['origem'] == 'X|Rua 12|Avenida J' and base.edges['E0068']['destino'] == 'X|Rua 12|Avenida K'
    assert base.edges['E1270']['origem'] == 'P|PA0490' and base.edges['E1270']['destino'] == 'X|Rua 14|Avenida R'

    removidas = [{'id': eid, 'linha': dict(base.edges[eid]), 'geometria': geo.get(eid, []), 'justificativa': j}
                 for eid, j in sorted(REMOVIDAS.items())]

    adicionadas = []
    for eid, d in sorted(ADICIONADAS.items()):
        pts = [new_xy[d['origem']]] + [tuple(map(float, p)) for p in d['geometria']] + [new_xy[d['destino']]]
        if not C.orthogonal(pts):
            raise SystemExit('aresta adicionada %s ficaria diagonal: %s' % (eid, pts))
        linha = {'id': eid, 'origem': d['origem'], 'destino': d['destino'], 'peso': C.fmt_like(d['formato'], C.l1(pts)),
                 'tipo': d['tipo'], 'via': d['via'], 'sentido': 'bidirecional'}
        adicionadas.append({'id': eid, 'linha': linha, 'geometria': d['geometria'],
                            'justificativa': d['justificativa']})
    assert not set(ADICIONADAS) & set(base.edges)

    incident = sorted(eid for eid, e in base.edges.items()
                      if (e['origem'] in moves or e['destino'] in moves) and eid not in REMOVIDAS)
    sem_alteracao, arestas = [], []
    for eid in incident:
        e = base.edges[eid]
        assert eid not in geo, eid
        pts = [new_xy[e['origem']], new_xy[e['destino']]]
        assert C.orthogonal(pts) and round(C.l1(pts), 1) == float(e['peso']), eid
        sem_alteracao.append({'id': eid, 'identidade': {k: e[k] for k in C.EDGE_IDENTITY}, 'peso': e['peso']})

    herdada = [{'id': eid, 'identidade': {k: base.edges[eid][k] for k in C.EDGE_IDENTITY}, 'geometria': g}
               for eid, g in sorted(geo.items()) if eid not in REMOVIDAS]

    man = {
        'campanha': 'F5.1C.1',
        'versao': 1,
        'descricao': ('Fase 5.1C.1 — topologia crítica: a Rua 12 não atravessa o WC entre J e K (E0068 sai); a '
                      'Rua 16 termina na face oeste do JMD e o falso cruzamento Rua 16 x Avenida Q (fora da '
                      'parede) sai, com o fim norte da Avenida Q como nó de circulação dentro do piso; a JMD é '
                      'alcançada pela própria face leste; o acesso da CLINK IMPORT respeita a Rua 13 x R. '
                      'Campanha encadeada: parte da saída da F5.1B.1.'),
        'convencao_coordenadas': f51b1['convencao_coordenadas'],
        'regra_peso': f51b1['regra_peso'],
        'baseline': {
            'descricao': 'Base operacional pós-M2 + M3.2.3B + F5.1A + F5.1B + F5.1B.1 (saída do lote_f51b1.json).',
            'campanha_anterior': 'F5.1B.1',
            'sha256': dict(f51b1['saida']['sha256']),
        },
        'saida': {'sha256': {}},
        'nos': nos,
        'arestas': arestas,
        'arestas_incidentes_sem_alteracao': sem_alteracao,
        'geometria_herdada': herdada,
        'arestas_removidas': removidas,
        'arestas_adicionadas': adicionadas,
        'desempilhados': [{'parado': k, 'movidos': sorted(v[0]), 'justificativa': v[1]}
                          for k, v in sorted(DESEMPILHADOS.items())],
        'arestas_empilhadas': [],
        'nos_removidos': [{'id': NO_FALSO, 'linha': dict(base.nodes[NO_FALSO]),
                           'justificativa': 'Cruzamento inexistente: a Rua 16 termina na face oeste do JMD e o '
                                            'ponto (2594, 291) fica fora da parede diagonal (piso em x 2594 '
                                            'só desde y 302). Era oferecido como origem/destino.'}],
        'nos_adicionados': [
            {'id': CABECA, 'linha': CABECA_LINHA,
             'justificativa': 'Fim norte da Avenida Q, dentro do piso sob a parede diagonal: nó de circulação '
                              '(só com a avenida, sem rua) — não é oferecido como cruzamento nem nomeado nas '
                              'instruções. Recebe a Avenida Q, os acessos GRUPO MB e JMD pela avenida e os WCs '
                              'externos WC007/WC008.'},
        ],
        'referencias_alteradas': [{'id': k, 'lado_antes': refs[k]['lado'], 'lado_depois': v[0],
                                   'justificativa': v[1]} for k, v in sorted(LADOS.items())],
        'protegidos': {
            'nos': {k: base.nodes[k] for k in sorted(f51b1['protegidos']['nos'])},
            'arestas': {k: base.edges[k] for k in sorted(f51b1['protegidos']['arestas'])},
        },
        'contagens': {
            'cruzamentos': sum(base.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moves),
            'pontos_aproximacao': sum(base.nodes[n]['tipo'] == 'APROXIMACAO' for n in moves),
            'arestas_incidentes': len(incident),
            'pesos_alterados': len(arestas),
            'pesos_corredor': 0,
            'pesos_acesso': 0,
            'arestas_com_geometria': sum(1 for a in adicionadas if a['geometria']),
            'arestas_removidas': len(removidas),
            'arestas_adicionadas': len(adicionadas),
            'deslocamentos_x': sum('x_depois' in n for n in nos),
            'nos_adicionados': 1,
            'nos_removidos': 1,
            'lados_alterados': len(LADOS),
        },
        'evidencias': {**EVIDENCIAS, 'jmd': list(JMD), 'cabeca_avenida_q': [AV_Q, CABECA_Q_Y],
                       'pa0780': list(PA0780_XY)},
    }
    man['saida']['sha256'] = {rel: 'pendente' for rel in C.ALL_FILES}
    out = C.parse(C.build(man, base, 'apply'))
    C.check_schema(out)
    man['saida']['sha256'] = out.hashes_of(C.ALL_FILES)
    C.validate_manifest(man)
    C.check_protection_chain(man)
    C.derive(man, base)
    return man


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--write', action='store_true')
    args = ap.parse_args(argv)
    man = gerar()
    text = json.dumps(man, ensure_ascii=False, indent=1) + '\n'
    if args.write:
        with open(SAIDA, 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)
        print('gravado', SAIDA)
    else:
        same = os.path.exists(SAIDA) and open(SAIDA, encoding='utf-8').read() == text
        print('manifesto gerado %s o arquivo atual' % ('IGUAL a' if same else 'DIFERENTE de'))
    print(json.dumps(man['contagens'], sort_keys=True))
    return 0


if __name__ == '__main__':
    sys.exit(main())
