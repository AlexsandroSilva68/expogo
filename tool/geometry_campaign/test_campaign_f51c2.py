"""Testes da campanha F5.1C.2 (eixos do Anexo Oeste), encadeada sobre a F5.1C.1.

    python -m unittest discover -s tool/geometry_campaign -p "test_campaign_f51c2.py"

Escrevem só em cópias temporárias da baseline pós-M2 (do Git) com as campanhas
anteriores aplicadas; a working tree é só lida.
"""
from __future__ import annotations

import contextlib
import copy
import io
import json
import os
import shutil
import sys
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'approach_audit'))

import campaign as C  # noqa: E402
import conferir_apk as APK  # noqa: E402
import gerar_lote_f51c2 as G  # noqa: E402
import pos_m2_fixture as POS  # noqa: E402
import validar_planta as V  # noqa: E402
from test_campaign import HEADER_ONLY, fpath, sha, working_tree_hashes  # noqa: E402

MANIFEST = os.path.join(HERE, 'lote_f51c2.json')
F51C1 = os.path.join(HERE, 'lote_f51c1.json')
F51B1 = os.path.join(HERE, 'lote_f51b1.json')
F51B = os.path.join(HERE, 'lote_f51b.json')
F51A = os.path.join(HERE, 'lote_f51a.json')
M323B = os.path.join(HERE, 'lote_m323b.json')

RUA1 = ['X|Rua 1|Avenida D', 'X|Rua 1|Avenida E', 'X|Rua 1|Avenida F',
        'P|PA0287', 'P|PA0704', 'P|PA0747', 'P|PA0872']
RUA7 = ['X|Rua 7|Avenida %s' % a for a in 'ABCDEF'] + ['I|POI031'] + [
    'P|' + p for p in ('PA0395', 'PA0706', 'PA0486', 'PA0021', 'PA0698', 'PA0068', 'PA0426', 'PA0200',
                       'PA0788', 'PA0524', 'PA0763', 'PA0078')]
RUA9 = ['X|Rua 9|Avenida D', 'X|Rua 9|Avenida E', 'I|POI009', 'I|POI010', 'P|PA0794']
Y = {**{n: ('2820', '2795') for n in RUA1}, **{n: ('1826', '1808') for n in RUA7},
     **{n: ('1411', '1380') for n in RUA9}}
DEGRAUS = {'E0155': [[800, 1826]], 'E0656': [[800, 1826]], 'E0893': [[800, 1826]], 'E1983': [[800, 1826]],
           'E0024': [[1030, 1380]], 'E1874': [[1030, 1380]]}
FOOD_TRUCK = (280, 1406, 663, 1571)   # bloco sul do Food Truck Park (branco na planta)


def baseline_copy() -> str:
    """Pós-M2 (do Git) + traçado vazio + M3.2.3B + F5.1A + F5.1B + F5.1B.1 + F5.1C.1."""
    root = POS.make_copy()
    with open(fpath(root, C.GEOMETRIA), 'wb') as f:
        f.write(HEADER_ONLY)
    for m in (M323B, F51A, F51B, F51B1, F51C1):
        C.commit(C.prepare(C.load_manifest(m), root, 'apply'))
    return root


def all_bytes(root) -> dict:
    return {rel: open(fpath(root, rel), 'rb').read() for rel in C.ALL_FILES}


def amostras(pts):
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        n = int(abs(bx - ax) + abs(by - ay))
        for k in range(n + 1):
            yield round(ax + (bx - ax) * k / max(n, 1)), round(ay + (by - ay) * k / max(n, 1))


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.wt = working_tree_hashes()
        cls.man = C.load_manifest(MANIFEST)
        cls.f51c1 = C.load_manifest(F51C1)

    @classmethod
    def tearDownClass(cls):
        assert working_tree_hashes() == cls.wt, 'WORKING TREE ALTERADA POR TESTE'

    def setUp(self):
        self.root = baseline_copy()
        self.addCleanup(shutil.rmtree, self.root, True)

    def applied_copy(self):
        C.commit(C.prepare(self.man, self.root, 'apply'))
        return self.root

    def base(self, root=None):
        return C.parse(C.read_files(root or self.root))

    def mutated(self, mut):
        m = copy.deepcopy(self.man)
        mut(m)
        return m

    def aresta(self, m, eid):
        return next(e for e in m['arestas'] if e['id'] == eid)


# ---------------------------------------------------------------------------
class Manifesto(Base):
    def test_completo_e_coerente(self):
        m = self.man
        self.assertEqual(m['campanha'], 'F5.1C.2')
        self.assertEqual(m['baseline']['campanha_anterior'], 'F5.1C.1')
        self.assertEqual(m['baseline']['sha256'], self.f51c1['saida']['sha256'])
        self.assertIs(m['referencias_intactas'], True)
        self.assertNotIn('referencias_alteradas', m)
        self.assertEqual(m['saida']['sha256'][C.REFERENCIAS], m['baseline']['sha256'][C.REFERENCIAS])
        self.assertEqual(m['contagens'], {
            'pois': 3, 'cruzamentos': 11, 'pontos_aproximacao': 17, 'arestas_incidentes': 97,
            'pesos_alterados': 49, 'pesos_corredor': 12, 'pesos_acesso': 37, 'arestas_com_geometria': 7,
            'arestas_removidas': 1, 'arestas_adicionadas': 1})

    def test_escopo_fechado(self):
        # Só os três eixos e o que coincide com eles. Nada de C.3/C.4.
        self.assertEqual({n['id'] for n in self.man['nos']}, set(Y))
        self.assertEqual([e['id'] for e in self.man['arestas_removidas']], ['E2122'])
        self.assertEqual([e['id'] for e in self.man['arestas_adicionadas']], ['E2142'])
        self.assertNotIn('nos_adicionados', self.man)
        self.assertNotIn('nos_removidos', self.man)
        self.assertNotIn('desempilhados', self.man)
        for n in self.man['nos']:
            self.assertFalse({'x_antes', 'lado_antes'} & set(n), n['id'])   # só y
        # Fronteiras com o pavilhão e PAs fora do eixo: parados.
        for nid in ('X|Rua 7|Avenida G', 'X|Rua 9|Avenida G', 'P|PA0790', 'P|PA0764', 'P|PA0069', 'P|PA0202',
                    'P|PA0182', 'P|PA0301', 'P|PA0849', 'I|POI029', 'I|POI030'):
            self.assertNotIn(nid, Y)

    def test_eixos_e_degraus_declarados(self):
        for n in self.man['nos']:
            self.assertEqual((float(n['y_antes']), float(n['y_depois'])),
                             tuple(map(float, Y[n['id']])), n['id'])
        geo = {e['id']: e['geometria'] for e in self.man['arestas'] if e['geometria']}
        self.assertEqual(geo, DEGRAUS)
        self.assertEqual(self.man['arestas_adicionadas'][0]['geometria'], [[387, 2795]])

    def test_pesos_chave(self):
        pesos = {e['id']: (e['peso_antes'], e['peso_depois']) for e in self.man['arestas']}
        self.assertEqual(pesos['E0186'], ('415', '428'))       # Food Truck Park, preservada
        self.assertEqual(pesos['E1866'], ('207.5', '238.5'))   # LILY: só o peso
        self.assertEqual(pesos['E0024'], ('381', '412'))
        self.assertEqual(pesos['E0155'], ('230', '248'))
        self.assertEqual(pesos['E0180'], ('90', '65'))
        linha = self.man['arestas_adicionadas'][0]['linha']
        self.assertEqual(linha, {'id': 'E2142', 'origem': 'I|POI029', 'destino': 'X|Rua 1|Avenida D', 'peso': '143',
                                 'tipo': 'ACESSO_POI', 'via': 'Rua 1', 'sentido': 'bidirecional'})
        self.assertEqual(self.man['arestas_removidas'][0]['linha']['peso'], '123')
        self.assertEqual(sorted(e['id'] for e in self.man['arestas_incidentes_peso_mantido']),
                         ['E2103', 'E2104', 'E2105', 'E2106', 'E2125', 'E2126', 'E2127'])

    def test_protecao_so_libera_a_e1866(self):
        herdada = self.f51c1['protegidos']
        self.assertEqual(self.man['protegidos']['nos'], herdada['nos'])          # PA0790 continua protegido
        self.assertIn('P|PA0790', self.man['protegidos']['nos'])
        self.assertEqual(set(herdada['arestas']) - set(self.man['protegidos']['arestas']), {'E1866'})
        for eid in self.man['protegidos']['arestas']:
            self.assertEqual(self.man['protegidos']['arestas'][eid], herdada['arestas'][eid])
        ident = self.aresta(self.man, 'E1866')['identidade']
        self.assertEqual({k: herdada['arestas']['E1866'][k] for k in C.EDGE_IDENTITY}, ident)
        self.assertNotIn('protegidos_movidos', self.man)
        # A liberação é uma suspensão pontual declarada, não uma saída da lista.
        (s,) = self.man['protecao_suspensa']
        self.assertEqual(s['id'], 'E1866')
        self.assertEqual(s['antes'], herdada['arestas']['E1866'])
        self.assertEqual(s['depois'], {**s['antes'], 'peso': '238.5'})

    def test_gerador_reproduz_o_manifesto(self):
        with open(MANIFEST, encoding='utf-8') as f:
            esperado = json.load(f)
        self.assertEqual(G.gerar(self.root), esperado)
        self.assertEqual(G.gerar(C.PROJECT_ROOT), esperado)


class Derivacao(Base):
    def assert_derive_recusa(self, mut, padrao):
        with self.assertRaisesRegex(C.CampaignError, padrao):
            C.derive(self.mutated(mut), self.base())

    def test_derivacao_recalcula_tudo(self):
        self.assertEqual(C.derive(self.man, self.base())['contagens'], self.man['contagens'])

    def test_peso_errado_recusado(self):
        self.assert_derive_recusa(lambda m: self.aresta(m, 'E0186').update(peso_depois='427'), 'L1 recalculado')

    def test_degrau_sem_tracado_vira_diagonal(self):
        for eid in ('E0155', 'E0024'):
            with self.subTest(eid=eid):
                self.assert_derive_recusa(lambda m: self.aresta(m, eid).update(geometria=[]), 'diagonal')

    def test_ponto_coincidente_deixado_para_tras(self):
        # PA0068 (EMPÓRIO) coincide com PA0426/PA0200: não pode ficar em 1826.
        self.assert_derive_recusa(lambda m: m.update(nos=[n for n in m['nos'] if n['id'] != 'P|PA0068']),
                                  'coincide|incidentes')

    def test_e2142_com_peso_da_e2122_recusada(self):
        self.assert_derive_recusa(lambda m: m['arestas_adicionadas'][0]['linha'].update(peso='123'),
                                  'L1 recalculado')

    def test_e2142_sem_tracado_recusada(self):
        self.assert_derive_recusa(lambda m: m['arestas_adicionadas'][0].update(geometria=[]), 'diagonal')

    def test_e2122_sem_remover_recusada(self):
        # A E2122 é diagonal e fora de L1: acompanhar o eixo sem trocá-la é recusado.
        def mut(m):
            m['arestas_removidas'] = []
            m['arestas_adicionadas'] = []
        with self.assertRaises(C.CampaignError):
            C.derive(self.mutated(mut), self.base())

    def test_e1866_mantida_protegida_recusada(self):
        m = self.mutated(lambda m: m['protegidos']['arestas'].update(
            {'E1866': self.f51c1['protegidos']['arestas']['E1866']}))
        with self.assertRaisesRegex(C.CampaignError, 'protegida'):
            C.validate_manifest(m)

    def test_referencias_intactas_com_hash_diferente_recusada(self):
        m = self.mutated(lambda m: m['saida']['sha256'].update({C.REFERENCIAS: '0' * 64}))
        with self.assertRaisesRegex(C.CampaignError, 'mesmo hash'):
            C.validate_manifest(m)

    def test_referencias_intactas_e_alteradas_exclusivas(self):
        m = self.mutated(lambda m: m.update(referencias_alteradas=[
            {'id': 'P|PA0068', 'lado_antes': 'a', 'lado_depois': 'b', 'justificativa': 'x'}]))
        with self.assertRaisesRegex(C.CampaignError, 'exclusivas'):
            C.validate_manifest(m)

    def test_sem_referencias_intactas_cobre_so_tres(self):
        m = self.mutated(lambda m: m.pop('referencias_intactas'))
        with self.assertRaisesRegex(C.CampaignError, 'cobrir exatamente'):
            C.validate_manifest(m)


class ApplyRevert(Base):
    def test_apply_produz_a_saida_do_manifesto(self):
        self.applied_copy()
        self.assertEqual({rel: sha(fpath(self.root, rel)) for rel in C.ALL_FILES}, self.man['saida']['sha256'])
        self.assertEqual(C.status(self.man, self.root), C.APLICADO)
        self.assertEqual(C.residues(self.root), [])

    def test_resultado(self):
        antes = self.base()
        refs = open(fpath(self.root, C.REFERENCIAS), 'rb').read()
        self.applied_copy()
        depois = self.base()
        self.assertEqual((len(depois.nodes), len(depois.edges)), (1100, 2112))
        self.assertEqual(set(antes.edges) - set(depois.edges), {'E2122'})
        self.assertEqual(set(depois.edges) - set(antes.edges), {'E2142'})
        self.assertEqual(list(depois.edges), sorted(depois.edges))
        self.assertEqual(open(fpath(self.root, C.REFERENCIAS), 'rb').read(), refs)
        for nid, row in antes.nodes.items():
            novo = depois.nodes[nid]
            if nid in Y:
                self.assertEqual({k: v for k, v in row.items() if k != 'y'},
                                 {k: v for k, v in novo.items() if k != 'y'}, nid)
                self.assertEqual(float(novo['y']), float(Y[nid][1]), nid)
            else:
                self.assertEqual(row, novo, nid)
        # Cruzamentos selecionáveis: os mesmos 163.
        sel = {k for k, n in depois.nodes.items() if n['tipo'] == 'CRUZAMENTO' and n['rua'] and n['avenida']}
        self.assertEqual(len(sel), 163)
        # Toda aresta continua bidirecional e liga nós existentes.
        for e in depois.edges.values():
            self.assertEqual(e['sentido'], 'bidirecional')
            self.assertIn(e['origem'], depois.nodes)
            self.assertIn(e['destino'], depois.nodes)

    def test_pesos_l1_e_ortogonais_no_resultado(self):
        self.applied_copy()
        base, geo = V.carregar(self.root)
        tocadas = ({e['id'] for e in self.man['arestas']} | {'E2142'}
                   | {e['id'] for e in self.man['arestas_incidentes_sem_alteracao']})
        for eid in tocadas:
            pts = V.percurso(base, geo, eid)
            with self.subTest(eid=eid):
                self.assertTrue(C.orthogonal(pts), pts)
                self.assertEqual(round(C.l1(pts), 1), float(base.edges[eid]['peso']))

    def test_reaplicacao_e_revert_sem_aplicacao_recusados(self):
        with self.assertRaisesRegex(C.CampaignError, 'não está aplicada'):
            C.prepare(self.man, self.root, 'revert')
        self.applied_copy()
        with self.assertRaisesRegex(C.CampaignError, 'já aplicada'):
            C.prepare(self.man, self.root, 'apply')

    def test_apply_revert_volta_byte_a_byte_a_f51c1(self):
        original = all_bytes(self.root)
        self.applied_copy()
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(all_bytes(self.root), original)
        self.assertEqual({rel: sha(fpath(self.root, rel)) for rel in C.ALL_FILES}, self.f51c1['saida']['sha256'])

    def test_cadeia_completa_volta_ao_pos_m2(self):
        self.applied_copy()
        for m in (MANIFEST, F51C1, F51B1, F51B, F51A, M323B):
            C.commit(C.prepare(C.load_manifest(m), self.root, 'revert'))
        self.assertEqual(sha(fpath(self.root, C.NOS)), POS.POS_M2_SHA256[C.NOS])
        self.assertEqual(sha(fpath(self.root, C.ARESTAS)), POS.POS_M2_SHA256[C.ARESTAS])
        self.assertEqual(open(fpath(self.root, C.GEOMETRIA), 'rb').read(), HEADER_ONLY)

    def test_campanha_anterior_nao_reverte_por_baixo(self):
        self.applied_copy()
        with self.assertRaises(C.CampaignError):
            C.prepare(self.f51c1, self.root, 'revert')

    def test_referencias_adulteradas_recusadas(self):
        self.applied_copy()
        with open(fpath(self.root, C.REFERENCIAS), 'ab') as f:
            f.write(b'\r\n')
        with self.assertRaises(C.CampaignError):
            C.prepare(self.man, self.root, 'revert')

    def test_reverter_ate_reconstroi_em_memoria(self):
        self.applied_copy()
        b = C.reverter_ate(self.base(), self.f51c1['saida']['sha256'])
        self.assertEqual(b.hashes_of(C.ALL_FILES), self.f51c1['saida']['sha256'])


class BaseOperacional(Base):
    """A working tree é pós-M2 + M3.2.3B + F5.1A + F5.1B + F5.1B.1 + F5.1C.1 + F5.1C.2 (só leitura)."""

    def test_working_tree_e_a_cadeia_ate_f51c2(self):
        self.applied_copy()
        for rel in C.ALL_FILES:
            with self.subTest(rel=rel):
                self.assertEqual(sha(fpath(self.root, rel)), sha(fpath(C.PROJECT_ROOT, rel)))
        self.assertEqual(C.status(self.man, C.PROJECT_ROOT), C.APLICADO)

    def test_validate_da_working_tree(self):
        r = C.validate(self.man, C.PROJECT_ROOT)
        self.assertEqual(r['estado'], C.APLICADO)
        self.assertEqual(r['contagens'], self.man['contagens'])

    def test_working_tree_sem_residuo(self):
        self.assertEqual(C.residues(C.PROJECT_ROOT), [])

    def test_passagem_do_food_truck_preservada(self):
        base = C.parse(C.read_files(C.PROJECT_ROOT))
        e = base.edges['E0186']
        self.assertEqual((e['origem'], e['destino'], e['peso'], e['tipo'], e['via'], e['sentido']),
                         ('X|Rua 7|Avenida D', 'X|Rua 9|Avenida D', '428', 'CORREDOR', 'Avenida D', 'bidirecional'))
        self.assertEqual({k: base.nodes[k]['x'] for k in ('X|Rua 7|Avenida D', 'X|Rua 9|Avenida D')},
                         {'X|Rua 7|Avenida D': '510', 'X|Rua 9|Avenida D': '510'})

    def test_apk_da_working_tree_certifica_com_o_manifesto_padrao(self):
        path = os.path.join(self.root, 'teste.apk')
        with zipfile.ZipFile(path, 'w') as z:
            for rel in C.ALL_FILES:
                z.writestr(APK.PREFIXO + rel, open(fpath(C.PROJECT_ROOT, rel), 'rb').read())
        self.assertEqual(APK.conferir(path, MANIFEST), [])
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(APK.main([path]), 0)              # padrão: lote_f51c2.json
            self.assertEqual(APK.main([path, '--manifesto', F51C1]), 1)


class ProtecaoE1866(Base):
    """Exceção pontual da E1866 (LILY DESIGN): suspensa só na F5.1C.2, para o
    peso 207,5 -> 238,5; a proteção volta nas campanhas seguintes com o
    snapshot depois, e alterá-la de novo exige nova autorização explícita."""

    def sucessora(self, protegidos_arestas=None, arestas=(), suspensa=None):
        """Manifesto hipotético encadeado sobre a F5.1C.2 (só o que a cadeia de
        proteção lê)."""
        herdada = C.inherited_protection(self.sucessora_vazia())
        m = self.sucessora_vazia()
        m['protegidos'] = {'nos': dict(herdada['nos']),
                           'arestas': dict(herdada['arestas'] if protegidos_arestas is None else protegidos_arestas)}
        m['arestas'] = list(arestas)
        if suspensa is not None:
            m['protecao_suspensa'] = suspensa
        return m

    def sucessora_vazia(self):
        return {'campanha': 'F5.1C.3-HIPOTETICA',
                'baseline': {'campanha_anterior': 'F5.1C.2', 'sha256': dict(self.man['saida']['sha256'])},
                'protegidos': {'nos': {}, 'arestas': {}}, 'nos': [], 'arestas': [],
                'arestas_incidentes_sem_alteracao': []}

    def linha_aplicada(self):
        self.applied_copy()
        return self.base().edges['E1866']

    def test_excecao_pontual_autorizada(self):
        # A C.2 aplica a mudança autorizada: só o peso, mesma identidade.
        antes = self.base().edges['E1866']
        depois = self.linha_aplicada()
        self.assertEqual({k: v for k, v in antes.items() if k != 'peso'},
                         {k: v for k, v in depois.items() if k != 'peso'})
        self.assertEqual((antes['peso'], depois['peso']), ('207.5', '238.5'))
        self.assertEqual(self.base().nodes['P|PA0790'], C.parse(C.read_files(C.PROJECT_ROOT)).nodes['P|PA0790'])
        C.check_protection_chain(self.man)

    def test_protecao_restaurada_com_snapshot_depois(self):
        depois = self.linha_aplicada()
        herdada = C.inherited_protection(self.sucessora_vazia())
        self.assertEqual(herdada['arestas']['E1866'], depois)
        self.assertEqual(herdada['arestas']['E1866']['peso'], '238.5')
        self.assertEqual(C.restored_protection(self.sucessora_vazia()), {'E1866'})
        # As demais proteções herdadas da F5.1C.1 continuam iguais.
        outras = {k: v for k, v in herdada['arestas'].items() if k != 'E1866'}
        self.assertEqual(outras, {k: v for k, v in self.f51c1['protegidos']['arestas'].items() if k != 'E1866'})
        self.assertEqual(herdada['nos'], self.f51c1['protegidos']['nos'])

    def test_sucessora_que_mantem_a_protecao_passa(self):
        C.check_protection_chain(self.sucessora())

    def test_sucessora_com_snapshot_antigo_recusada(self):
        prot = dict(C.inherited_protection(self.sucessora_vazia())['arestas'])
        prot['E1866'] = self.f51c1['protegidos']['arestas']['E1866']    # peso 207.5
        with self.assertRaisesRegex(C.CampaignError, 'difere do herdado'):
            C.check_protection_chain(self.sucessora(protegidos_arestas=prot))

    def test_sucessora_que_altera_sem_autorizacao_recusada(self):
        # Tratar a aresta no delta (o que bastava para sair da lista) não basta
        # mais para a E1866: a proteção dela foi restaurada.
        prot = {k: v for k, v in C.inherited_protection(self.sucessora_vazia())['arestas'].items() if k != 'E1866'}
        alteracao = {'id': 'E1866', 'identidade': self.aresta(self.man, 'E1866')['identidade'],
                     'peso_antes': '238.5', 'peso_depois': '240.5', 'geometria': [], 'justificativa': 'x'}
        with self.assertRaisesRegex(C.CampaignError, 'proteção restaurada'):
            C.check_protection_chain(self.sucessora(protegidos_arestas=prot, arestas=[alteracao]))
        # Retirar da lista sem tratar também é recusado.
        with self.assertRaisesRegex(C.CampaignError, 'proteção restaurada'):
            C.check_protection_chain(self.sucessora(protegidos_arestas=prot))

    def test_sucessora_com_nova_autorizacao_explicita_passa(self):
        depois = C.inherited_protection(self.sucessora_vazia())['arestas']['E1866']
        prot = {k: v for k, v in C.inherited_protection(self.sucessora_vazia())['arestas'].items() if k != 'E1866'}
        nova = [{'id': 'E1866', 'antes': depois, 'depois': {**depois, 'peso': '240.5'}, 'justificativa': 'x'}]
        C.check_protection_chain(self.sucessora(protegidos_arestas=prot, suspensa=nova))
        # Autorização com "antes" que não é o snapshot herdado: recusada.
        velha = [{**nova[0], 'antes': self.f51c1['protegidos']['arestas']['E1866']}]
        with self.assertRaisesRegex(C.CampaignError, 'antes difere'):
            C.check_protection_chain(self.sucessora(protegidos_arestas=prot, suspensa=velha))

    def test_restauracao_se_propaga_pela_cadeia(self):
        # Uma C.3 que mantém a E1866 protegida entrega a restauração à C.4.
        c3 = self.sucessora()
        c3['saida'] = {'sha256': {**self.man['saida']['sha256'], C.NOS: 'f' * 64}}
        c4 = {'baseline': {'campanha_anterior': 'F5.1C.3-HIPOTETICA', 'sha256': dict(c3['saida']['sha256'])}}
        originais = C.known_manifests
        C.known_manifests = lambda: originais() + [c3]
        try:
            self.assertEqual(C.restored_protection(c4), {'E1866'})
            self.assertEqual(C.inherited_protection(c4)['arestas']['E1866']['peso'], '238.5')
        finally:
            C.known_manifests = originais

    def test_suspensao_mal_declarada_recusada(self):
        def com(mut):
            m = copy.deepcopy(self.man)
            mut(m['protecao_suspensa'][0])
            return m
        casos = [
            (lambda s: s['depois'].update(destino='X|Rua 9|Avenida D'), 'só o peso'),
            (lambda s: s['depois'].update(peso='240.5'), 'pesos diferem'),
            (lambda s: s.update(justificativa=' '), 'mal declarada'),
            (lambda s: s.update(id='E0186', antes={**s['antes'], 'id': 'E0186'},
                                depois={**s['depois'], 'id': 'E0186'}), 'identidade difere|pesos diferem'),
        ]
        for mut, padrao in casos:
            with self.subTest(padrao=padrao):
                with self.assertRaisesRegex(C.CampaignError, padrao):
                    C.validate_manifest(com(mut))

    def test_suspensao_de_aresta_nao_protegida_recusada(self):
        m = copy.deepcopy(self.man)
        e = next(a for a in m['arestas'] if a['id'] == 'E0186')
        linha = {'id': 'E0186', **{k: e['identidade'][k] for k in ('origem', 'destino')}, 'peso': '415',
                 **{k: e['identidade'][k] for k in ('tipo', 'via', 'sentido')}}
        m['protecao_suspensa'].append({'id': 'E0186', 'antes': linha, 'depois': {**linha, 'peso': '428'},
                                       'justificativa': 'x'})
        with self.assertRaisesRegex(C.CampaignError, 'não protegida'):
            C.check_protection_chain(m)

    def test_sem_a_declaracao_a_protecao_nao_voltaria(self):
        # Por que a chave existe: só tratar a E1866 (regra antiga) a tiraria da
        # cadeia de vez.
        m = copy.deepcopy(self.man)
        del m['protecao_suspensa']
        C.check_protection_chain(m)                       # a C.2 em si passaria...
        originais = C.known_manifests
        C.known_manifests = lambda: [x for x in originais() if x['campanha'] != 'F5.1C.2'] + [m]
        try:
            self.assertNotIn('E1866', C.inherited_protection(self.sucessora_vazia())['arestas'])  # ...e perderia a proteção
        finally:
            C.known_manifests = originais

    def test_apply_revert_byte_a_byte_com_a_suspensao(self):
        original = all_bytes(self.root)
        self.applied_copy()
        self.assertEqual(self.base().edges['E1866']['peso'], '238.5')
        C.commit(C.prepare(self.man, self.root, 'revert'))
        self.assertEqual(all_bytes(self.root), original)
        self.assertEqual(self.base().edges['E1866'], self.f51c1['protegidos']['arestas']['E1866'])


# ---------------------------------------------------------------------------
@unittest.skipUnless(V.planta_disponivel(), 'planta de referência local ausente (fora do git)')
class ContraAPlanta(Base):
    """Conferência local contra a planta oficial: só onde a PNG existe."""

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.planta = V.Planta()

    def piso(self, x, y):
        """Piso cinza claro (pavilhão 236-239, área externa 226-229). Mais
        estrito que ``Planta.classe``, que também aceita o cinza das linhas
        de parede e o lilás dos stands do anexo."""
        r, g, b = self.planta.px[x, y]
        return 212 <= min(r, g, b) <= 245 and max(r, g, b) - min(r, g, b) <= 8

    def faixa(self, x, y):
        """Faixa vertical de piso que contém (x, y)."""
        a = b = y
        while self.piso(x, a - 1):
            a -= 1
        while self.piso(x, b + 1):
            b += 1
        return a, b

    def test_eixos_no_centro_do_piso(self):
        # Rua 1 (x 560-760), Rua 7 (x 180-780) e Rua 9 do anexo (x 300-860), fora das colunas das avenidas.
        # Tolerância: 1 px; 3 px na Rua 9 entre ABCASA TALKS e CASA CLUBE
        # (piso 1355-1399, centro 1377 — 1380 é o centro do trecho do Food Truck).
        for y, xs, (a, b), tol in ((2795, (560, 610, 710, 760), (2783, 2808), 1),
                                   (1808, (200, 300, 450, 560, 600, 700, 760), (1791, 1825), 1),
                                   (1380, (300, 400, 560, 620), (1355, 1403), 1),
                                   (1380, (760, 820), (1355, 1403), 3)):
            for x in xs:
                with self.subTest(y=y, x=x):
                    lo, hi = self.faixa(x, y)
                    self.assertLessEqual(abs((lo + hi) / 2 - y), tol, (lo, hi))
                    self.assertGreaterEqual(lo, a - 2)
                    self.assertLessEqual(hi, b + 2)

    def test_eixos_antigos_fora_do_piso(self):
        self.assertTrue(all(self.planta.classe(x, 2820) == 'W' for x in range(560, 761, 20)))   # Sala VIP
        self.assertEqual(self.planta.classe(649, 2820), 'W')                                   # Rua 1 x E
        self.assertTrue(all(self.planta.classe(x, 1826) == 'D' for x in (200, 450, 700)))     # borda dos stands
        self.assertTrue(all(self.planta.classe(x, 1411) == 'W' for x in (300, 560, 760)))     # Food Truck / Casa Clube

    def test_rua9_passa_pela_abertura_da_parede(self):
        # Parede oeste do pavilhão em x 870-872: aberta só em y 1362-1398.
        self.assertFalse(any(self.piso(870, y) for y in range(1400, 1430)))   # fechada em 1411
        self.assertTrue(all(self.piso(870, y) for y in range(1362, 1399)))
        self.assertTrue(all(self.piso(x, 1380) for x in range(873, 1020)))

    def test_percursos_alterados_so_em_piso(self):
        self.applied_copy()
        base, geo = V.carregar(self.root)
        ids = set(DEGRAUS) | {'E2142', 'E0124', 'E0125', 'E0150', 'E0151', 'E0152', 'E0153', 'E0154', 'E0023'}
        for eid in sorted(ids):
            with self.subTest(eid=eid):
                for x, y in amostras(V.percurso(base, geo, eid)):
                    self.assertNotIn(self.planta.classe(x, y), ('S', 'W'), (eid, x, y))

    def test_food_truck_so_pela_avenida_d(self):
        """E0186 atravessa o bloco (passagem confirmada fisicamente pelo
        usuário) e entra nele pela Rua 9 e pela faixa da Avenida D — só."""
        self.applied_copy()
        base, geo = V.carregar(self.root)
        x0, y0, x1, y1 = FOOD_TRUCK
        pts = list(amostras(V.percurso(base, geo, 'E0186')))
        self.assertTrue(self.piso(510, 1380))                                   # Rua 9 x D no piso
        self.assertTrue(all(self.piso(x, 1600) for x in range(499, 532)))       # faixa da Avenida D
        for x, y in pts:
            if self.planta.classe(x, y) == 'W':
                self.assertTrue(x0 <= x <= x1 and y0 <= y <= y1, (x, y))           # só dentro do bloco

    def test_validador_sem_alertas_novos(self):
        antes = V.conferir(self.root, self.planta)
        fach_antes = V.conferir_fachadas(self.root, self.planta)
        self.applied_copy()
        depois = V.conferir(self.root, self.planta)
        fach = V.conferir_fachadas(self.root, self.planta)
        self.assertEqual(depois['sinalizadas'], antes['sinalizadas'])
        self.assertEqual(depois['sinalizadas'], {'E1621', 'E1859', 'E0350'})   # Rua 6 fantasma (C.3)
        self.assertEqual(max(depois['com_tracado'].values()), 0)
        # Os quatro pontos da Rua 1 deixam de estar dentro da Sala VIP.
        self.assertEqual(set(fach_antes['sem_fachada']) - set(fach['sem_fachada']),
                         {'P|PA0287', 'P|PA0704', 'P|PA0747', 'P|PA0872'})
        self.assertFalse(set(fach['sem_fachada']) - set(fach_antes['sem_fachada']))


if __name__ == '__main__':
    unittest.main()
