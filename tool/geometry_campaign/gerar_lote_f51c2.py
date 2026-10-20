"""Gera o manifesto ``lote_f51c2.json`` (Fase 5.1C.2 — eixos do Anexo Oeste:
Rua 1 D-F, Rua 7 A-F e Rua 9 do anexo, D até a Avenida G) a partir das
DECISÕES PRIMÁRIAS abaixo e da base operacional (saída da F5.1C.1).

    python tool/geometry_campaign/gerar_lote_f51c2.py            # confere
    python tool/geometry_campaign/gerar_lote_f51c2.py --write    # grava o JSON

Só lê os CSVs; não lê a planta. As decisões (eixos e degraus) vêm da medição
na planta oficial, registrada em ``EVIDENCIAS``; a conferência local contra a
imagem está em ``test_campaign_f51c2.py`` (ContraAPlanta) e no
``validar_planta.py``.

Escopo fechado: só os três eixos e o que coincide com eles. Pontos em trecho
errado, ruas fantasmas, fachadas e pontos médios ficam para a F5.1C.3/.4.
"""
from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import campaign as C  # noqa: E402

SAIDA = os.path.join(HERE, 'lote_f51c2.json')
F51C1 = os.path.join(HERE, 'lote_f51c1.json')

# ---------------------------------------------------------------------------
# Decisões primárias (medidas na planta; ver EVIDENCIAS)
# ---------------------------------------------------------------------------
RUA1 = 2795   # piso y 2783-2807 entre as Avenidas D e F
RUA7 = 1808   # piso y 1792-1825 entre as Avenidas A e F (centro 1808,5)
RUA9 = 1380   # piso y 1357-1403 no anexo; abertura da parede do pavilhão y 1362-1398

# y antes de cada nó movido, conferido na base (pré-condição).
EIXOS = {
    'Rua 1': (2820, RUA1, ['X|Rua 1|Avenida D', 'X|Rua 1|Avenida E', 'X|Rua 1|Avenida F'],
              ['P|PA0287', 'P|PA0704', 'P|PA0747', 'P|PA0872'], []),
    'Rua 7': (1826, RUA7, ['X|Rua 7|Avenida A', 'X|Rua 7|Avenida B', 'X|Rua 7|Avenida C', 'X|Rua 7|Avenida D',
                           'X|Rua 7|Avenida E', 'X|Rua 7|Avenida F'],
              ['P|PA0395', 'P|PA0706', 'P|PA0486', 'P|PA0021', 'P|PA0698', 'P|PA0068', 'P|PA0426', 'P|PA0200',
               'P|PA0788', 'P|PA0524', 'P|PA0763', 'P|PA0078'],
              ['I|POI031']),
    'Rua 9': (1411, RUA9, ['X|Rua 9|Avenida D', 'X|Rua 9|Avenida E'], ['P|PA0794'], ['I|POI009', 'I|POI010']),
}
# Fronteiras que NÃO se movem (pré-condição: continuam no nível do pavilhão).
FRONTEIRAS = {'X|Rua 7|Avenida G': 1826, 'X|Rua 9|Avenida G': 1411}

DEGRAU_F7 = [[800, 1826]]   # Rua 7 do anexo (1808) -> nível F-G (1826), pela Avenida F
DEGRAU_G9 = [[1030, RUA9]]  # Rua 9 do anexo (1380) -> pavilhão (1411), pela Avenida G
TRACADOS = {
    'E0155': (DEGRAU_F7, 'Rua 7 F->G: segue a Rua 7 do anexo (y %d) até a Avenida F e desce por ela ao nível '
                         'F-G (y 1826), onde fica o cruzamento G (não movido: fronteira com o pavilhão).' % RUA7),
    'E0656': (DEGRAU_F7, 'Acesso PA0182 (TREES & CO, trecho F-G, não movido) -> F: o trecho em y 1826 fica; '
                         'sobe pela Avenida F até o cruzamento F. Sem o traçado ficaria diagonal.'),
    'E0893': (DEGRAU_F7, 'Acesso PA0301 (GS INTERNACIONAL, trecho F-G, não movido) -> F: mesmo percurso do E0656.'),
    'E1983': (DEGRAU_F7, 'Acesso PA0849 (SILVER FESTAS, trecho F-G, não movido) -> F: mesmo percurso do E0656.'),
    'E0024': (DEGRAU_G9, 'Rua 9 E->G: segue a Rua 9 do anexo (y %d), passa pela abertura da parede oeste do '
                         'pavilhão (x 870, y 1362-1398) e pelo vão entre os WCs (y 1370-1416), e desce pela '
                         'Avenida G até o cruzamento G (y 1411, não movido).' % RUA9),
    'E1874': (DEGRAU_G9, 'Acesso PA0794 (LUNNE IMPORT, Rua 9 do anexo) -> G: mesmo percurso do E0024.'),
}

# Incidentes fora da regra L1 já na baseline (acessos de POI com peso 1): peso
# mantido; o percurso continua ortogonal (a ferramenta confere).
PESO_MANTIDO = {
    'E2103': 'Acesso do POI009 (ABCASA TALKS), coincidente com Rua 9 x Avenida E: os dois se movem juntos; peso 1 '
             'da baseline mantido.',
    'E2104': 'Acesso do POI009 (ABCASA TALKS): idem E2103.',
    'E2105': 'Acesso do POI010 (CASA CLUBE), coincidente com Rua 9 x Avenida E: peso 1 da baseline mantido.',
    'E2106': 'Acesso do POI010 (CASA CLUBE): idem E2105.',
    'E2125': 'Acesso do POI030 (ENTREGA, parado, x 510) -> Rua 1 x Avenida D: segue vertical pela Avenida D; '
             'peso 1 da baseline mantido (correção de pesos de POI fora da F5.1C.2).',
    'E2126': 'Acesso do POI031 (POSTO), coincidente com Rua 7 x Avenida A: peso 1 da baseline mantido.',
    'E2127': 'Acesso do POI031 (POSTO): idem E2126.',
}

# Decisão humana 2 (aprovada): a E2122 (CORREIOS -> Rua 1 x D) já era diagonal e
# fora da regra L1 (peso 123); não pode acompanhar o eixo como está. Sai e
# entra a E2142, ortogonal pela Avenida C, com peso L1.
E2122_LINHA = {'id': 'E2122', 'origem': 'I|POI029', 'destino': 'X|Rua 1|Avenida D', 'peso': '123',
               'tipo': 'ACESSO_POI', 'via': 'Rua 1', 'sentido': 'bidirecional'}
E2142_GEO = [[387, RUA1]]

# Decisão humana 1 (aprovada): a proteção da E1866 (LILY DESIGN, PA0790 -> Rua 9
# x Avenida E) é SUSPENSA só nesta campanha, só para o recálculo de peso (207,5
# -> 238,5): identidade, pontas e traçado ficam. A ferramenta devolve a proteção
# às campanhas seguintes com o snapshot depois (protecao_suspensa), e daí em
# diante alterá-la exige nova autorização explícita. PA0790 continua protegido e
# parado; a entrada fantasma é da F5.1C.3.
PROTECAO_LIBERADA = {'E1866'}
JUST_SUSPENSAO = ('Decisão humana pontual (F5.1C.2): só o peso muda (207,5 -> 238,5, L1) porque o cruzamento Rua 9 '
                  'x Avenida E sobe com o eixo; identidade, pontas e PA0790 ficam. A proteção volta nas campanhas '
                  'seguintes com este snapshot depois.')

JUST_CRUZ = ('Cruzamento da {rua} no Anexo Oeste. Na planta oficial o piso da {rua} ocupa a faixa y {banda}; '
             'a base o tinha em y {antes}, {onde}.')
ONDE = {
    'Rua 1': 'dentro do Restaurante Oficial / Sala VIP (o cruzamento E ficava dentro da Sala VIP)',
    'Rua 7': 'sobre a borda dos stands da fileira sul (Norte a 1 px do stand, Sul a 37 px)',
    'Rua 9': 'dentro do bloco do Food Truck Park / Casa Clube; a E0024 atravessava a parede do pavilhão',
}
BANDA = {'Rua 1': '2783-2807', 'Rua 7': '1792-1825', 'Rua 9': '1357-1403'}
JUST_PONTO = ('Ponto de aproximação na própria {rua} (campo rua), sobre o eixo: acompanha o eixo corrigido; x, lado '
              'e expositor inalterados. Problemas de trecho/ponto médio deste ponto, se houver, são da F5.1C.3/.4.')
JUST_POI = ('POI cadastrado na mesma coordenada do cruzamento {cruz} (acesso de peso 1): acompanha o cruzamento '
            'para manter a relação existente. A posição do POI em si é da F5.1C.3/.4.')
POI_CRUZ = {'I|POI031': 'Rua 7 x Avenida A', 'I|POI009': 'Rua 9 x Avenida E', 'I|POI010': 'Rua 9 x Avenida E'}

EVIDENCIAS = {
    'planta': 'assets/reference/PLANTA-ABCASA-2026.png (2918x3040; local, fora do git). Piso: cinza (236,237,239) '
              'no pavilhão, (227,228,228) na área externa; branco: blocos sem stand; lilás (119,97,120): stands do '
              'anexo.',
    'rua1': 'Faixa livre y 2783-2807 (bordas escuras 2781-2782 e 2809) em x 560-760; em y 2820 só branco do '
            'Restaurante Oficial / Sala VIP. Colunas das Avenidas D e F livres de 2750 a 2850.',
    'rua7': 'Faixa livre y 1792-1825 (borda dos stands do norte em 1790, do sul em 1826-1827) de x 180 a 780. '
            'F-G (x 820-1020): área aberta y 1780-1846, y 1826 dentro dela; G-H já em 1869 (E0156).',
    'rua9': 'Anexo (x 300-860): faixa livre y 1357-1403 entre o Food Truck Park (sul, x 280-663, y 1406-1571), a '
            'Casa Clube e os blocos do norte. Parede oeste do pavilhão (x 870-872) aberta só em y 1362-1398; vão '
            'entre os WCs (x 887-921) y 1370-1416; Avenida G (x 950-1030) livre em 1353-1429. Pavilhão (x >= 1060): '
            'faixa 1392-1429, centro 1410,5 — a Rua 9 do pavilhão fica em 1411.',
    'food_truck_park': 'Passagem Rua 9 <-> interior <-> Avenida D (E0186, x 510) confirmada fisicamente pelo '
                       'usuário. A faixa de piso da Avenida D (x 498-532, y 1574-1635) liga o bloco à parede '
                       'norte do pavilhão, que a planta desenha contínua em y 1636-1638 (ambiguidade gráfica; vale '
                       'a confirmação física). Nenhum outro lado tem piso: abaixo do bloco, fora da faixa, é branco.',
    'nao_movidos': 'Rua 7 x G e Rua 9 x G (fronteira com o pavilhão), Rua 7 F-G, Rua 9 a leste de G, Ruas 2-6 e '
                   'Avenidas A-F (desvio <= 4,5 px, sem travessia de stand).',
    'e2142': 'Coluna x 387 livre de y 2740 a 2807; y 2795 livre de x 380 a 520 (só o texto "Rua 1").',
}


def _expect(cond, msg):
    if not cond:
        raise SystemExit('pré-condição: ' + msg)


def _geo_atual(base) -> dict:
    out = {}
    for line in base.geometry.decode('utf-8').splitlines()[1:]:
        eid, _, x, y = line.split(',')
        out.setdefault(eid, []).append([int(float(x)) if float(x).is_integer() else float(x),
                                        int(float(y)) if float(y).is_integer() else float(y)])
    return out


def gerar(root: str = C.PROJECT_ROOT) -> dict:
    """Manifesto a partir da baseline do lote (saída da F5.1C.1). Se em [root]
    houver campanha acima dela aplicada, a baseline é reconstruída em memória
    pelo revert puro da ferramenta (nada é escrito)."""
    f51c1 = C.load_manifest(F51C1)
    base = C.reverter_ate(C.parse(C.read_files(root)), f51c1['saida']['sha256'])
    _expect(base.hashes_of(C.ALL_FILES) == f51c1['saida']['sha256'], 'a baseline não é a saída da F5.1C.1')

    # --- pré-condições: cada entidade confere com a base real ----------------
    moves, nos = {}, []
    for rua, (antes, depois, cruz, pontos, pois) in EIXOS.items():
        for nid in cruz:
            row = base.nodes[nid]
            _expect(row['tipo'] == 'CRUZAMENTO' and row['rua'] == rua and float(row['y']) == antes, nid)
            moves[nid] = depois
        for nid in pontos:
            row = base.nodes[nid]
            _expect(row['tipo'] == 'APROXIMACAO' and row['rua'] == rua and float(row['y']) == antes, nid)
            moves[nid] = depois
        for nid in pois:
            row = base.nodes[nid]
            _expect(row['tipo'] == 'POI' and float(row['y']) == antes, nid)
            moves[nid] = depois
    for nid, y in FRONTEIRAS.items():
        _expect(float(base.nodes[nid]['y']) == y, 'fronteira %s' % nid)
    _expect(base.edges.get('E2122') == E2122_LINHA, 'E2122 difere da linha esperada')
    _expect('E2142' not in base.edges and max(base.edges) == 'E2141', 'próximo id de aresta não é E2142')
    e0186 = base.edges['E0186']
    _expect((e0186['origem'], e0186['destino'], e0186['peso'], e0186['via']) ==
            ('X|Rua 7|Avenida D', 'X|Rua 9|Avenida D', '415', 'Avenida D'), 'E0186 (Food Truck Park)')
    _expect(set(PROTECAO_LIBERADA) <= set(f51c1['protegidos']['arestas']), 'E1866 não está protegida')

    def justificativa(nid):
        row = base.nodes[nid]
        rua = next(r for r, v in EIXOS.items() if nid in v[2] + v[3] + v[4])
        if row['tipo'] == 'CRUZAMENTO':
            return JUST_CRUZ.format(rua=rua, banda=BANDA[rua], antes=row['y'], onde=ONDE[rua])
        if row['tipo'] == 'APROXIMACAO':
            return JUST_PONTO.format(rua=rua)
        return JUST_POI.format(cruz=POI_CRUZ[nid])

    for nid in sorted(moves):
        row = base.nodes[nid]
        nos.append({'id': nid, 'identidade': {k: row[k] for k in C.NOS_COLS if k not in ('id', 'y')},
                    'y_antes': row['y'], 'y_depois': C.fmt_like(row['y'], moves[nid]),
                    'justificativa': justificativa(nid)})

    xy = {k: (float(v['x']), float(v['y'])) for k, v in base.nodes.items()}
    new_xy = dict(xy)
    for nid, y in moves.items():
        new_xy[nid] = (xy[nid][0], float(y))

    # Coincidências: todo nó parado que coincidia com um movido precisa se
    # mover junto (nenhum desempilhamento nesta campanha).
    for pid, p in xy.items():
        if pid not in moves:
            _expect(not any(xy[m] == p for m in moves), '%s coincide com nó movido e ficaria para trás' % pid)

    geo = _geo_atual(base)
    removidas = [{'id': 'E2122', 'linha': dict(base.edges['E2122']), 'geometria': geo.get('E2122', []),
                  'justificativa': 'CORREIOS (POI029) -> Rua 1 x Avenida D: diagonal e fora da regra L1 já na '
                                   'baseline (peso 123); não acompanha o eixo. Substituída pela E2142 (decisão '
                                   'humana aprovada).'}]
    pts = [new_xy['I|POI029']] + [tuple(map(float, p)) for p in E2142_GEO] + [new_xy['X|Rua 1|Avenida D']]
    _expect(C.orthogonal(pts), 'E2142 diagonal')
    linha = {'id': 'E2142', 'origem': 'I|POI029', 'destino': 'X|Rua 1|Avenida D',
             'peso': C.fmt_like(E2122_LINHA['peso'], C.l1(pts)), 'tipo': 'ACESSO_POI', 'via': 'Rua 1',
             'sentido': 'bidirecional'}
    adicionadas = [{'id': 'E2142', 'linha': linha, 'geometria': E2142_GEO,
                    'justificativa': 'CORREIOS (POI029, parado em (387, 2775)) -> Rua 1 x Avenida D: desce pela '
                                     'Avenida C até a Rua 1 corrigida (y %d) e segue por ela; ortogonal, peso = L1 '
                                     '(%s). Substitui a E2122 (decisão humana aprovada).' % (RUA1, linha['peso'])}]
    removed = {'E2122'}

    incident = sorted(eid for eid, e in base.edges.items()
                      if (e['origem'] in moves or e['destino'] in moves or eid in TRACADOS) and eid not in removed)
    arestas, sem_alteracao, mantidas = [], [], []
    for eid in incident:
        e = base.edges[eid]
        _expect(eid not in geo, 'aresta %s tem traçado herdado' % eid)
        ident = {k: e[k] for k in C.EDGE_IDENTITY}
        if eid in PESO_MANTIDO:
            _expect(round(C.l1([xy[e['origem']], xy[e['destino']]]), 1) != float(e['peso']), eid)
            mantidas.append({'id': eid, 'identidade': ident, 'peso': e['peso'], 'justificativa': PESO_MANTIDO[eid]})
            continue
        mids = TRACADOS.get(eid, (None, None))[0] or []
        p = [new_xy[e['origem']]] + [tuple(map(float, q)) for q in mids] + [new_xy[e['destino']]]
        _expect(C.orthogonal(p), 'aresta %s ficaria diagonal: %s' % (eid, p))
        new = round(C.l1(p), 1)
        if new == float(e['peso']):
            _expect(not mids, eid)
            sem_alteracao.append({'id': eid, 'identidade': ident, 'peso': e['peso']})
            continue
        if eid in TRACADOS:
            j = '%s L1 %s.' % (TRACADOS[eid][1], C.fmt_like(e['peso'], new))
        elif eid in PROTECAO_LIBERADA:
            j = ('LILY DESIGN (PA0790, protegido, NÃO movido) -> Rua 9 x Avenida E: só o peso é recalculado (L1 '
                 '%s) porque o cruzamento sobe com o eixo; a proteção fica suspensa só nesta campanha '
                 '(protecao_suspensa, decisão humana aprovada) e volta nas seguintes. A entrada fantasma pela '
                 'Avenida E, através do Food Truck Park, é da F5.1C.3.' % C.fmt_like(e['peso'], new))
        else:
            j = ('Incidente a nó movido pela F5.1C.2, sem traçado (percurso reto e ortogonal); peso = L1 entre as '
                 'pontas: %s.' % C.fmt_like(e['peso'], new))
        arestas.append({'id': eid, 'identidade': ident, 'peso_antes': e['peso'],
                        'peso_depois': C.fmt_like(e['peso'], new), 'geometria': mids, 'justificativa': j})
    _expect(set(TRACADOS) <= {a['id'] for a in arestas}, 'traçado sem aresta alterada')
    _expect({a['id']: a['peso_depois'] for a in arestas}['E0186'] == '428', 'E0186 precisa ir a 428')
    _expect({a['id']: a['peso_depois'] for a in arestas}['E1866'] == '238.5', 'E1866 precisa ir a 238,5')

    herdada = [{'id': eid, 'identidade': {k: base.edges[eid][k] for k in C.EDGE_IDENTITY}, 'geometria': g}
               for eid, g in sorted(geo.items())]

    tratadas = removed | {a['id'] for a in arestas} | {a['id'] for a in sem_alteracao} | {a['id'] for a in mantidas}
    _expect(set(f51c1['protegidos']['arestas']) & tratadas == PROTECAO_LIBERADA, 'proteção tocada além da E1866')
    _expect(not set(f51c1['protegidos']['nos']) & set(moves), 'nó protegido movido')

    tipos = [base.edges[a['id']]['tipo'] for a in arestas]
    man = {
        'campanha': 'F5.1C.2',
        'versao': 1,
        'descricao': ('Fase 5.1C.2 — eixos do Anexo Oeste: Rua 1 D-F (y 2820 -> %d), Rua 7 A-F (1826 -> %d) e Rua 9 '
                      'do anexo, D até a Avenida G (1411 -> %d), no centro do piso real da planta. A Rua 7 volta ao '
                      'nível F-G pela Avenida F; a Rua 9 entra no pavilhão pela abertura da parede e desce ao nível '
                      'dele pela Avenida G. A passagem do Food Truck Park (E0186) é preservada. CORREIOS: E2122 -> '
                      'E2142. Campanha encadeada: parte da saída da F5.1C.1.' % (RUA1, RUA7, RUA9)),
        'convencao_coordenadas': f51c1['convencao_coordenadas'],
        'regra_peso': f51c1['regra_peso'],
        'baseline': {
            'descricao': 'Base operacional pós-M2 + M3.2.3B + F5.1A + F5.1B + F5.1B.1 + F5.1C.1 (saída do '
                         'lote_f51c1.json).',
            'campanha_anterior': 'F5.1C.1',
            'sha256': dict(f51c1['saida']['sha256']),
        },
        'saida': {'sha256': {}},
        'referencias_intactas': True,
        'nos': nos,
        'arestas': arestas,
        'arestas_incidentes_sem_alteracao': sem_alteracao,
        'arestas_incidentes_peso_mantido': mantidas,
        'geometria_herdada': herdada,
        'arestas_removidas': removidas,
        'arestas_adicionadas': adicionadas,
        'protegidos': {
            'nos': {k: base.nodes[k] for k in sorted(f51c1['protegidos']['nos'])},
            'arestas': {k: base.edges[k] for k in sorted(set(f51c1['protegidos']['arestas']) - PROTECAO_LIBERADA)},
        },
        'protecao_suspensa': [
            {'id': k, 'antes': dict(base.edges[k]),
             'depois': {**base.edges[k], 'peso': next(a['peso_depois'] for a in arestas if a['id'] == k)},
             'justificativa': JUST_SUSPENSAO}
            for k in sorted(PROTECAO_LIBERADA)],
        'contagens': {
            'pois': sum(base.nodes[n]['tipo'] in ('POI', 'POI_WC') for n in moves),
            'cruzamentos': sum(base.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moves),
            'pontos_aproximacao': sum(base.nodes[n]['tipo'] == 'APROXIMACAO' for n in moves),
            'arestas_incidentes': len(incident),
            'pesos_alterados': len(arestas),
            'pesos_corredor': tipos.count('CORREDOR'),
            'pesos_acesso': tipos.count('ACESSO'),
            'arestas_com_geometria': sum(1 for a in arestas if a['geometria']) + len(adicionadas),
            'arestas_removidas': len(removidas),
            'arestas_adicionadas': len(adicionadas),
        },
        'evidencias': EVIDENCIAS,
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
