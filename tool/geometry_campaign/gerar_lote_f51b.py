"""Gera o manifesto ``lote_f51b.json`` (Fase 5.1B — Ala Leste: Ruas 8, 7 e 4
entre as Avenidas O e R, e a passagem da Rua 15 entre as Avenidas Q e R) a
partir das DECISÕES PRIMÁRIAS abaixo e da base operacional pós-M2 + M3.2.3B +
F5.1A.

    python tool/geometry_campaign/gerar_lote_f51b.py            # confere
    python tool/geometry_campaign/gerar_lote_f51b.py --write    # grava o JSON

Só lê os CSVs; não lê a planta. As decisões vêm da auditoria da Ala Leste e
da microauditoria da Rua 15 (medidas na planta oficial, ``EVIDENCIAS``) e das
validações humanas (ZEIN, INTERPONTE, passagem NIX/CLEAN). A conferência local
contra a imagem é o ``validar_planta.py``.

Tudo o que é derivado — arestas incidentes, pesos L1, contagens, hashes — é
recalculado aqui e, de novo, pelo ``campaign.py`` (``derive``).
"""
from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import campaign as C  # noqa: E402

SAIDA = os.path.join(HERE, 'lote_f51b.json')
F51A = os.path.join(HERE, 'lote_f51a.json')

# ---------------------------------------------------------------------------
# Decisões primárias
# ---------------------------------------------------------------------------
RUA8_LESTE = 1727    # faixa livre y 1700-1755 nas colunas O-P, P-Q e Q-R
RUA7_LESTE = 1880    # faixa livre y 1870-1903; mesmo nível do trecho N-O da M3.2.3B
RUA4_LESTE = 2321    # faixa livre y 2299/2300-2342
QUADRA_8_7 = 1803.5  # ponto médio da quadra entre a Rua 8 e a Rua 7 corrigidas
RUA15_R = 540        # nível em que a passagem NIX/CLEAN encontra a Avenida R

AVENIDAS = 'OPQR'
CRUZAMENTOS = {}
for _a in AVENIDAS:
    CRUZAMENTOS['X|Rua 8|Avenida %s' % _a] = ('1665', RUA8_LESTE)
    CRUZAMENTOS['X|Rua 7|Avenida %s' % _a] = ('1826', RUA7_LESTE)
    CRUZAMENTOS['X|Rua 4|Avenida %s' % _a] = ('2380', RUA4_LESTE)
CRUZAMENTOS['X|Rua 15|Avenida R'] = ('413', RUA15_R)
# Fronteiras que NÃO se movem: X|Rua 8|Avenida N (1665, nível do salão
# principal) e X|Rua 7|Avenida N (1869, consolidado pela M3.2.3B).

PONTOS = {
    # Rua 8, Avenidas O-R, e o trecho N-O (nível leste: faixa 1712-1791)
    'Rua 8': (RUA8_LESTE, '1665', ['PA0012', 'PA0071', 'PA0318', 'PA0336', 'PA0491', 'PA0569', 'PA0616',
                                   'PA0750', 'PA0783', 'PA0817', 'PA0838', 'PA0203', 'PA0215']),
    'Rua 7': (RUA7_LESTE, '1826', ['PA0066', 'PA0103', 'PA0247', 'PA0323', 'PA0342', 'PA0449', 'PA0492',
                                   'PA0605', 'PA0613', 'PA0761', 'PA0810', 'PA0839', 'PA0841']),
    'Rua 4': (RUA4_LESTE, '2380', ['PA0063', 'PA0187', 'PA0378', 'PA0534', 'PA0610', 'PA0621',
                                   'PA0309', 'PA0205', 'PA0206', 'PA0778', 'PA0779']),
}
WC = {'W|WC026': ('1826.0', RUA7_LESTE)}
PONTOS_QUADRA = ['PA0013', 'PA0072', 'PA0104', 'PA0217', 'PA0324', 'PA0337', 'PA0450', 'PA0493',
                 'PA0617', 'PA0784', 'PA0811', 'PA0840', 'PA0842']

PROTEGIDOS_MOVIDOS = {
    'P|PA0309': 'Retido (IMPORIENTE, M2/REVIEW): acompanha geometricamente a Rua 4 por decisão '
                'humana; classificação e retenção inalteradas (5.1C).',
    'P|PA0205': 'ZEIN (Rua 4): acompanha a Rua 4 por decisão humana; acesso válido pela Rua 4.',
    'P|PA0206': 'ZEIN (esquina Rua 4 x Avenida Q, cadastrado no cruzamento): acompanha o cruzamento; '
                'o acesso pela Avenida Q é físico e válido (validação humana) e é preservado.',
    'P|PA0778': 'INTERPONTE (Rua 4): acompanha a Rua 4 por decisão humana; acesso válido pela Rua 4.',
    'P|PA0779': 'INTERPONTE (esquina Rua 4 x Avenida R, cadastrado no cruzamento): acompanha o '
                'cruzamento; o acesso direto pela Avenida R é físico e válido (validação humana) e '
                'é preservado.',
}

DEGRAU_N = [[2135, RUA8_LESTE]]
VAO = [[2681, 413], [2681, RUA15_R]]
TRACADOS = {
    'E0091': (DEGRAU_N, 'Rua 8 N->O: o cruzamento N fica no nível do salão principal (1665); o '
                        'percurso desce pela Avenida N até a Rua 8 leste (y %d) e segue até O.' % RUA8_LESTE),
    'E0697': (DEGRAU_N, 'Acesso PA0203 (Y 888) -> N: pela Rua 8 leste até a Avenida N e sobe por ela.'),
    'E0721': (DEGRAU_N, 'Acesso PA0215 (ALUMÍNIO) -> N: pela Rua 8 leste até a Avenida N e sobe por ela.'),
    'E0054': (VAO, 'Rua 15 Q->R: segue a Rua 15 até o vão entre NIX HOUSE e CLEAN TECH (x 2681), desce '
                   'por ele e chega à Avenida R no nível da Rua 14 (y %d). Passagem confirmada pelo '
                   'usuário; a reta atravessava CLEAN TECH.' % RUA15_R),
    'E0802': (VAO, 'Acesso PA0255 -> Rua 15 x R: mesmo percurso do E0054 (pela Rua 15 até o vão, desce '
                   'por ele até a Avenida R).'),
}

ALTERADAS = {
    'E0163': ([[2135, 1880], [2276, 1880]], [[2135, 1880]],
              'Rua 7 N->O: o cruzamento O passa ao nível 1880; basta o degrau de 11 na Avenida N.'),
    'E0724': ([[2276, 1880]], [],
              'Acesso PA0216 -> O: o cruzamento O passa a (2276, 1880), o próprio canto do traçado — '
              'reta horizontal.'),
    'E1858': ([[2276, 1880]], [],
              'Acesso PA0785 -> O: mesmo caso do E0724.'),
}

PESO_MANTIDO = {
    'E0703': 'ZEIN: PA0206 cadastrado no cruzamento Rua 4 x Q (peso 1, comprimento 0); os dois se '
             'movem juntos, peso mantido (como o PORTAO na F5.1A).',
    'E0704': 'ZEIN: idem E0703 (via Avenida Q).',
    'E1845': 'INTERPONTE: PA0779 cadastrado no cruzamento Rua 4 x R (peso 1, comprimento 0); os dois '
             'se movem juntos, peso mantido.',
    'E1846': 'INTERPONTE: idem E1845 (via Avenida R).',
}

EVIDENCIAS = {
    'planta': 'assets/reference/PLANTA-ABCASA-2026.png (2918x3040, mesmo referencial do MapFrame; '
              'local, fora do git). Pixel de estande: cor saturada ou escura não cinza.',
    'rua8_leste': 'Faixa horizontal livre y 1700-1755 em O-P, P-Q e Q-R (N-O: 1712-1791); base 1665, '
                  'na fileira de estandes. Rótulo "Rua 8" em y ~1736.',
    'rua7_leste': 'Faixa livre y 1870-1903 em N-O, O-P, P-Q e Q-R. Eixo 1880: dentro da faixa e no '
                  'mesmo nível do trecho N-O da M3.2.3B (E0163, PA0216, PA0785).',
    'rua4_leste': 'Faixa livre y 2299/2300-2342; base 2380 cortava DOLCE HOME, IMPORIENTE, ZEIN e '
                  'INTERPONTE. Rótulo "Rua 4" em y ~2320.',
    'avenidas': 'Colunas livres: N 2122-2155, O 2261-2290, P 2361-2394, Q 2570-2603, R 2699-2734 — '
                'eixos da base dentro das faixas; nenhuma avenida se move.',
    'rua15_q_r': 'NIX HOUSE x 2604-2671; vão livre x 2672-2691 (y 350-530); CLEAN TECH x 2692-2721, '
                 'y 347-530; Rua 14 piso y 531-573. O cruzamento antigo (2728, 413) ficava fora da '
                 'parede do pavilhão. Percurso Q -> (2681, 413) -> (2681, 540) -> (2728, 540) sem '
                 'pixel de estande nem área externa.',
    'validacoes_humanas': 'ZEIN: estande de esquina, acesso pela Rua 4 e pela Avenida Q. INTERPONTE: '
                          'acesso pela Rua 4 e direto pela Avenida R. Passagem Rua 15 Q-R pelo vão '
                          'NIX/CLEAN confirmada.',
    'cruzamentos_proximos': 'X|Rua 15|Avenida R (2728, 540) e X|Rua 14|Avenida R (2728, 551) ficam '
                            'distintos (11 unidades): identidade e topologia preservadas.',
}


# ---------------------------------------------------------------------------
def gerar(root: str = C.PROJECT_ROOT) -> dict:
    """Manifesto a partir da baseline do lote (saída da F5.1A). Se em [root] o
    lote (ou um acima dele) já estiver aplicado, a baseline é reconstruída em
    memória pelo revert puro da ferramenta (nada é escrito)."""
    f51a = C.load_manifest(F51A)
    base = C.parse(C.read_files(root))
    if C._core(base.hashes) != f51a['saida']['sha256']:
        # Este lote (e os de cima, como a F5.1B.1) aplicados: reverte em memória.
        base = C.reverter_ate(base, f51a['saida']['sha256'])
    if C._core(base.hashes) != f51a['saida']['sha256']:
        raise SystemExit('A baseline não é a saída da F5.1A — o lote 5.1B parte dela.')

    moves, just = {}, {}
    for nid, (antes, depois) in CRUZAMENTOS.items():
        assert base.nodes[nid]['y'] == antes and base.nodes[nid]['tipo'] == 'CRUZAMENTO', nid
        moves[nid] = depois
        if nid == 'X|Rua 15|Avenida R':
            just[nid] = ('Cruzamento Rua 15 x Avenida R: em (2728, 413) ficava fora da parede do '
                         'pavilhão; a passagem confirmada (vão NIX/CLEAN) encontra a Avenida R em y '
                         '%d. Continua distinto de Rua 14 x Avenida R (y 551).' % RUA15_R)
        else:
            rua = base.nodes[nid]['rua']
            just[nid] = ('Cruzamento da %s na Ala Leste: a planta tem o corredor da %s em outra faixa '
                         '(ver evidencias); a base usava o y do salão principal (%s).' % (rua, rua, antes))
    for rua, (depois, antes, ids) in PONTOS.items():
        for p in ids:
            nid = 'P|' + p
            row = base.nodes[nid]
            assert row['y'] == antes and row['tipo'] == 'APROXIMACAO', nid
            assert float(row['x']) > 2135, nid
            moves[nid] = depois
            just[nid] = PROTEGIDOS_MOVIDOS.get(nid, (
                'Ponto de aproximação na própria %s da Ala Leste: acompanha o eixo corrigido; x, '
                'lado, expositor e classificação inalterados.' % rua))
    for nid, (antes, depois) in WC.items():
        assert base.nodes[nid]['y'] == antes and base.nodes[nid]['tipo'] == 'POI_WC', nid
        moves[nid] = depois
        just[nid] = 'WC da Rua 7 além da Avenida R: acompanha a Rua 7 leste (faixa livre 1831-1903).'
    for p in PONTOS_QUADRA:
        nid = 'P|' + p
        row = base.nodes[nid]
        assert row['y'] == '1745.5' and row['avenida'] in ['Avenida %s' % a for a in AVENIDAS], nid
        moves[nid] = QUADRA_8_7
        just[nid] = ('Ponto de avenida da quadra Rua 8-Rua 7 (regra do ponto médio): com a Rua 8 em %d e '
                     'a Rua 7 em %d, o ponto médio passa de 1745,5 (dentro do corredor real da Rua 8) '
                     'para %s.' % (RUA8_LESTE, RUA7_LESTE, C.fmt_coord(QUADRA_8_7)))

    nos = [{'id': n, 'identidade': {k: base.nodes[n][k] for k in C.NOS_COLS if k not in ('id', 'y')},
            'y_antes': base.nodes[n]['y'],
            # Mesmo estilo numérico do valor anterior ('1826.0' -> '1880.0', '1665' -> '1727').
            'y_depois': C.fmt_like(base.nodes[n]['y'], moves[n]), 'justificativa': just[n]}
           for n in sorted(moves)]

    xy = {k: (float(v['x']), float(v['y'])) for k, v in base.nodes.items()}
    new_xy = dict(xy)
    for nid, y in moves.items():
        new_xy[nid] = (xy[nid][0], float(y))

    geo_atual = {}
    for line in base.geometry.decode('utf-8').splitlines()[1:]:
        eid, _, x, y = line.split(',')
        geo_atual.setdefault(eid, []).append([int(float(x)) if float(x).is_integer() else float(x),
                                              int(float(y)) if float(y).is_integer() else float(y)])
    for eid, (antes, _, _) in ALTERADAS.items():
        assert geo_atual[eid] == antes, (eid, geo_atual[eid])

    incident = sorted(eid for eid, e in base.edges.items()
                      if e['origem'] in moves or e['destino'] in moves or eid in TRACADOS or eid in ALTERADAS)
    arestas, sem_alteracao, mantidas = [], [], []
    for eid in incident:
        e = base.edges[eid]
        ident = {k: e[k] for k in C.EDGE_IDENTITY}
        if eid in PESO_MANTIDO:
            mantidas.append({'id': eid, 'identidade': ident, 'peso': e['peso'], 'justificativa': PESO_MANTIDO[eid]})
            continue
        if eid in ALTERADAS:
            mids = ALTERADAS[eid][1]
        else:
            mids = TRACADOS.get(eid, (None, None))[0] or []
        pts = [new_xy[e['origem']]] + [tuple(map(float, p)) for p in mids] + [new_xy[e['destino']]]
        if not C.orthogonal(pts):
            raise SystemExit('aresta %s ficaria diagonal: %s' % (eid, pts))
        new = round(C.l1(pts), 1)
        if new == float(e['peso']):
            sem_alteracao.append({'id': eid, 'identidade': ident, 'peso': e['peso']})
            continue
        if eid in TRACADOS:
            j = '%s L1 %s.' % (TRACADOS[eid][1], C.fmt_like(e['peso'], new))
        elif eid in ALTERADAS:
            j = '%s L1 %s.' % (ALTERADAS[eid][2], C.fmt_like(e['peso'], new))
        else:
            j = ('Incidente a nó movido pela Fase 5.1B, sem traçado (percurso reto e ortogonal); peso = '
                 'L1 entre as pontas: %s.' % C.fmt_like(e['peso'], new))
        arestas.append({'id': eid, 'identidade': ident, 'peso_antes': e['peso'],
                        'peso_depois': C.fmt_like(e['peso'], new), 'geometria': mids, 'justificativa': j})

    alteradas = [{'id': eid, 'identidade': {k: base.edges[eid][k] for k in C.EDGE_IDENTITY},
                  'antes': antes, 'depois': depois, 'justificativa': j}
                 for eid, (antes, depois, j) in sorted(ALTERADAS.items())]
    herdada = [{'id': eid, 'identidade': {k: base.edges[eid][k] for k in C.EDGE_IDENTITY}, 'geometria': g}
               for eid, g in sorted(geo_atual.items()) if eid not in ALTERADAS]

    # Protegidos: os da F5.1A continuam protegidos, exceto os que este lote
    # move — e esses precisam estar autorizados em PROTEGIDOS_MOVIDOS (decisão
    # humana), um a um. Qualquer diferença entre os protegidos movidos e os
    # autorizados aborta: nada sai da proteção por simples subtração.
    herdados = set(f51a['protegidos']['nos'])
    movidos_protegidos = herdados & set(moves)
    if movidos_protegidos != set(PROTEGIDOS_MOVIDOS):
        raise SystemExit('Protegidos movidos %s != autorizados %s' % (
            sorted(movidos_protegidos), sorted(PROTEGIDOS_MOVIDOS)))
    for nid in sorted(PROTEGIDOS_MOVIDOS):
        assert f51a['protegidos']['nos'][nid] == base.nodes[nid], nid
    tocadas = set(incident)
    prot_nos = sorted(herdados - movidos_protegidos)
    prot_arestas = sorted(eid for eid in set(f51a['protegidos']['arestas']) if eid not in tocadas)

    changed_types = [base.edges[a['id']]['tipo'] for a in arestas]
    man = {
        'campanha': 'F5.1B',
        'versao': 1,
        'descricao': ('Fase 5.1B — correção espacial da Ala Leste: Rua 8 (y %d), Rua 7 (y %d) e Rua 4 '
                      '(y %d) entre as Avenidas O e R passam ao eixo do corredor real da planta; os '
                      'cruzamentos da Avenida N ficam na fronteira (degraus ortogonais pela Avenida N); '
                      'os 13 pontos de avenida da quadra Rua 8-Rua 7 vão ao novo ponto médio; a Rua 15 '
                      'Q-R passa pelo vão NIX/CLEAN e o cruzamento Rua 15 x Avenida R vai a (2728, %d). '
                      'Campanha encadeada: parte da saída da F5.1A, mantém e altera explicitamente o '
                      'traçado herdado.' % (RUA8_LESTE, RUA7_LESTE, RUA4_LESTE, RUA15_R)),
        'convencao_coordenadas': f51a['convencao_coordenadas'],
        'regra_peso': f51a['regra_peso'],
        'baseline': {
            'descricao': 'Base operacional pós-M2 + M3.2.3B + F5.1A (saída do lote_f51a.json).',
            'campanha_anterior': 'F5.1A',
            'sha256': dict(f51a['saida']['sha256']),
        },
        'saida': {'sha256': {}},
        'nos': nos,
        'arestas': arestas,
        'arestas_incidentes_sem_alteracao': sem_alteracao,
        'arestas_incidentes_peso_mantido': mantidas,
        'geometria_herdada': herdada,
        'geometria_herdada_alterada': alteradas,
        'protegidos_movidos': [{'id': k, 'y_antes': base.nodes[k]['y'],
                                'y_depois': C.fmt_like(base.nodes[k]['y'], moves[k]), 'justificativa': v}
                               for k, v in sorted(PROTEGIDOS_MOVIDOS.items())],
        'protegidos': {
            'nos': {k: base.nodes[k] for k in prot_nos},
            'arestas': {k: base.edges[k] for k in prot_arestas},
        },
        'contagens': {
            'pois': sum(base.nodes[n]['tipo'] in ('POI', 'POI_WC') for n in moves),
            'cruzamentos': sum(base.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moves),
            'pontos_aproximacao': sum(base.nodes[n]['tipo'] == 'APROXIMACAO' for n in moves),
            'arestas_incidentes': len(incident),
            'pesos_alterados': len(arestas),
            'pesos_corredor': changed_types.count('CORREDOR'),
            'pesos_acesso': changed_types.count('ACESSO'),
            'arestas_com_geometria': sum(1 for a in arestas if a['geometria'] and a['id'] not in ALTERADAS),
            'geometrias_redefinidas': sum(1 for a in alteradas if a['depois']),
            'geometrias_removidas': sum(1 for a in alteradas if not a['depois']),
        },
        'evidencias': EVIDENCIAS,
    }
    man['saida']['sha256'] = {rel: 'pendente' for rel in C.FILES}
    out = C.parse(C.build(man, base, 'apply'))
    man['saida']['sha256'] = out.hashes_of(C.FILES)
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
