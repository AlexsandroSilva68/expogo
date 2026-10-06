"""Gera o manifesto ``lote_f51b1.json`` (Fase 5.1B.1 — correções da validação
física da Ala Leste) a partir das DECISÕES PRIMÁRIAS abaixo e da base
operacional pós-M2 + M3.2.3B + F5.1A + F5.1B.

    python tool/geometry_campaign/gerar_lote_f51b1.py            # confere
    python tool/geometry_campaign/gerar_lote_f51b1.py --write    # grava o JSON

Só lê os CSVs; não lê a planta. As decisões vêm da investigação do teste no
Android, medidas na planta oficial: a caixa de cada estande envolvido
(``ESTANDES``) e a faixa de piso de cada corredor (``CORREDORES``). Toda
coordenada nova é DERIVADA dessas medidas por uma regra única, e não digitada:

- ponto de rua: x = centro da fachada do estande (arredondado), y = eixo do
  corredor em frente;
- ponto de avenida: x = eixo da avenida, y = centro da fachada voltada para ela.

``test_campaign_f51b1.py`` (``ContraAPlanta``) mede de novo as caixas e as
faixas na imagem local e exige que coincidam com estas constantes.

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

SAIDA = os.path.join(HERE, 'lote_f51b1.json')
F51B = os.path.join(HERE, 'lote_f51b.json')

# ---------------------------------------------------------------------------
# Medidas da planta (caixa x0, y0, x1, y1 do preenchimento do estande)
# ---------------------------------------------------------------------------
ESTANDES = {
    'FU XING / COSY': (2735, 949, 2808, 1173),     # coluna a leste de R (inclui o anexo "FU XING / C")
    'LP HOUSE': (2735, 1217, 2808, 1285),          # coluna a leste de R
    'MAXEB': (2735, 1288, 2808, 1356),             # coluna a leste de R
    'TT BRASIL': (2734, 1469, 2811, 1685),         # coluna a leste de R
    'L&T IMPORTADORA': (2735, 1688, 2810, 1760),   # coluna a leste de R; a Rua 8 (1727) termina nele
    'SAKÕES': (2734, 1762, 2811, 1830),            # coluna a leste de R
    'RIO DE OURO (norte)': (2735, 1904, 2811, 2046),
    'RIO DE OURO (sul)': (2735, 2079, 2811, 2285),
    'TOP ÚTIL': (2604, 1217, 2698, 1285),          # quarteirão Q-R
    'ALLMIX': (2604, 1288, 2698, 1398),            # quarteirão Q-R
    'CLEAN TECH': (2691, 349, 2720, 530),          # quarteirão Q-R, encostado na parede e no vão
}
# Faixas de piso (y0, y1) dos corredores a leste da Avenida R, medidas em x 2771.
CORREDORES = {
    'Rua 11': (878, 947, 930),      # (y0, y1, eixo usado) — eixo da base dentro da faixa
    'Rua 10': (1174, 1216, 1197),
    'Rua 9': (1357, 1468, 1411),
    'Rua 7': (1831, 1903, 1880),
    'Rua 6': (2048, 2077, 2062),    # a leste de R a faixa NÃO contém o eixo 2041 (estande): centro 2062
    'Rua 4': (2287, 2342, 2321),
}
AV_Q, AV_R = 2594, 2728
PASSAGEM_X = 2681      # centro do vão NIX/CLEAN (piso x 2672-2690)
RUA14_Y = 551


def centro(a, b):
    return round((a + b) / 2)


def centro_meio(a, b):
    """Centro com meio inteiro preservado (para y de avenida, como a base faz)."""
    return (a + b) / 2


# ---------------------------------------------------------------------------
# Decisões primárias
# ---------------------------------------------------------------------------
# Pontos de RUA da coluna a leste da Avenida R: estavam no trecho Q-R (x 2661),
# do outro lado da avenida, ligados a Rua x Q. Vão para o corredor da própria
# rua a leste de R, em frente à fachada do estande; só a ligação com Rua x R
# fica (a leste de R o corredor termina na parede).
PONTOS_RUA_LESTE = {
    'PA0080': ('FU XING / COSY', 'Rua 11', 'E0451', 'fachada norte (y 949) voltada para a Rua 11'),
    'PA0081': ('FU XING / COSY', 'Rua 10', 'E0453', 'fachada sul (y 1173) voltada para a Rua 10'),
    'PA0112': ('LP HOUSE', 'Rua 10', 'E0515', 'fachada norte (y 1217) voltada para a Rua 10'),
    'PA0123': ('MAXEB', 'Rua 9', 'E0537', 'fachada sul (y 1356) voltada para a Rua 9'),
    'PA0862': ('TT BRASIL', 'Rua 9', 'E2009', 'fachada norte (y 1469) voltada para a Rua 9'),
    'PA0841': ('SAKÕES', 'Rua 7', 'E1967', 'fachada sul (y 1830) voltada para a Rua 7'),
    'PA0379': ('RIO DE OURO (norte)', 'Rua 6', 'E1048', 'fachada sul (y 2046) voltada para a Rua 6'),
    'PA0378': ('RIO DE OURO (sul)', 'Rua 4', 'E1046', 'fachada sul (y 2285) voltada para a Rua 4'),
}
# Rua 6 a leste de R: o eixo (2041) cai no estande norte do RIO DE OURO; o
# acesso desce pela Avenida R até o centro da faixa e segue para leste.
TRACADO_RUA6 = {'E1049': [[AV_R, CORREDORES['Rua 6'][2]]]}

# L&T: a Rua 8 NÃO continua a leste de R — termina na fachada oeste da L&T
# (1688-1760 contém o eixo 1727). O ponto "Rua 8" da L&T é o fim da Rua 8, no
# próprio cruzamento Rua 8 x R (padrão de esquina da base: empilhado, peso 1).
PA0783 = ('E1853', 'E1854')

# Pontos de AVENIDA no meio do quarteirão que caíam na fachada do vizinho
# (ponto médio 1304 do quarteirão Rua 10-Rua 9; 1803.5 da quadra Rua 8-Rua 7).
PONTOS_AVENIDA = {
    'PA0405': ('TOP ÚTIL', 'fachada oeste voltada para a Avenida Q'),
    'PA0406': ('TOP ÚTIL', 'fachada leste voltada para a Avenida R'),
    'PA0681': ('ALLMIX', 'fachada oeste voltada para a Avenida Q'),
    'PA0682': ('ALLMIX', 'fachada leste voltada para a Avenida R'),
    'PA0113': ('LP HOUSE', 'fachada oeste voltada para a Avenida R'),
    'PA0124': ('MAXEB', 'fachada oeste voltada para a Avenida R'),
}
# L&T na Avenida R, quadra Rua 8-Rua 7: a F5.1B o levou (regra do ponto médio)
# a 1803.5, na fachada da SAKÕES. A fachada da L&T ao sul da Rua 8 é 1727-1760.
PA0784_Y = centro_meio(1727, ESTANDES['L&T IMPORTADORA'][3])

# CLEAN TECH (quarteirão Q-R, x 2691-2720): o ponto da Rua 15 vai ao fim da
# Rua 15, na boca do vão, em frente à fachada oeste; o da Rua 14 vai ao centro
# da fachada sul. As ligações com Q e com R são reais (estão no trecho Q-R).
PA0256_X = centro(ESTANDES['CLEAN TECH'][0], ESTANDES['CLEAN TECH'][2])
# PA0255: chegada da CLEAN TECH pelo fim da Rua 15 — entre o eixo do vão (onde
# fica a entrada estrutural) e a fachada oeste da CLEAN TECH (x 2691), ligado
# SÓ à entrada do vão. Não é mais passagem para lugar nenhum.
PA0255_X = centro(PASSAGEM_X, ESTANDES['CLEAN TECH'][0])

# Chegadas visualmente ambíguas (investigação Android F5.1B.1). Um ponto no
# eixo de um corredor largo ou deslocado pode parecer do stand vizinho. A
# distância das chegadas boas da coluna leste à própria fachada é a do eixo da
# Avenida R à fachada oeste delas (2735 - 2728 = 7, medida); os pontos abaixo
# ficam a essa mesma distância da PRÓPRIA fachada, ainda em piso, e o percurso
# chega pelo eixo da via e só no fim encosta na fachada (traçado ortogonal).
DIST_FACHADA = 2735 - AV_R
AJUSTE_FACHADA = {
    # Avenida R: piso x 2700-2734 (centro 2717); o eixo 2728 fica a 7 da
    # coluna leste e a 30 dos stands do quarteirão Q-R (fachada leste 2698).
    'PA0406': ('x', ESTANDES['TOP ÚTIL'][2] + DIST_FACHADA,
               'TOP ÚTIL (Avenida R): no eixo (2728) o ponto ficava a 7 da LP HOUSE e a 30 da TOP ÚTIL'),
    'PA0682': ('x', ESTANDES['ALLMIX'][2] + DIST_FACHADA,
               'ALLMIX (Avenida R): no eixo (2728) o ponto ficava a 7 da MAXEB e a 30 da ALLMIX'),
    # Rua 9 a leste de R: faixa 1357-1468 (111 de largura); no eixo 1411 o
    # ponto ficava a 58 da TT BRASIL e a 55 da MAXEB, na mesma coordenada do
    # ponto da MAXEB.
    'PA0862': ('y', ESTANDES['TT BRASIL'][1] - DIST_FACHADA,
               'TT BRASIL (Rua 9): no eixo (1411) o ponto ficava a 58 da TT BRASIL e a 55 da MAXEB, '
               'coincidente com o ponto da MAXEB'),
}
# Traçado: do ponto até o eixo da via, perpendicular, e pelo eixo até o cruzamento.
TRACADOS_FACHADA = {
    'E1102': [[AV_R, None]], 'E1103': [[AV_R, None]],   # PA0406
    'E1652': [[AV_R, None]], 'E1653': [[AV_R, None]],   # PA0682
    'E2010': [[None, CORREDORES['Rua 9'][2]]],          # PA0862
}

# Rua 15 x Avenida R NÃO EXISTE: na planta a Rua 15 termina na fachada oeste da
# CLEAN TECH (x 2691) e não cruza a Avenida R; a Avenida R ao norte da Rua 14 é
# uma faixa sem saída ao longo da fachada leste da CLEAN TECH (piso em x 2728
# desde y 439), cujo único destino é o PA0254. O nó X|Rua 15|Avenida R e as 4
# arestas que chegavam nele saem da base.
NO_FALSO = 'X|Rua 15|Avenida R'

# Junção física da passagem NIX/CLEAN com a Rua 14 (x 2681): dali se vai a oeste
# (USUAL UTILIDADES, Avenida Q) e a leste (CLEAN TECH, Avenida R). É nó de
# circulação: CRUZAMENTO só com a rua, sem avenida — o catálogo não o oferece
# como cruzamento selecionável e as instruções não o nomeiam (nada inventado).
JUNCAO = 'X|Rua 14|Passagem NIX-CLEAN'
JUNCAO_LINHA = {'id': JUNCAO, 'tipo': 'CRUZAMENTO', 'rotulo': 'Rua 14 — saída da passagem NIX/CLEAN',
                'x': str(PASSAGEM_X), 'y': str(RUA14_Y), 'rua': 'Rua 14', 'avenida': '', 'id_expositor': '',
                'lado': '', 'modelo_wc': '', 'zona': 'FEIRA'}
# Entrada do vão no fim da Rua 15 (x 2681, eixo 413): onde a Rua 15 acaba (na
# CLEAN TECH) e começa a passagem. Mesmo tipo de nó de circulação da junção.
ENTRADA = 'X|Rua 15|Passagem NIX-CLEAN'
ENTRADA_LINHA = {'id': ENTRADA, 'tipo': 'CRUZAMENTO', 'rotulo': 'Rua 15 — entrada da passagem NIX/CLEAN',
                 'x': str(PASSAGEM_X), 'y': '413', 'rua': 'Rua 15', 'avenida': '', 'id_expositor': '',
                 'lado': '', 'modelo_wc': '', 'zona': 'FEIRA'}
# A passagem tem identidade própria: é via nomeada, nem Rua 15 nem Rua 14 nem
# Avenida R. O gerador de instruções reconhece as mudanças de via na entrada e
# na saída (e a direção da curva vem da geometria).
VIA_PASSAGEM = 'Passagem entre NIX HOUSE e CLEAN TECH'

REMOVIDAS_TOPOLOGIA = {
    'E0054': 'Rua 15 Q->"R": a Rua 15 não cruza a Avenida R; termina na entrada do vão. Vira E2128 '
             '(Rua 15 x Q -> entrada) + E2129 (passagem, entrada -> junção da Rua 14).',
    'E0802': 'Acesso PA0255 -> "Rua 15 x R": o nó sai; PA0255 fica ligado só à entrada do vão (E2134).',
    'E0801': 'Acesso PA0255 -> Rua 15 x Q: com a entrada do vão no fim da Rua 15, o PA0255 é ponto sem '
             'saída ligado a ela (E2134); a ligação direta passaria pela entrada sem ligar a ela e faria do '
             'PA0255 um atalho entre a Rua 15 e a passagem.',
    'E0286': 'Avenida R entre a Rua 14 e o falso "Rua 15 x R": o nó sai; a faixa sem saída fica só com o '
             'acesso PA0254 (E0800).',
    'E0799': 'Acesso PA0254 -> falso "Rua 15 x R": o nó sai; PA0254 fica ligado à Rua 14 x R (E0800).',
    'E0115': 'Rua 14 Q->R: dividida na junção da passagem (E2130 Q->junção, E2131 junção->R).',
    'E1123': 'Acesso PA0416 (USUAL UTILIDADES) -> Rua 14 x R: passaria pela junção sem ligar a ela; vira '
             'E2132 (PA0416 -> junção).',
    'E0803': 'Acesso PA0256 (CLEAN TECH) -> Rua 14 x Q: passaria pela junção sem ligar a ela; vira E2133 '
             '(PA0256 -> junção).',
}
ADICIONADAS = {
    'E2128': {'origem': 'X|Rua 15|Avenida Q', 'destino': ENTRADA, 'tipo': 'CORREDOR', 'via': 'Rua 15',
              'geometria': [], 'justificativa': 'Rua 15 de Q até o fim dela, na entrada do vão (x 2681).'},
    'E2129': {'origem': ENTRADA, 'destino': JUNCAO, 'tipo': 'CORREDOR', 'via': VIA_PASSAGEM, 'geometria': [],
              'justificativa': 'A passagem entre NIX HOUSE e CLEAN TECH: vão x 2672-2690, da Rua 15 (413) até a '
                               'Rua 14 (551). Via própria — as curvas na entrada e na saída viram instrução.'},
    'E2130': {'origem': 'X|Rua 14|Avenida Q', 'destino': JUNCAO, 'tipo': 'CORREDOR', 'via': 'Rua 14',
              'geometria': [], 'justificativa': 'Rua 14 de Q até a junção da passagem (metade oeste da E0115).'},
    'E2131': {'origem': JUNCAO, 'destino': 'X|Rua 14|Avenida R', 'tipo': 'CORREDOR', 'via': 'Rua 14',
              'geometria': [], 'justificativa': 'Rua 14 da junção da passagem até R (metade leste da E0115).'},
    'E2132': {'origem': 'P|PA0416', 'destino': JUNCAO, 'tipo': 'ACESSO', 'via': 'Rua 14', 'geometria': [],
              'justificativa': 'Acesso USUAL UTILIDADES (Rua 14) até a junção: o trecho do ponto passou a ser '
                               'Q-junção. Substitui E1123.'},
    'E2133': {'origem': 'P|PA0256', 'destino': JUNCAO, 'tipo': 'ACESSO', 'via': 'Rua 14', 'geometria': [],
              'justificativa': 'Acesso CLEAN TECH (Rua 14) até a junção: o trecho do ponto passou a ser '
                               'junção-R. Substitui E0803.'},
    'E2134': {'origem': 'P|PA0255', 'destino': ENTRADA, 'tipo': 'ACESSO', 'via': 'Rua 15', 'geometria': [],
              'justificativa': 'Acesso CLEAN TECH pelo fim da Rua 15: da entrada do vão até a fachada oeste. '
                               'Ponto sem saída (substitui E0801/E0802).'},
}

# Lado cadastrado (lido pelo app para dizer o lado do stand na chegada). O
# modelo só afirma esquerda/direita para fachada PARALELA à via (Norte/Sul em
# rua, Leste/Oeste em avenida); fachada perpendicular — stand à frente de quem
# chega — não tem lado e a frase fica neutra.
LADOS = {
    'P|PA0254': ('Leste (voltado para a Avenida R)',
                 'CLEAN TECH fica a OESTE da faixa da Avenida R (x 2691-2720; PA0254 em x 2728): a fachada '
                 'voltada para a avenida é a leste. Com "Oeste" o app dizia "à direita" para quem sobe pela '
                 'Avenida R — o stand fica à esquerda.'),
    'P|PA0255': ('Oeste (voltado para a Rua 15)',
                 'A face da CLEAN TECH voltada para a Rua 15 é a oeste: a Rua 15 termina nela. Fachada '
                 'perpendicular à via — quem chega pela Rua 15 tem o stand à frente, não ao lado —, e o '
                 'modelo não afirma lado (frase neutra) em vez do "à sua direita" falso de "Norte".'),
}

# Nós parados que coincidiam com um nó movido. Cada um é autorizado aqui,
# explicitamente: o parado continua onde está (é de outro expositor, ou é o
# vizinho do lado certo), e o movido vai para a própria fachada.
DESEMPILHADOS = {
    'P|PA0219': (['P|PA0080'], 'AMIGOLD (Rua 11, trecho Q-R): fica; o FU XING vai para a Rua 11 a leste de R.'),
    'P|PA0713': (['P|PA0080'], 'CASCAVEL (Rua 11, trecho Q-R): fica; o FU XING vai para a Rua 11 a leste de R.'),
    'P|PA0404': (['P|PA0081', 'P|PA0112'], 'TOP ÚTIL (Rua 10, trecho Q-R): fica; FU XING e LP HOUSE vão '
                                           'para a Rua 10 a leste de R.'),
    'P|PA0714': (['P|PA0081', 'P|PA0112'], 'CASCAVEL (Rua 10, trecho Q-R): fica; idem.'),
    'P|PA0317': (['P|PA0123', 'P|PA0862'], 'KE HOME (Rua 9, trecho Q-R): fica; MAXEB e TT BRASIL vão para '
                                           'a Rua 9 a leste de R.'),
    'P|PA0680': (['P|PA0123', 'P|PA0862'], 'ALLMIX (Rua 9, trecho Q-R): fica; idem.'),
    'P|PA0416': (['P|PA0256'], 'USUAL UTILIDADES (Rua 14, trecho Q-junção): fica; o da CLEAN TECH vai '
                               'ao centro da fachada sul dela (x 2706).'),
    'P|PA0534': (['P|PA0378'], 'GIRA IMPORT (Rua 4, trecho Q-R): fica; o RIO DE OURO vai para a Rua 4 a '
                               'leste de R.'),
    'P|PA0411': (['P|PA0379'], 'TUUT (Rua 6, trecho Q-R): fica; o RIO DE OURO vai para a Rua 6 a leste de R.'),
    'P|PA0318': (['P|PA0783'], 'KE HOME (Rua 8, trecho Q-R): fica; o ponto Rua 8 da L&T vai ao fim da Rua 8.'),
    'P|PA0394': (['P|PA0405', 'P|PA0681'], 'Ponto da Avenida Q do quarteirão P-Q: fica (fora do escopo); '
                                           'TOP ÚTIL e ALLMIX vão às próprias fachadas.'),
    'P|PA0533': (['P|PA0405', 'P|PA0681'], 'Idem PA0394.'),
    'P|PA0842': (['P|PA0784'], 'SAKÕES (Avenida R): fica, já em frente à SAKÕES (1762-1830); a L&T vai '
                               'à própria fachada.'),
    'P|PA0450': (['P|PA0784'], 'Ponto da Avenida R do quarteirão Q-R (fora do escopo): fica.'),
    'P|PA0617': (['P|PA0784'], 'Idem PA0450.'),
}

EMPILHADAS = {
    'E1854': 'PA0783 (L&T, Rua 8): a Rua 8 termina na fachada da L&T no cruzamento Rua 8 x R; ponto '
             'empilhado no cruzamento, peso 1 (piso intencional da base, como ZEIN/INTERPONTE).',
}

EVIDENCIAS = {
    'planta': 'assets/reference/PLANTA-ABCASA-2026.png (local, fora do git). Caixas por preenchimento '
              'contínuo do estande; faixas por corrida de piso cinza.',
    'investigacao': 'Teste no Android: Rua 15 x R a 11 unidades da Rua 14 x R; destinos de LP HOUSE, '
                    'MAXEB e TT BRASIL do outro lado da Avenida R; TOP ÚTIL começando na altura da MAXEB.',
    'coluna_leste': 'Os 9 expositores com fachada voltada para a Avenida R pelo leste (FU XING, LP HOUSE, '
                    'MAXEB, CLEAN TECH, RIO DE OURO, CLINK, L&T, SAKÕES, TT BRASIL) tinham os pontos de rua '
                    'em x 2661 (trecho Q-R). CLEAN TECH, na verdade, fica no quarteirão Q-R (x 2691-2720).',
    'rua8_leste_de_r': 'Não há corredor da Rua 8 a leste de R: L&T ocupa y 1688-1760 (x 2735-2810).',
    'rua6_leste_de_r': 'Faixa de piso y 2048-2077 entre os dois estandes do RIO DE OURO; o eixo da Rua 6 '
                       '(2041) cai no estande norte.',
    'avenida_r_norte': 'Em x 2728 o piso começa em y 439 (acima, área externa); a faixa entre CLEAN TECH '
                       'e a parede diagonal se alarga para o sul.',
    'passagem': 'Vão NIX/CLEAN x 2672-2690 de y 399 até a Rua 14 (531-573); na saída do vão a Rua 14 segue '
                'livre para oeste (USUAL UTILIDADES, Avenida Q) e para leste (CLEAN TECH, Avenida R).',
    'rua15_r': 'Rua 15 termina na fachada oeste da CLEAN TECH (x 2691); a Avenida R ao norte da Rua 14 é '
               'faixa sem saída (piso em x 2728 desde y 439). Não há cruzamento Rua 15 x Avenida R.',
    'contraexemplo': 'PA0255 -> USUAL UTILIDADES: pela planta (2681,413) -> (2681,551) -> (2661,551) = 158; '
                     'sem a junção a base forçava 250 (pela Avenida R).',
    'clean_tech_lado': 'CLEAN TECH x 2691-2720, y 349-530: fachada oeste no fim da Rua 15 / vão, fachada '
                       'leste na faixa da Avenida R, fachada sul na Rua 14.',
    'regra': 'Ponto de rua: x = centro da fachada (arredondado), y = eixo do corredor. Ponto de avenida: '
             'x = eixo da avenida, y = centro da fachada. Coincidência só quando duas fachadas se '
             'encaram no mesmo trecho com a mesma extensão (FU XING/LP HOUSE na Rua 10, MAXEB/TT BRASIL '
             'na Rua 9, TOP ÚTIL/LP HOUSE na Avenida R).',
}


# ---------------------------------------------------------------------------
def decisoes(base) -> dict:
    """Posição nova (x, y) de cada nó movido, derivada das medidas."""
    out = {'P|PA0254': (float(base.nodes['P|PA0254']['x']), float(base.nodes['P|PA0254']['y']))}
    for pa, (estande, rua, _, _) in PONTOS_RUA_LESTE.items():
        x0, _, x1, _ = ESTANDES[estande]
        out['P|' + pa] = (centro(x0, x1), CORREDORES[rua][2])
    out['P|PA0783'] = (AV_R, float(base.nodes['X|Rua 8|Avenida R']['y']))
    for pa, (estande, _) in PONTOS_AVENIDA.items():
        _, y0, _, y1 = ESTANDES[estande]
        out['P|' + pa] = (float(base.nodes['P|' + pa]['x']), centro_meio(y0, y1))
    for pa, (eixo, valor, _) in AJUSTE_FACHADA.items():
        x, y = out['P|' + pa]
        out['P|' + pa] = (valor, y) if eixo == 'x' else (x, valor)
    out['P|PA0784'] = (AV_R, PA0784_Y)
    out['P|PA0255'] = (PA0255_X, 413)
    out['P|PA0256'] = (PA0256_X, RUA14_Y)
    return out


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
    """Manifesto a partir da baseline do lote (saída da F5.1B). Se em [root]
    houver campanha acima dela aplicada, a baseline é reconstruída em memória
    pelo revert puro da ferramenta (nada é escrito)."""
    f51b = C.load_manifest(F51B)
    base = C.reverter_ate(C.parse(C.read_files(root)), f51b['saida']['sha256'])
    refs = C._referencias(base)

    pos = decisoes(base)
    nos, just = [], {}
    for nid, (x, y) in sorted(pos.items()):
        row = base.nodes[nid]
        assert row['tipo'] in ('APROXIMACAO', 'CRUZAMENTO'), nid
        x_new, y_new = _fmt(row['x'], x), _fmt(row['y'], y)
        pa = nid[2:]
        if nid == 'P|PA0254':
            j = 'CLEAN TECH (Avenida R): posição mantida; muda só o lado cadastrado. ' + LADOS[nid][1]
        elif pa in PONTOS_RUA_LESTE:
            est, rua, eq, fach = PONTOS_RUA_LESTE[pa]
            j = ('%s (a leste da Avenida R, x %d-%d): %s. O ponto estava no trecho Q-R (x 2661), do outro '
                 'lado da avenida; vai para a %s a leste de R, no centro da fachada.'
                 % (est, ESTANDES[est][0], ESTANDES[est][2], fach, rua))
            if pa in AJUSTE_FACHADA:
                j += (' %s; fica a %d da própria fachada (y %s), ainda no piso da rua.'
                      % (AJUSTE_FACHADA[pa][2], DIST_FACHADA, C.fmt_coord(AJUSTE_FACHADA[pa][1])))
        elif pa == 'PA0783':
            j = ('L&T (Rua 8): a Rua 8 não continua a leste de R — termina na fachada oeste da L&T '
                 '(1688-1760). O ponto vai ao fim da Rua 8, no cruzamento Rua 8 x R (esquina, empilhado).')
        elif pa in PONTOS_AVENIDA:
            est, fach = PONTOS_AVENIDA[pa]
            j = ('%s (y %d-%d): %s. Estava em 1304, ponto médio do quarteirão, na fachada do vizinho; vai '
                 'ao centro da própria fachada.' % (est, ESTANDES[est][1], ESTANDES[est][3], fach))
            if pa in AJUSTE_FACHADA:
                j += (' %s; fica a %d da própria fachada (x %s), ainda no piso da avenida.'
                      % (AJUSTE_FACHADA[pa][2], DIST_FACHADA, C.fmt_coord(AJUSTE_FACHADA[pa][1])))
        elif pa == 'PA0784':
            j = ('L&T (Avenida R, quadra Rua 8-Rua 7): a F5.1B o levou a 1803.5, na fachada da SAKÕES '
                 '(1762-1830). Vai ao centro da fachada da L&T ao sul da Rua 8 (1727-1760).')
        elif pa == 'PA0255':
            j = ('CLEAN TECH (Rua 15): o ponto estava em x 2661, junto à NIX HOUSE; vai ao fim da Rua 15, '
                 'entre a entrada do vão (2681) e a fachada oeste (2691), ligado só à entrada. ' + LADOS[nid][1])
        else:
            j = ('CLEAN TECH (Rua 14): centro da fachada sul (x 2691-2720); estava em x 2661, junto à NIX '
                 'HOUSE e a USUAL UTILIDADES.')
        just[nid] = j
        fora = {'id', 'y'} | ({'x'} if x_new != row['x'] else set()) | ({'lado'} if nid in LADOS else set())
        entry = {'id': nid, 'identidade': {k: row[k] for k in C.NOS_COLS if k not in fora}}
        if x_new != row['x']:
            entry.update({'x_antes': row['x'], 'x_depois': x_new})
        if nid in LADOS:
            assert refs[nid]['lado'] == row['lado'], nid
            entry.update({'lado_antes': row['lado'], 'lado_depois': LADOS[nid][0]})
        entry.update({'y_antes': row['y'], 'y_depois': y_new, 'justificativa': j})
        nos.append(entry)

    moves = {n['id'] for n in nos}
    xy = {k: (float(v['x']), float(v['y'])) for k, v in base.nodes.items()}
    new_xy = dict(xy)
    for nid, (x, y) in pos.items():
        new_xy[nid] = (float(x), float(y))
    new_xy[JUNCAO] = (float(JUNCAO_LINHA['x']), float(JUNCAO_LINHA['y']))
    new_xy[ENTRADA] = (float(ENTRADA_LINHA['x']), float(ENTRADA_LINHA['y']))
    assert JUNCAO not in base.nodes and ENTRADA not in base.nodes and NO_FALSO in base.nodes

    # Coincidências desfeitas: precisam ser exatamente as declaradas.
    achadas = {}
    for pid, p in xy.items():
        if pid in moves:
            continue
        co = sorted(m for m in moves if xy[m] == p)
        if co:
            achadas[pid] = co
    if achadas != {k: sorted(v[0]) for k, v in DESEMPILHADOS.items()}:
        raise SystemExit('Coincidências desfeitas %s != declaradas %s' % (
            achadas, {k: sorted(v[0]) for k, v in DESEMPILHADOS.items()}))

    geo = _geo_atual(base)
    removidas_ids = {eq for (_, _, eq, _) in PONTOS_RUA_LESTE.values()} | {PA0783[0]} | set(REMOVIDAS_TOPOLOGIA)
    assert {eid for eid, e in base.edges.items() if NO_FALSO in (e['origem'], e['destino'])} <= removidas_ids
    for pa, (_, _, eq, _) in PONTOS_RUA_LESTE.items():
        e = base.edges[eq]
        assert e['origem'] == 'P|' + pa and e['destino'].endswith('|Avenida Q'), eq
    assert base.edges[PA0783[0]]['origem'] == 'P|PA0783' and base.edges[PA0783[0]]['destino'] == 'X|Rua 8|Avenida Q'

    removidas = []
    for eid in sorted(removidas_ids):
        row = dict(base.edges[eid])
        if eid in REMOVIDAS_TOPOLOGIA:
            j = REMOVIDAS_TOPOLOGIA[eid]
        elif eid == PA0783[0]:
            j = ('PA0783 (L&T) -> Rua 8 x Q: o ponto passa ao fim da Rua 8, empilhado no cruzamento Rua 8 x R; '
                 'a ligação com Q atravessaria o cruzamento sem passar por ele.')
        else:
            pa = row['origem'][2:]
            j = ('%s (%s) -> %s: o ponto passa a leste da Avenida R; a ligação com Q atravessaria o '
                 'cruzamento com R sem passar por ele (conexão fisicamente falsa).'
                 % (pa, PONTOS_RUA_LESTE[pa][0], row['destino'].replace('X|', '')))
        removidas.append({'id': eid, 'linha': row, 'geometria': geo.get(eid, []), 'justificativa': j})

    adicionadas = []
    for eid, d in sorted(ADICIONADAS.items()):
        pts = [new_xy[d['origem']]] + [tuple(map(float, p)) for p in d['geometria']] + [new_xy[d['destino']]]
        peso = round(C.l1(pts), 1)
        peso_txt = str(int(peso)) if d['tipo'] == 'CORREDOR' else str(float(peso))
        linha = {'id': eid, 'origem': d['origem'], 'destino': d['destino'], 'peso': peso_txt,
                 'tipo': d['tipo'], 'via': d['via'], 'sentido': 'bidirecional'}
        adicionadas.append({'id': eid, 'linha': linha, 'geometria': d['geometria'],
                            'justificativa': d['justificativa']})
    assert not set(ADICIONADAS) & set(base.edges)

    incident = sorted(eid for eid, e in base.edges.items()
                      if (e['origem'] in moves or e['destino'] in moves or eid in TRACADO_RUA6)
                      and eid not in removidas_ids)

    def mids_de(eid, e):
        if eid in TRACADO_RUA6:
            return TRACADO_RUA6[eid]
        if eid in TRACADOS_FACHADA:
            pa = e['origem']
            assert pa.startswith('P|') and pa[2:] in AJUSTE_FACHADA, eid
            (mx, my), (px, py) = TRACADOS_FACHADA[eid][0], new_xy[pa]
            return [[C.fmt_coord(px if mx is None else mx), C.fmt_coord(py if my is None else my)]]
        return []
    arestas, sem_alteracao = [], []
    for eid in incident:
        e = base.edges[eid]
        assert eid not in geo, eid  # nenhuma incidente tem traçado herdado
        ident = {k: e[k] for k in C.EDGE_IDENTITY}
        mids = [[float(a), float(b)] for a, b in mids_de(eid, e)]
        mids = [[int(a) if a.is_integer() else a, int(b) if b.is_integer() else b] for a, b in mids]
        pts = [new_xy[e['origem']]] + [tuple(map(float, p)) for p in mids] + [new_xy[e['destino']]]
        if not C.orthogonal(pts):
            raise SystemExit('aresta %s ficaria diagonal: %s' % (eid, pts))
        new = round(C.l1(pts), 1)
        if eid in EMPILHADAS:
            assert new == 0, eid
            new = 1.0
        if new == float(e['peso']):
            sem_alteracao.append({'id': eid, 'identidade': ident, 'peso': e['peso']})
            continue
        if eid in EMPILHADAS:
            j = EMPILHADAS[eid]
        elif eid in TRACADOS_FACHADA:
            j = ('Acesso de %s, junto à própria fachada: chega pelo eixo da via e só no fim encosta na fachada '
                 '(traçado %s). L1 %s.' % (e['origem'][2:], mids, C.fmt_like(e['peso'], new)))
        elif eid in TRACADO_RUA6:
            j = ('Acesso RIO DE OURO (Rua 6 a leste de R) -> Rua 6 x R: desce pela Avenida R até o centro da '
                 'faixa (y %d) e segue para leste. L1 %s.' % (CORREDORES['Rua 6'][2], C.fmt_like(e['peso'], new)))
        else:
            j = 'Incidente a nó movido pela F5.1B.1, percurso reto e ortogonal; peso = L1: %s.' % C.fmt_like(e['peso'], new)
        arestas.append({'id': eid, 'identidade': ident, 'peso_antes': e['peso'],
                        'peso_depois': C.fmt_like(e['peso'], new), 'geometria': mids, 'justificativa': j})

    herdada = [{'id': eid, 'identidade': {k: base.edges[eid][k] for k in C.EDGE_IDENTITY}, 'geometria': g}
               for eid, g in sorted(geo.items()) if eid not in removidas_ids]

    changed_types = [base.edges[a['id']]['tipo'] for a in arestas]
    man = {
        'campanha': 'F5.1B.1',
        'versao': 1,
        'descricao': ('Fase 5.1B.1 — correções da validação física da Ala Leste (teste no Android e '
                      'reauditoria): o falso cruzamento Rua 15 x Avenida R sai; a passagem NIX/CLEAN desemboca '
                      'numa junção da Rua 14 (nó de circulação, não selecionável), ligada a oeste e a leste; '
                      'os pontos de rua da coluna a leste da Avenida R vão para o lado certo da avenida, sem a '
                      'ligação falsa com a Avenida Q; pontos de avenida TOP ÚTIL / ALLMIX / LP HOUSE / MAXEB / '
                      'L&T vão ao centro da própria fachada; lado cadastrado da CLEAN TECH (PA0254, PA0255) '
                      'corrigido. Campanha encadeada: parte da saída da F5.1B.'),
        'convencao_coordenadas': f51b['convencao_coordenadas'],
        'regra_peso': f51b['regra_peso'],
        'baseline': {
            'descricao': 'Base operacional pós-M2 + M3.2.3B + F5.1A + F5.1B (saída do lote_f51b.json).',
            'campanha_anterior': 'F5.1B',
            'sha256': {**f51b['saida']['sha256'], C.REFERENCIAS: base.hashes[C.REFERENCIAS]},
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
        'arestas_empilhadas': [{'id': k, 'justificativa': v} for k, v in sorted(EMPILHADAS.items())],
        'nos_removidos': [{'id': NO_FALSO, 'linha': dict(base.nodes[NO_FALSO]),
                           'justificativa': 'Cruzamento inexistente: a Rua 15 não cruza a Avenida R (termina na '
                                            'CLEAN TECH). Era oferecido como origem/destino e citado nas '
                                            'instruções ("até Rua 15 x Avenida R").'}],
        'nos_adicionados': [
            {'id': ENTRADA, 'linha': ENTRADA_LINHA,
             'justificativa': 'Entrada da passagem NIX/CLEAN no fim da Rua 15 (x 2681): a Rua 15 acaba na CLEAN '
                              'TECH e a passagem começa. Mudança de via reconhecível (curva de 90 graus), que '
                              'antes ficava escondida dentro do traçado da aresta.'},
            {'id': JUNCAO, 'linha': JUNCAO_LINHA,
             'justificativa': 'Saída da passagem NIX/CLEAN na Rua 14 (x 2681): liga o vão às duas direções da '
                              'Rua 14. Contraexemplo da reauditoria: PA0255 -> USUAL UTILIDADES pela planta.'},
        ],
        'referencias_alteradas': [{'id': k, 'lado_antes': refs[k]['lado'], 'lado_depois': v[0],
                                   'justificativa': v[1]} for k, v in sorted(LADOS.items())],
        'protegidos': {
            'nos': {k: base.nodes[k] for k in sorted(f51b['protegidos']['nos'])},
            'arestas': {k: base.edges[k] for k in sorted(f51b['protegidos']['arestas'])},
        },
        'contagens': {
            'cruzamentos': sum(base.nodes[n]['tipo'] == 'CRUZAMENTO' for n in moves),
            'pontos_aproximacao': sum(base.nodes[n]['tipo'] == 'APROXIMACAO' for n in moves),
            'arestas_incidentes': len(incident),
            'pesos_alterados': len(arestas),
            'pesos_corredor': changed_types.count('CORREDOR'),
            'pesos_acesso': changed_types.count('ACESSO'),
            'arestas_com_geometria': sum(1 for a in arestas if a['geometria']) + sum(1 for a in adicionadas if a['geometria']),
            'arestas_removidas': len(removidas),
            'arestas_adicionadas': len(adicionadas),
            'deslocamentos_x': sum('x_depois' in n for n in nos),
            'nos_adicionados': 2,
            'nos_removidos': 1,
            'lados_alterados': len(LADOS),
        },
        'evidencias': {**EVIDENCIAS, 'estandes': {k: list(v) for k, v in ESTANDES.items()},
                       'corredores_leste_de_r': {k: list(v) for k, v in CORREDORES.items()}},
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
