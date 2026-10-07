"""Testes da ferramenta de auditoria dos pontos de aproximação.

Executar a partir da raiz do projeto:

    python -m unittest discover -s tool/approach_audit -p "test_*.py" -v

Os testes rodam sobre a base REAL (CSVs e XLSX do projeto), em memória.
Nenhum teste escreve em arquivo do projeto.

A base oficial muda a cada lote M2 aplicado. Os testes da REGRA M2 (gabaritos,
candidatos) usam a fixture PRE-L0 (pre_l0_fixture.py, materializada do commit
auditado); os testes do ESTADO OFICIAL derivam o esperado da transição
PRE-L0 -> base atual, sem fixar um lote específico.
"""
import copy
import hashlib
import os
import re
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import audit  # noqa: E402
import pre_l0_fixture as PRE  # noqa: E402
import rule  # noqa: E402
import sources  # noqa: E402

# Gabaritos humanos M2 (validados na planta pelo responsável do projeto).
# Trecho na ordem da via: oeste->leste para Rua, norte->sul para Avenida.
M2_GABARITO = {
    'P|PA0001': ('Rua 11', ['Avenida O', 'Avenida P'], ('Avenida P', 'Avenida Q')),   # 3UD PLASTIC
    'P|PA0445': ('Rua 2', ['Avenida D', 'Avenida E'], ('Avenida E', 'Avenida F')),    # AÇOMÓVEIS
    'P|PA0468': ('Rua 5', ['Avenida D', 'Avenida E'], ('Avenida E', 'Avenida F')),    # B-MAX, B-TOP
    'P|PA0280': ('Rua 12', ['Avenida G', 'Avenida H'], ('Avenida H', 'Avenida I')),   # EMPÓRIO DE LUZ
    'P|PA0517': ('Rua 15', ['Avenida O', 'Avenida P'], ('Avenida P', 'Avenida Q')),   # EURO HOME
    'P|PA0621': ('Rua 4', ['Avenida O', 'Avenida P'], ('Avenida P', 'Avenida Q')),    # RUVOLO GLASS
    'P|PA0003': ('Rua 6', ['Avenida P', 'Avenida Q'], ('Avenida Q', 'Avenida R')),    # A5 IMPORTADORA
    'P|PA0501': ('Avenida J', ['Rua 12', 'Rua 11'], ('Rua 11', 'Rua 10')),            # DCARTE
    'P|PA0854': ('Avenida M', ['Rua 12', 'Rua 11'], ('Rua 11', 'Rua 10')),            # TAFONA MÓVEIS
    'P|PA0394': ('Avenida Q', ['Rua 11', 'Rua 10'], ('Rua 10', 'Rua 9')),             # SHOW HOUSE
    'P|PA0591': ('Avenida L', ['Rua 10', 'Rua 9'], ('Rua 9', 'Rua 8')),               # MULTIART
}

# Gabaritos humanos M1 (T real): ponto -> cruzamento-âncora.
M1_GABARITO = {
    'P|PA0725': 'X|Rua 13|Avenida G',   # CORTBRÁS
    'P|PA0726': 'X|Rua 12|Avenida G',   # CORTBRÁS
    'P|PA0244': 'X|Rua 10|Avenida G',   # BY FABIO DIAS
    'P|PA0381': 'X|Rua 16|Avenida L',   # ROZAC
    'P|PA0538': 'X|Rua 16|Avenida O',   # GP6 UTILIDADES
    'P|PA0206': 'X|Rua 4|Avenida Q',    # ZEIN
    'P|PA0779': 'X|Rua 4|Avenida R',    # INTERPONTE
}

# Estado dos 7 M1 ANTES da Etapa B (coordenada e arestas ACESSO geradas pelo
# grafo.py defeituoso). Usado só para reconstruir o passado em memória.
M1_ANTES_ETAPA_B = {
    'P|PA0725': (('1117.0', '681'), [('E1738', 'X|Rua 13|Avenida G', '87.0', 'Rua 13'), ('E1739', 'X|Rua 13|Avenida H', '87.0', 'Rua 13')]),
    'P|PA0726': (('1117.0', '797'), [('E1740', 'X|Rua 12|Avenida G', '87.0', 'Rua 12'), ('E1741', 'X|Rua 12|Avenida H', '87.0', 'Rua 12')]),
    'P|PA0244': (('1117.0', '1197'), [('E0779', 'X|Rua 10|Avenida G', '87.0', 'Rua 10'), ('E0780', 'X|Rua 10|Avenida H', '87.0', 'Rua 10')]),
    'P|PA0381': (('1818', '352.0'), [('E1052', 'X|Rua 16|Avenida L', '61.0', 'Avenida L'), ('E1053', 'X|Rua 15|Avenida L', '61.0', 'Avenida L')]),
    'P|PA0538': (('2276', '352.0'), [('E1365', 'X|Rua 16|Avenida O', '61.0', 'Avenida O'), ('E1366', 'X|Rua 15|Avenida O', '61.0', 'Avenida O')]),
    'P|PA0206': (('2594', '2210.5'), [('E0703', 'X|Rua 6|Avenida Q', '169.5', 'Avenida Q'), ('E0704', 'X|Rua 4|Avenida Q', '169.5', 'Avenida Q')]),
    'P|PA0779': (('2728', '2210.5'), [('E1845', 'X|Rua 6|Avenida R', '169.5', 'Avenida R'), ('E1846', 'X|Rua 4|Avenida R', '169.5', 'Avenida R')]),
}


def with_state(src, states):
    """Cópia em memória com coordenada/arestas ACESSO dos PAs substituídas."""
    s = copy.deepcopy(src)
    for pid, ((x, y), edges) in states.items():
        s.nodes[pid] = dict(s.nodes[pid], x=x, y=y)
        s.edges = [e for e in s.edges if pid not in (e['origem'], e['destino'])]
        s.edges += [dict(id=i, origem=pid, destino=d, peso=w, tipo='ACESSO', via=v, sentido='bidirecional')
                    for i, d, w, v in edges]
    s.adjacency, s.crossing_of = {}, {}
    s.__post_init__()
    return s

# Controles negativos: pontos coerentes (inclui rotas testadas no aparelho,
# esquinas, meio de quarteirão, coordenadas compartilhadas, perto de barreira).
CONTROLES = ['P|PA0005', 'P|PA0300', 'P|PA0301', 'P|PA0302', 'P|PA0002', 'P|PA0030',
             'P|PA0184', 'P|PA0701', 'P|PA0849', 'P|PA0473', 'P|PA0476', 'P|PA0063',
             'P|PA0021', 'P|PA0785', 'P|PA0668']

# PA0299 (GP INOX) foi pedido como controle negativo, mas NÃO é coerente: é um M1
# (Av N termina na Rua 16 do lado do estande; a STARTOOLS tem face do outro lado
# do mesmo trecho, então há corredor curto). A investigação anterior o listou como
# "inalterado" só porque o cenário simulado não movia M1. Testado à parte: nunca
# pode receber ação automática.
M1_NAO_AUTOMATICO = ['P|PA0299']

# F5.1B.1 (validação física da Ala Leste) é a primeira campanha geométrica que
# muda a topologia que esta auditoria lê, e muda só isto — (classificação,
# trecho atual) na base oficial, contra o estado PRE-L0:
# - os 9 pontos de rua da coluna a leste da Avenida R passaram para o próprio
#   trecho de borda além de R (sem a ligação com Rua x Q): mesma classe M1, que
#   já os acusava como "fim de via em Avenida R";
# - PA0783 (L&T, Rua 8) foi para o fim da Rua 8, no cruzamento com R: sai de
#   REVIEW, vira COERENTE_CRUZAMENTO;
# - o falso cruzamento Rua 15 x Avenida R saiu: a Rua 15 termina em Q (CLEAN
#   TECH) e a Avenida R ao norte da Rua 14 é faixa sem saída. PA0254 (CLEAN
#   TECH na faixa) e PA0255 (CLEAN TECH no fim da Rua 15) ficam além do último
#   cruzamento da via: a auditoria não tem trecho a confirmar (SEM_EVIDENCIA,
#   REVIEW — o lado deles é conferido no texto de chegada, teste Dart);
# - PA0812 (NIX HOUSE, Rua 15) continua REVIEW com a mesma proposta (trecho
#   Q-R), que deixou de existir: M2_VALIDAR vira M1_INDETERMINADO. Pendência 5.1C.
# A passagem NIX/CLEAN tem dois nós de circulação sem avenida (entrada no fim
# da Rua 15 e junção na Rua 14), atravessados por sources.through_junctions:
# PA0416 (USUAL UTILIDADES) e PA0256 seguem no trecho Q-R, sem mudança; PA0255,
# ligado só à entrada, resolve para a Rua 15 x Q (último cruzamento real).
F51B1_TOPOLOGIA = {
    **{pid: ('M1_INDETERMINADO', 'Avenida R') for pid in ('P|PA0080', 'P|PA0378', 'P|PA0379', 'P|PA0841')},
    **{pid: ('M1_CORREDOR_CURTO', 'Avenida R') for pid in ('P|PA0081', 'P|PA0112', 'P|PA0123', 'P|PA0862')},
    'P|PA0783': ('COERENTE_CRUZAMENTO', 'Avenida R'),
    'P|PA0254': ('SEM_EVIDENCIA', 'Rua 14'),
    'P|PA0255': ('SEM_EVIDENCIA', 'Avenida Q'),
    'P|PA0812': ('M1_INDETERMINADO', 'Avenida P -> Avenida Q'),
}

# F5.1C.1 (topologia crítica) muda a âncora de 7 pontos, todos na região tratada
# e todos em REVIEW (contra o PRE-L0):
# - o falso cruzamento Rua 16 x Avenida Q (fora da parede) saiu: GRUPO MB (Rua 16
#   e Avenida Q), PLASDURAN, JMD (Rua 16 e Avenida Q) perdem a âncora e ficam
#   SEM_EVIDENCIA / M1 — a Rua 16 agora termina no JMD (P é o último cruzamento)
#   e a Avenida Q termina no fim norte dela (nó de circulação, sem rua);
# - OLYMPORT (Rua 16 O-P): a Rua 16 passa a terminar em P, a regra lê corredor
#   curto (M2_VALIDAR -> M1_CORREDOR_CURTO, continua REVIEW);
# - CLINK IMPORT (Avenida R): o trecho passa a ser o do próprio ponto, Rua 13 ->
#   Rua 12 (a E1270 ia até a Rua 14, por cima da Rua 13 x R).
F51C1_TOPOLOGIA = {
    'P|PA0086': ('SEM_EVIDENCIA', 'Avenida P'),
    'P|PA0088': ('SEM_EVIDENCIA', 'Rua 15'),
    'P|PA0140': ('M1_CORREDOR_CURTO', 'Avenida O -> Avenida P'),
    'P|PA0490': ('TRECHO_MULTISEGMENTO', 'Rua 13 -> Rua 12'),
    'P|PA0607': ('M1_CORREDOR_CURTO', 'Avenida P'),
    'P|PA0780': ('SEM_EVIDENCIA', 'Rua 15'),
    'P|PA0781': ('SEM_EVIDENCIA', 'Avenida P'),
}
assert not set(F51B1_TOPOLOGIA) & set(F51C1_TOPOLOGIA)
TOPOLOGIA = {**F51B1_TOPOLOGIA, **F51C1_TOPOLOGIA}


def sha256(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


class AuditTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.hashes = {p: sha256(p) for p in sources.PROTECTED_FILES}
        cls.src = sources.load()
        cls.human = audit.load_human()
        cls.rows = {r['pa']: r for r in audit.run(cls.src, cls.human)}
        # Estado PRE-L0 (fixture) para os testes da regra M2.
        cls.pre_root = PRE.make_copy()
        cls.pre_src = sources.load(os.path.join(cls.pre_root, 'assets', 'base_espacial'),
                                   os.path.join(cls.pre_root, 'docs', 'base_espacial'))
        cls.pre_rows = {r['pa']: r for r in audit.run(cls.pre_src, cls.human)}

    @classmethod
    def tearDownClass(cls):
        import shutil
        shutil.rmtree(cls.pre_root, ignore_errors=True)
        # H) nenhuma execução alterou a base oficial.
        for p, h in cls.hashes.items():
            assert sha256(p) == h, 'arquivo oficial alterado: %s' % p

    # ------------------------------------------------------------ invariantes
    def test_invariantes_da_base_oficial(self):
        nodes = self.src.nodes.values()
        # F5.1B.1: -1 nó (o falso Rua 15 x Avenida R) e +2 nós de circulação
        # da passagem NIX/CLEAN (entrada na Rua 15 e junção na Rua 14).
        self.assertEqual(len(self.src.nodes), 1100)
        # F5.1B.1: -17 arestas (ligações falsas, as do cruzamento inexistente,
        # a Rua 14 Q-R dividida na junção e o acesso direto do PA0255), +7.
        # F5.1C.1: -12 (Rua 12 J-K, Rua 16 P-Q e o falso Rua 16 x Avenida Q,
        # o acesso da CLINK por cima da Rua 13 x R), +7. O falso cruzamento sai
        # e entra o fim norte da Avenida Q: CRUZAMENTO continua 166.
        self.assertEqual(len(self.src.edges), 2112)
        self.assertEqual(sum(n['tipo'] == 'APROXIMACAO' for n in nodes), 885)
        self.assertEqual(sum(n['tipo'] == 'CRUZAMENTO' for n in nodes), 166)
        self.assertEqual(sum(n['tipo'] in ('POI', 'POI_WC') for n in nodes), 46)
        pois = sources._csv_rows(os.path.join(sources.ASSETS_DIR, 'pois.csv'))
        self.assertEqual(len(pois), 70)
        self.assertEqual(len(pois) - 46, 24)
        expositores = sources._csv_rows(os.path.join(sources.ASSETS_DIR, 'expositores.csv'))
        self.assertEqual(len(expositores), 372)
        self.assertEqual(len(self.rows), 885)

    def test_totais_por_classe(self):
        # Totais do estado PRE-L0 (fixture auditada): exatos.
        from collections import Counter
        c = Counter(r['classificacao'] for r in self.pre_rows.values())
        self.assertEqual(c['M2_ALTA_CONFIANCA'], 244)
        self.assertEqual(c['M2_VALIDAR'], 10)
        self.assertEqual(c['AMBIGUO'], 7)
        self.assertEqual(c['BARREIRA'], 8)
        # Etapa B aplicou os 7 T reais: saem de M1_T_REAL_CONFIRMADO (44 M1 -> 37)
        # e entram em COERENTE_CRUZAMENTO junto da GS (1 -> 8).
        self.assertEqual(c['M1_T_REAL_CONFIRMADO'], 0)
        m1 = sum(v for k, v in c.items() if k.startswith('M1_'))
        self.assertEqual(m1, 37)
        self.assertEqual(c['COERENTE_CRUZAMENTO'], 8)
        self.assertEqual(c['CONFLITO_VALIDACAO_HUMANA'], 0)
        self.assertEqual(c['COERENTE'], 570)

    def test_totais_da_base_oficial_derivados_da_transicao_m2(self):
        # Base oficial = PRE-L0 + lotes M2 aplicados (+ campanhas geométricas).
        # Todo M2 do PRE-L0 continua M2 idêntico ou virou COERENTE no próprio
        # trecho proposto; fora isso, só o que as campanhas de topologia mudaram
        # (F51B1_TOPOLOGIA e F51C1_TOPOLOGIA).
        from collections import Counter
        movidos = 0
        for pid, pre in self.pre_rows.items():
            cur = self.rows[pid]
            if pid in TOPOLOGIA:
                with self.subTest(pid=pid):
                    self.assertEqual((cur['classificacao'], cur['trecho_atual']), TOPOLOGIA[pid])
                continue
            if pre['classificacao'] == 'M2_ALTA_CONFIANCA' and cur['classificacao'] == 'COERENTE':
                movidos += 1
                with self.subTest(pid=pid):
                    self.assertEqual(cur['trecho_atual'], pre['trecho_proposto'])
                    self.assertEqual(cur['trecho_proposto'], pre['trecho_proposto'])
            else:
                with self.subTest(pid=pid):
                    self.assertEqual(cur['classificacao'], pre['classificacao'])
                    self.assertEqual(cur['trecho_atual'], pre['trecho_atual'])
        c = Counter(r['classificacao'] for r in self.rows.values())
        c_pre = Counter(r['classificacao'] for r in self.pre_rows.values())
        # Saldo das campanhas de topologia: classes que mudam de contagem.
        for pid, (classe, _) in TOPOLOGIA.items():
            c_pre[self.pre_rows[pid]['classificacao']] -= 1
            c_pre[classe] += 1
        self.assertEqual(c['M2_ALTA_CONFIANCA'], c_pre['M2_ALTA_CONFIANCA'] - movidos)
        self.assertEqual(c['COERENTE'], c_pre['COERENTE'] + movidos)
        self.assertEqual({k: v for k, v in c.items() if k not in ('M2_ALTA_CONFIANCA', 'COERENTE')},
                         {k: v for k, v in c_pre.items() if k not in ('M2_ALTA_CONFIANCA', 'COERENTE')})
        self.assertGreaterEqual(movidos, len(M2_GABARITO))        # o L0 (canário) já foi aplicado

    # ------------------------------------------------------------ A) gabaritos M2
    def test_gabaritos_m2(self):
        # A regra sobre o estado PRE-L0 (fixture): os 11 casos humanos são M2 no trecho antigo.
        for pid, (via, atual, correto) in M2_GABARITO.items():
            r = self.pre_rows[pid]
            with self.subTest(pid=pid):
                self.assertEqual(r['via'], via)
                self.assertEqual(r['trecho_atual'], ' -> '.join(atual))
                self.assertEqual(r['trecho_proposto'], ' -> '.join(correto))
                self.assertEqual(r['classificacao'], 'M2_ALTA_CONFIANCA')
                self.assertEqual(r['acao'], audit.ACTION_MOVE_SEGMENT)
                self.assertEqual(r['lado_quarteirao'], r['lado_irmaos'])

    def test_gabaritos_m2_na_base_oficial(self):
        # Base oficial (L0 aplicado): os 11 casos humanos estão no trecho confirmado.
        for pid, (via, atual, correto) in M2_GABARITO.items():
            r = self.rows[pid]
            with self.subTest(pid=pid):
                self.assertEqual(r['via'], via)
                self.assertEqual(r['trecho_atual'], ' -> '.join(correto))
                self.assertEqual(r['trecho_proposto'], ' -> '.join(correto))
                self.assertEqual(r['classificacao'], 'COERENTE')
                self.assertEqual(r['acao'], audit.ACTION_NONE)

    # ------------------------------------------------------------ B) gabaritos M1
    def test_gabaritos_m1_aplicados(self):
        # Base atual (pós-Etapa B): cada um no seu cruzamento, sem ação pendente.
        for pid, anchor in M1_GABARITO.items():
            r = self.rows[pid]
            with self.subTest(pid=pid):
                self.assertIn(pid, self.human['t_aplicado'])
                self.assertEqual(r['classificacao'], 'COERENTE_CRUZAMENTO')
                self.assertEqual(r['acao'], audit.ACTION_NONE)
                self.assertEqual(r['ancora'], anchor)
                self.assertEqual(self.src.xy(pid), self.src.xy(anchor))

    def test_m1_estado_anterior_reconstruido(self):
        old = with_state(self.src, M1_ANTES_ETAPA_B)
        confirmed = {'t_confirmado': set(M1_GABARITO), 't_aplicado': set()}
        empty = {'t_confirmado': set(), 't_aplicado': set()}
        for pid, anchor in M1_GABARITO.items():
            d = rule.decide(old, pid)
            with self.subTest(pid=pid):
                # a estrutura sozinha conclui só "fim de via", sem corredor
                self.assertEqual(d.structural_class, rule.S_FIM_DE_VIA)
                self.assertFalse(d.corridor_evidence)
                # com a validação humana: o candidato que a Etapa B aplicou
                r = audit.audit_point(old, pid, confirmed)
                self.assertEqual(r['classificacao'], 'M1_T_REAL_CONFIRMADO')
                self.assertEqual(r['acao'], audit.ACTION_MOVE_CROSSING)
                self.assertEqual(r['posicao_proposta'], audit._fmt_xy(old.xy(anchor)))
                proposed = [e.split(' via ') for e in r['arestas_propostas'].split(' | ')]
                self.assertEqual({end for end, _ in proposed}, {anchor})
                n = old.nodes[anchor]
                self.assertEqual(sorted(v.split(' peso ')[0] for _, v in proposed), sorted([n['rua'], n['avenida']]))
                self.assertTrue(all(v.endswith(' peso 1') for _, v in proposed))
                # sem a validação humana: nunca promovido
                r = audit.audit_point(old, pid, empty)
                self.assertEqual(r['classificacao'], 'M1_INDETERMINADO')
                self.assertEqual(r['acao'], audit.ACTION_REVIEW)
                # registro atual ("já aplicado") + base regredida = conflito, não silêncio
                r = audit.audit_point(old, pid, self.human)
                self.assertEqual(r['classificacao'], 'CONFLITO_VALIDACAO_HUMANA')

    def test_gp6_pa0539_nao_e_automatizado(self):
        r = self.rows['P|PA0539']
        self.assertNotIn(r['classificacao'], ('M1_T_REAL_CONFIRMADO',))
        self.assertEqual(r['acao'], audit.ACTION_REVIEW)

    def test_validacao_humana_contraditoria_vira_conflito(self):
        human = {'t_confirmado': {'P|PA0005'}, 't_aplicado': set()}
        r = audit.audit_point(self.src, 'P|PA0005', human)
        self.assertEqual(r['classificacao'], 'CONFLITO_VALIDACAO_HUMANA')
        self.assertEqual(r['acao'], audit.ACTION_REVIEW)

    # ------------------------------------------------------------ C) GS
    def test_gs_atual_nao_muda(self):
        r = self.rows['P|PA0302']
        self.assertEqual(r['classificacao'], 'COERENTE_CRUZAMENTO')
        self.assertEqual(r['acao'], audit.ACTION_NONE)
        self.assertEqual(r['arestas_propostas'], '')

    def test_gs_antiga_e_detectada(self):
        # Reconstrói em memória o PA0302 antigo: (1117, 1665) no trecho Av G -> Av H.
        src = copy.deepcopy(self.src)
        src.nodes['P|PA0302'] = dict(src.nodes['P|PA0302'], x='1117.0', y='1665')
        src.edges = [e for e in src.edges if 'P|PA0302' not in (e['origem'], e['destino'])]
        src.edges += [
            dict(id='E0895', origem='P|PA0302', destino='X|Rua 8|Avenida G', peso='87.0', tipo='ACESSO', via='Rua 8', sentido='bidirecional'),
            dict(id='E0896', origem='P|PA0302', destino='X|Rua 8|Avenida H', peso='87.0', tipo='ACESSO', via='Rua 8', sentido='bidirecional'),
        ]
        src.adjacency = {}
        src.__post_init__()
        d = rule.decide(src, 'P|PA0302')
        self.assertEqual(d.structural_class, rule.S_FIM_DE_VIA)
        self.assertEqual(d.anchor, 'X|Rua 8|Avenida G')
        r = audit.audit_point(src, 'P|PA0302', self.human)
        self.assertNotEqual(r['classificacao'], 'COERENTE_CRUZAMENTO')
        self.assertNotEqual(r['acao'], audit.ACTION_NONE)

    # ------------------------------------------------------------ D) controles negativos
    def test_controles_negativos_nao_mudam(self):
        for pid in CONTROLES:
            r = self.rows[pid]
            with self.subTest(pid=pid):
                self.assertIn(r['classificacao'], ('COERENTE', 'COERENTE_CRUZAMENTO'))
                self.assertEqual(r['acao'], audit.ACTION_NONE)
                self.assertEqual(r['posicao_proposta'], '')

    def test_pa0299_e_m1_e_nunca_e_movido_automaticamente(self):
        for pid in M1_NAO_AUTOMATICO:
            r = self.rows[pid]
            with self.subTest(pid=pid):
                self.assertEqual(r['classificacao'], 'M1_CORREDOR_CURTO')
                self.assertEqual(r['acao'], audit.ACTION_REVIEW)
                self.assertEqual(r['arestas_propostas'], '')

    # ------------------------------------------------------------ E) barreiras
    def test_barreira_nao_gera_corredor(self):
        for r in self.rows.values():
            if r['classificacao'] in ('BARREIRA', 'M1_BARREIRA'):
                with self.subTest(pid=r['pa']):
                    self.assertEqual(r['acao'], audit.ACTION_REVIEW)
                    self.assertEqual(r['arestas_propostas'], '')

    def test_barreiras_conhecidas(self):
        barreira = {p for p, r in self.rows.items() if r['classificacao'] == 'BARREIRA'}
        self.assertEqual(barreira, {'P|PA0010', 'P|PA0241', 'P|PA0315', 'P|PA0353',
                                    'P|PA0666', 'P|PA0764', 'P|PA0786', 'P|PA0884'})
        m1b = {p for p, r in self.rows.items() if r['classificacao'] == 'M1_BARREIRA'}
        self.assertEqual(m1b, {'P|PA0077', 'P|PA0765'})

    # ------------------------------------------------------------ F) ambíguos
    def test_ambiguo_nao_vira_alteracao(self):
        for r in self.rows.values():
            if r['classificacao'] in ('AMBIGUO', 'SEM_EVIDENCIA', 'M2_VALIDAR', 'TRECHO_MULTISEGMENTO',
                                      'M1_CORREDOR_CURTO', 'M1_INDETERMINADO'):
                with self.subTest(pid=r['pa']):
                    self.assertEqual(r['acao'], audit.ACTION_REVIEW)

    # ------------------------------------------------------------ G) determinismo
    def test_duas_execucoes_identicas(self):
        a = audit.render(audit.run(self.src, self.human), 'json')
        b = audit.render(audit.run(sources.load(), audit.load_human()), 'json')
        self.assertEqual(a, b)

    # ------------------------------------------------------------ H) dry-run não escreve no projeto
    def test_cli_recusa_saida_dentro_do_projeto(self):
        target = os.path.join(sources.PROJECT_ROOT, 'tool', 'approach_audit', '_nao_deve_existir.csv')
        self.assertEqual(audit.main(['--format', 'csv', '--output', target]), 2)
        self.assertFalse(os.path.exists(target))

    def test_cli_saida_fora_do_projeto(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, 'audit.csv')
            self.assertEqual(audit.main(['--format', 'csv', '--output', out]), 0)
            with open(out, encoding='utf-8') as f:
                self.assertEqual(len(f.read().strip().splitlines()), 886)

    # --output: validação canônica. Os casos "dentro do projeto" chamam só
    # resolve_output (nunca main), para que nenhum teste chegue perto de abrir
    # um arquivo oficial para escrita.
    NOS = os.path.join(sources.ASSETS_DIR, 'nos.csv')

    def test_output_absoluto_dentro_recusado(self):
        self.assertIsNone(audit.resolve_output(self.NOS)[0])
        self.assertIsNone(audit.resolve_output(os.path.join(sources.PROJECT_ROOT, 'novo.csv'))[0])

    def test_output_relativo_dentro_recusado(self):
        rel = os.path.relpath(self.NOS, os.getcwd())
        self.assertFalse(os.path.isabs(rel))
        self.assertIsNone(audit.resolve_output(rel)[0])

    def test_output_com_pontos_dentro_recusado(self):
        tricky = os.path.join(sources.PROJECT_ROOT, 'tool', '..', 'assets', 'base_espacial', 'nos.csv')
        self.assertIsNone(audit.resolve_output(tricky)[0])
        outside_then_back = os.path.join(sources.PROJECT_ROOT, '..', os.path.basename(sources.PROJECT_ROOT), 'x.csv')
        self.assertIsNone(audit.resolve_output(outside_then_back)[0])

    def test_output_alias_8_3_recusado(self):
        if os.name != 'nt':
            self.skipTest('aliases 8.3 existem apenas no Windows')
        import ctypes
        buf = ctypes.create_unicode_buffer(1024)
        n = ctypes.windll.kernel32.GetShortPathNameW(self.NOS, buf, 1024)
        short = buf.value if n else ''
        if not short or os.path.normcase(short) == os.path.normcase(self.NOS):
            self.skipTest('volume sem nomes 8.3 para este caminho')
        self.assertTrue(os.path.samefile(short, self.NOS))
        target, reason = audit.resolve_output(short)
        self.assertIsNone(target, reason)
        # o diretório em 8.3 com arquivo novo também fica dentro do projeto
        self.assertIsNone(audit.resolve_output(os.path.join(os.path.dirname(short), 'novo.csv'))[0])

    def test_output_externo_existente_permitido(self):
        with tempfile.TemporaryDirectory() as tmp:
            existing = os.path.join(tmp, 'existe.csv')
            with open(existing, 'w', encoding='utf-8') as f:
                f.write('x')
            target, reason = audit.resolve_output(existing)
            self.assertIsNotNone(target, reason)

    def test_output_externo_inexistente_com_pai_valido_permitido(self):
        with tempfile.TemporaryDirectory() as tmp:
            target, reason = audit.resolve_output(os.path.join(tmp, 'novo.csv'))
            self.assertIsNotNone(target, reason)

    def test_output_falha_fechado(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(audit.resolve_output(os.path.join(tmp, 'nao_existe', 'x.csv'))[0])
            self.assertIsNone(audit.resolve_output(tmp)[0])          # diretório, não arquivo
        self.assertIsNone(audit.resolve_output('')[0])

    # ------------------------------------------------------------ perpendiculares (2+)
    def _decide_synthetic(self, perps, via='Rua 11'):
        """Ponto sintético SÓ em memória, numa cópia rasa das fontes."""
        src = copy.copy(self.src)
        src.pontos = dict(self.src.pontos)
        pid = 'P|SINTETICO'
        src.pontos[pid] = {'ID Ponto': 'SINTETICO', 'ID Expositor': 'EXP_SINTETICO', 'Expositor': 'SINTETICO',
                           'Rua': via, 'Avenida': ', '.join(perps), 'Lado do Stand': 'Sul (voltado para a %s)' % via,
                           'Quarteirão': ''}
        return rule.decide(src, pid)

    def test_perpendiculares_ordem_normal_e_invertida(self):
        a = self._decide_synthetic(['Avenida P', 'Avenida Q'])
        b = self._decide_synthetic(['Avenida Q', 'Avenida P'])
        self.assertEqual(a.structural_class, rule.S_TRECHO)
        self.assertEqual(a.proposed_segment, ('Avenida P', 'Avenida Q'))
        self.assertEqual((a.structural_class, a.proposed_segment, a.proposed_crossing_ids),
                         (b.structural_class, b.proposed_segment, b.proposed_crossing_ids))

    def test_perpendicular_intermediaria_nao_vira_trecho_simples(self):
        for perps in (['Avenida P', 'Avenida R', 'Avenida Q'], ['Avenida P', 'Avenida R']):
            d = self._decide_synthetic(perps)
            with self.subTest(perps=perps):
                self.assertEqual(d.structural_class, rule.S_MULTISEGMENTO)
                self.assertEqual(d.proposed_segment, ('Avenida P', 'Avenida R'))

    def test_perpendicular_duplicada_nao_vira_trecho_degenerado(self):
        d = self._decide_synthetic(['Avenida P', 'Avenida P'])
        self.assertEqual(d.structural_class, rule.S_REFERENCIA_INVALIDA)
        self.assertEqual(d.proposed_segment, ())

    def test_perpendicular_inexistente_e_conservadora(self):
        d = self._decide_synthetic(['Avenida P', 'Avenida INEXISTENTE'])
        self.assertEqual(d.structural_class, rule.S_SEM_EVIDENCIA)
        self.assertEqual(d.proposed_segment, ())

    # ------------------------------------------------------------ continuidade CORREDOR
    def _without_corridor(self, a, b, via, base=None):
        """Cópia em memória sem a aresta CORREDOR a–b da via (nada é gravado)."""
        base = base if base is not None else self.src
        src = copy.copy(base)
        src.edges = [e for e in base.edges
                     if not (e['tipo'] == 'CORREDOR' and e['via'] == via and {e['origem'], e['destino']} == {a, b})]
        self.assertEqual(len(src.edges), len(base.edges) - 1, 'corredor %s–%s não encontrado' % (a, b))
        src.adjacency, src.crossing_of = {}, {}
        src.__post_init__()
        return src

    def test_trecho_explicito_sem_corredor(self):
        src = self._without_corridor('X|Rua 8|Avenida G', 'X|Rua 7|Avenida G', 'Avenida G')
        r = audit.audit_point(src, 'P|PA0300', self.human)
        self.assertEqual(rule.decide(src, 'P|PA0300').structural_class, rule.S_SEM_CORREDOR)
        self.assertEqual(r['classificacao'], 'TRECHO_DIVERGENTE')
        self.assertEqual(r['acao'], audit.ACTION_REVIEW)

    def test_bloco_sem_corredor(self):
        self.assertEqual(rule.decide(self.src, 'P|PA0014').structural_class, rule.S_BLOCO)
        src = self._without_corridor('X|Rua 10|Avenida I', 'X|Rua 9|Avenida I', 'Avenida I')
        r = audit.audit_point(src, 'P|PA0014', self.human)
        self.assertNotEqual(r['classificacao'], 'COERENTE')
        self.assertEqual(r['acao'], audit.ACTION_REVIEW)

    def test_lado_sem_corredor(self):
        # coerente sem corredor não pode continuar coerente
        src = self._without_corridor('X|Rua 9|Avenida H', 'X|Rua 9|Avenida I', 'Rua 9')
        r = audit.audit_point(src, 'P|PA0005', self.human)
        self.assertNotEqual(r['classificacao'], 'COERENTE')
        self.assertEqual(r['acao'], audit.ACTION_REVIEW)
        # candidato M2 (estado PRE-L0) sem corredor no trecho proposto não pode virar movimento
        src = self._without_corridor('X|Rua 11|Avenida P', 'X|Rua 11|Avenida Q', 'Rua 11', base=self.pre_src)
        r = audit.audit_point(src, 'P|PA0001', self.human)
        self.assertNotEqual(r['acao'], audit.ACTION_MOVE_SEGMENT)
        self.assertEqual(r['acao'], audit.ACTION_REVIEW)

    def test_trecho_com_corredor_preservado_continua_normal(self):
        # PA0001 é M2 no estado PRE-L0 (fixture); PA0005/PA0014 são coerentes nos dois estados.
        src = self._without_corridor('X|Rua 8|Avenida G', 'X|Rua 7|Avenida G', 'Avenida G', base=self.pre_src)
        for pid, expected in (('P|PA0005', 'COERENTE'), ('P|PA0014', 'COERENTE'), ('P|PA0001', 'M2_ALTA_CONFIANCA')):
            with self.subTest(pid=pid):
                self.assertEqual(audit.audit_point(src, pid, self.human)['classificacao'], expected)

    def test_barreiras_existentes_continuam_explicadas_por_barreira_cadastrada(self):
        for pid, r in self.rows.items():
            if r['classificacao'] == 'BARREIRA':
                with self.subTest(pid=pid):
                    self.assertTrue(rule.decide(self.src, pid).barrier_ids)
        self.assertNotIn(self.rows['P|PA0064']['classificacao'], ('BARREIRA', 'M1_BARREIRA'))

    # ------------------------------------------------------------ I) sem trânsito indevido
    def test_propostas_ligam_somente_cruzamentos_adjacentes(self):
        for r in self.rows.values():
            if not r['arestas_propostas']:
                continue
            ends = [e.split(' via ')[0] for e in r['arestas_propostas'].split(' | ')]
            with self.subTest(pid=r['pa']):
                for end in ends:
                    self.assertEqual(self.src.nodes[end]['tipo'], 'CRUZAMENTO')
                if r['acao'] == audit.ACTION_MOVE_SEGMENT:
                    a, b = ends
                    self.assertTrue(self.src.corridor_linked(a, b, r['via']),
                                    'trecho proposto sem corredor direto (salta cruzamento ou barreira)')
                if r['acao'] == audit.ACTION_MOVE_CROSSING:
                    self.assertEqual(set(ends), {r['ancora']})
                    vias = [e.split(' via ')[1].split(' peso ')[0] for e in r['arestas_propostas'].split(' | ')]
                    n = self.src.nodes[r['ancora']]
                    self.assertEqual(sorted(vias), sorted([n['rua'], n['avenida']]))

    # ------------------------------------------------------------ J) sem hardcode
    def test_regra_sem_nome_ou_id_de_expositor(self):
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'rule.py')
        with open(path, encoding='utf-8') as f:
            code = f.read()
        self.assertIsNone(re.search(r'PA\d{4}|EXP\d{3}', code))
        for e in self.src.expositores.values():
            name = str(e['Expositor']).strip()
            if len(name) >= 4:
                self.assertNotIn(name, code, name)

    def test_regra_independe_do_nome_do_expositor(self):
        # Renomeia de forma consistente (PONTOS_APROXIMACAO e ORDEM_QUARTEIRAO) todos
        # os expositores dos gabaritos: o trecho proposto não pode mudar.
        src = copy.deepcopy(self.src)
        targets = {src.pontos[p]['Expositor'] for p in list(M2_GABARITO) + list(M1_GABARITO)}
        alias = {name: 'EXPOSITOR_ANONIMO_%02d' % i for i, name in enumerate(sorted(targets))}
        for p in src.pontos.values():
            if p['Expositor'] in alias:
                p['Expositor'] = alias[p['Expositor']]
        for q in src.ordem:
            seq = [s.strip() for s in str(q.get('Ordem (Oeste → Leste)') or '').split('→')]
            q['Ordem (Oeste → Leste)'] = ' → '.join(alias.get(s, s) for s in seq)
        for pid in list(M2_GABARITO) + list(M1_GABARITO):
            a, b = rule.decide(self.src, pid), rule.decide(src, pid)
            with self.subTest(pid=pid):
                self.assertEqual(a.proposed_segment, b.proposed_segment)
                self.assertEqual(a.structural_class, b.structural_class)

    def test_regra_nao_le_estado_atual_do_ponto(self):
        # Coordenada e arestas do PA atual trocadas por lixo: a decisão estrutural não muda.
        src = copy.deepcopy(self.src)
        for pid in list(M2_GABARITO) + list(M1_GABARITO):
            src.nodes[pid] = dict(src.nodes[pid], x='0', y='0')
        src.edges = [e for e in src.edges if e['tipo'] != 'ACESSO']
        src.adjacency = {}
        src.__post_init__()
        for pid in list(M2_GABARITO) + list(M1_GABARITO):
            a, b = rule.decide(self.src, pid), rule.decide(src, pid)
            with self.subTest(pid=pid):
                self.assertEqual((a.structural_class, a.proposed_segment, a.side),
                                 (b.structural_class, b.proposed_segment, b.side))


if __name__ == '__main__':
    unittest.main()
