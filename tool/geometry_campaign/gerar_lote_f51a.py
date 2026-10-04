"""Gera o manifesto ``lote_f51a.json`` (Fase 5.1A — Anexo Oeste, Ruas 4 e 5
entre as Avenidas C e F) a partir das DECISÕES PRIMÁRIAS abaixo e da base
operacional atual (pós-M2 + M3.2.3B).

    python tool/geometry_campaign/gerar_lote_f51a.py            # confere
    python tool/geometry_campaign/gerar_lote_f51a.py --write    # grava o JSON

Só lê os CSVs; não lê a planta. As decisões (novos eixos e traçados) vêm da
medição feita na planta oficial, registrada em ``EVIDENCIAS``; a conferência
local contra a imagem é o ``validar_planta.py``.

Tudo o que é derivado — arestas incidentes, pesos L1, contagens, hashes de
saída — é recalculado aqui e, de novo e de forma independente, pelo
``campaign.py`` (``derive``) a cada status/validate/apply/revert.
"""
from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import campaign as C  # noqa: E402

SAIDA = os.path.join(HERE, 'lote_f51a.json')
M323B = os.path.join(HERE, 'lote_m323b.json')

# ---------------------------------------------------------------------------
# Decisões primárias
# ---------------------------------------------------------------------------
RUA5_ANEXO = 2230   # banda livre y 2218-2242 nas faixas C-D, D-E e E-F
RUA4_ANEXO = 2434   # banda livre y 2418-2451 (centro 2434,5; inteiro: os pesos
                    # de CORREDOR da base são inteiros)

CRUZAMENTOS = {
    'X|Rua 5|Avenida C': RUA5_ANEXO,
    'X|Rua 5|Avenida D': RUA5_ANEXO,
    'X|Rua 5|Avenida E': RUA5_ANEXO,
    'X|Rua 4|Avenida C': RUA4_ANEXO,
    'X|Rua 4|Avenida D': RUA4_ANEXO,
    'X|Rua 4|Avenida E': RUA4_ANEXO,
    'X|Rua 4|Avenida F': RUA4_ANEXO,
}
# X|Rua 5|Avenida F NÃO se move: é a fronteira com a Rua 5 do salão
# principal (faixa F-G livre em y 2153-2177; a base tem 2160).

PONTOS_RUA5 = ['P|PA0346', 'P|PA0348', 'P|PA0142', 'P|PA0562', 'P|PA0688', 'P|PA0440',
               'P|PA0769', 'P|PA0178', 'P|PA0468', 'P|PA0190', 'P|PA0588']
PONTOS_RUA4 = ['P|PA0437', 'P|PA0830', 'P|PA0089', 'P|PA0107', 'P|PA0328', 'P|PA0168',
               'P|PA0795', 'P|PA0353', 'P|PA0884', 'P|PA0058', 'P|PA0245']
CONTROLES = {'C|CTR003': RUA4_ANEXO}

DEGRAU_F = [[800, RUA5_ANEXO]]   # chega à Avenida F pela Rua 5 do anexo e sobe por ela
TRACADOS = {
    'E0267': (DEGRAU_F, 'Rua 5 E->F: segue a Rua 5 do anexo (y %d) até a Avenida F e sobe por '
                        'ela até o cruzamento F, que fica no nível do salão principal (y 2160, '
                        'não movido).' % RUA5_ANEXO),
    'E0647': (DEGRAU_F, 'Acesso PA0178 (TODOLIVRO) -> F: mesmo percurso do E0267.'),
    'E1226': (DEGRAU_F, 'Acesso PA0468 (B-MAX) -> F: mesmo percurso do E0267.'),
    'E0672': (DEGRAU_F, 'Acesso PA0190 (USARE) -> F: mesmo percurso do E0267.'),
    'E1466': (DEGRAU_F, 'Acesso PA0588 (MINAS DE PRESENTES) -> F: mesmo percurso do E0267.'),
    'E0921': ([[800, 2380]], 'Acesso PA0315 (fora do escopo, não movido) -> F: o trecho em y 2380 '
                             'fica como estava; o cruzamento F desce para a Rua 4 do anexo pela '
                             'Avenida F. Sem o traçado a aresta ficaria diagonal.'),
}

# Incidentes cujo peso já não seguia a regra L1 na baseline: o peso é mantido
# (corrigir pesos fora da regra está fora da Fase 5.1A).
PESO_MANTIDO = {
    'E2059': 'PORTAO do Controle de acesso Sudoeste: CTR003 e o cruzamento se movem juntos; '
             'percurso de comprimento zero, peso 1 da baseline mantido.',
    'E2117': 'Acesso do POI028 (peso 1, fora da regra L1 já na baseline): peso mantido; a '
             'correção dos pesos de POI está fora da Fase 5.1A.',
    'E2118': 'Acesso do POI028 (peso 1, fora da regra L1 já na baseline): peso mantido; a '
             'correção dos pesos de POI está fora da Fase 5.1A.',
}

JUST_CRUZ = ('Cruzamento da {rua} no Anexo Oeste. Na planta oficial o corredor da {rua} entre as '
             'Avenidas C e F ocupa a faixa y {banda} (medida nas três faixas C-D, D-E e E-F); a '
             'base o tinha na reta y {antes} do salão principal, que passa por dentro dos blocos '
             'de estandes do anexo.')
JUST_PONTO = ('Ponto de aproximação na própria {rua} (campo rua), entre as Avenidas C e F: '
              'acompanha o eixo corrigido da via; x, lado e expositor inalterados.')
JUST_CTR = ('Controle de acesso Sudoeste, cadastrado na mesma coordenada do cruzamento Rua 4 x '
            'Avenida F (aresta PORTAO de comprimento zero): acompanha o cruzamento para manter a '
            'relação existente. Nenhuma passagem nova é decidida aqui.')

EVIDENCIAS = {
    'planta': 'assets/reference/PLANTA-ABCASA-2026.png (2918x3040, mesmo referencial do '
              'MapFrame; local, fora do git). Pixel de estande: cor saturada (max-min > 40) ou '
              'escura não cinza.',
    'rua5_anexo': 'Faixa horizontal livre y 2218-2242 (centro 2230) nas faixas C-D (x 387-510), '
                  'D-E (510-649) e E-F (649-800). Base: 2160, dentro do bloco y 2140-2215.',
    'rua4_anexo': 'Faixa horizontal livre y 2418-2451 (centro 2434,5) nas mesmas faixas. Base: '
                  '2380, dentro do bloco y 2323-2416.',
    'rua6_rua3_conferidas': 'Rua 6 (2016-2061, base 2041) e Rua 3 (2539-2564, base 2552) já '
                            'coincidem com a planta: não fazem parte do lote.',
    'rua5_salao_principal': 'Faixa F-G (x 800-1030) livre em y 2153-2177: a Rua 5 do salão '
                            'principal continua no nível 2160. A transição entre as grades é a '
                            'Avenida F.',
    'avenidas': 'Colunas livres entre y 2041 e 2552: Av. C x 340-403 (eixo 387), D 496-525 (510), '
                'E 639-664 (649), F 787-816 (800). Nenhuma avenida se move.',
}


# ---------------------------------------------------------------------------
def gerar(root: str = C.PROJECT_ROOT) -> dict:
    """Manifesto a partir da baseline do lote (saída da M3.2.3B). Se em [root]
    o lote já estiver aplicado, a baseline é reconstruída em memória pelo
    revert puro da ferramenta (nada é escrito)."""
    base = C.parse(C.read_files(root))
    m323b = C.load_manifest(M323B)
    if base.hashes != m323b['saida']['sha256'] and os.path.exists(SAIDA):
        atual = C.load_manifest(SAIDA)
        if C.classify(atual, base) == C.APLICADO:
            base = C.parse(C.build(atual, base, 'revert'))
    if base.hashes != m323b['saida']['sha256']:
        raise SystemExit('A baseline não é a saída da M3.2.3B — o lote 5.1A parte dela.')

    moves = dict(CRUZAMENTOS)
    for pid in PONTOS_RUA5:
        moves[pid] = RUA5_ANEXO
    for pid in PONTOS_RUA4:
        moves[pid] = RUA4_ANEXO
    moves.update(CONTROLES)

    def node_entry(nid):
        row = base.nodes[nid]
        if row['tipo'] == 'CRUZAMENTO':
            rua = row['rua']
            banda = '2218-2242' if rua == 'Rua 5' else '2418-2451'
            just = JUST_CRUZ.format(rua=rua, banda=banda, antes=row['y'])
        elif row['tipo'] == 'APROXIMACAO':
            assert row['rua'] in ('Rua 4', 'Rua 5') and 387 < float(row['x']) < 800, nid
            just = JUST_PONTO.format(rua=row['rua'])
        else:
            just = JUST_CTR
        y_depois = C.fmt_coord(moves[nid])
        return {'id': nid, 'identidade': {k: row[k] for k in C.NOS_COLS if k not in ('id', 'y')},
                'y_antes': row['y'], 'y_depois': y_depois, 'justificativa': just}

    nos = [node_entry(n) for n in sorted(moves)]

    xy = {k: (float(v['x']), float(v['y'])) for k, v in base.nodes.items()}
    new_xy = dict(xy)
    for nid, y in moves.items():
        new_xy[nid] = (xy[nid][0], float(y))

    incident = sorted(eid for eid, e in base.edges.items()
                      if e['origem'] in moves or e['destino'] in moves or eid in TRACADOS)
    arestas, sem_alteracao, mantidas = [], [], []
    for eid in incident:
        e = base.edges[eid]
        ident = {k: e[k] for k in C.EDGE_IDENTITY}
        if eid in PESO_MANTIDO:
            mantidas.append({'id': eid, 'identidade': ident, 'peso': e['peso'],
                             'justificativa': PESO_MANTIDO[eid]})
            continue
        mids = TRACADOS.get(eid, (None, None))[0] or []
        pts = [new_xy[e['origem']]] + [tuple(map(float, p)) for p in mids] + [new_xy[e['destino']]]
        if not C.orthogonal(pts):
            raise SystemExit('aresta %s ficaria diagonal: %s' % (eid, pts))
        new = round(C.l1(pts), 1)
        if new == float(e['peso']):
            sem_alteracao.append({'id': eid, 'identidade': ident, 'peso': e['peso']})
            continue
        if eid in TRACADOS:
            just = '%s L1 %s.' % (TRACADOS[eid][1], C.fmt_like(e['peso'], new))
        else:
            just = ('Incidente a nó movido pela Fase 5.1A, sem traçado (percurso reto e ortogonal); '
                    'peso = L1 entre as pontas: %s.' % C.fmt_like(e['peso'], new))
        arestas.append({'id': eid, 'identidade': ident, 'peso_antes': e['peso'],
                        'peso_depois': C.fmt_like(e['peso'], new), 'geometria': mids,
                        'justificativa': just})

    herdada = []
    for rec in m323b['arestas']:
        if rec['geometria']:
            herdada.append({'id': rec['id'], 'identidade': rec['identidade'], 'geometria': rec['geometria']})

    protegidos_nos = sorted(set(m323b['protegidos']['nos']) |
                            {'P|PA0666', 'P|PA0786', 'P|PA0315'})
    protegidos_arestas = sorted(set(m323b['protegidos']['arestas']) | {'E1621', 'E1859', 'E0350'})

    changed_types = [base.edges[a['id']]['tipo'] for a in arestas]
    man = {
        'campanha': 'F5.1A',
        'versao': 1,
        'descricao': ('Fase 5.1A — correção espacial do Anexo Oeste: Rua 4 e Rua 5 entre as Avenidas '
                      'C e F passam ao eixo do corredor real da planta (Rua 5: y 2230; Rua 4: y 2434). '
                      '7 cruzamentos, 22 pontos de aproximação e o Controle de acesso Sudoeste '
                      '(coincidente com Rua 4 x Avenida F); a Rua 5 do anexo sobe pela Avenida F até '
                      'o cruzamento F, que fica no nível do salão principal. Pesos das arestas '
                      'incidentes = L1 do percurso físico. Campanha encadeada: parte da saída da '
                      'M3.2.3B e mantém o traçado dela.'),
        'convencao_coordenadas': m323b['convencao_coordenadas'],
        'regra_peso': ('Só para as arestas desta campanha: peso = soma L1 dos segmentos origem -> '
                       'pontos do traçado -> destino, arredondada a 0,1, no formato do valor anterior. '
                       'Incidentes que já estavam fora da regra L1 na baseline mantêm o peso '
                       '(arestas_incidentes_peso_mantido). Peso é custo geométrico relativo, não metro '
                       '(CLAUDE.md §7.1).'),
        'baseline': {
            'descricao': 'Base operacional pós-M2 + M3.2.3B (saída do lote_m323b.json).',
            'campanha_anterior': 'M3.2.3B',
            'sha256': dict(m323b['saida']['sha256']),
        },
        'saida': {'sha256': {}},
        'nos': nos,
        'arestas': arestas,
        'arestas_incidentes_sem_alteracao': sem_alteracao,
        'arestas_incidentes_peso_mantido': mantidas,
        'geometria_herdada': herdada,
        'protegidos': {
            'nos': {k: base.nodes[k] for k in protegidos_nos},
            'arestas': {k: base.edges[k] for k in protegidos_arestas},
        },
        'contagens': {
            'controles': sum(base.nodes[n]['tipo'] == 'CONTROLE' for n in moves),
            'cruzamentos': sum(base.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moves),
            'pontos_aproximacao': sum(base.nodes[n]['tipo'] == 'APROXIMACAO' for n in moves),
            'arestas_incidentes': len(incident),
            'pesos_alterados': len(arestas),
            'pesos_corredor': changed_types.count('CORREDOR'),
            'pesos_acesso': changed_types.count('ACESSO'),
            'arestas_com_geometria': sum(1 for a in arestas if a['geometria']),
        },
        'evidencias': EVIDENCIAS,
    }
    # Hashes de saída: o próprio build da ferramenta, em memória.
    man['saida']['sha256'] = {rel: 'pendente' for rel in C.FILES}
    out = C.parse(C.build(man, base, 'apply'))
    man['saida']['sha256'] = out.hashes
    C.validate_manifest(man)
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
