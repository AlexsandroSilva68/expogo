"""Leitura das fontes da base espacial — somente leitura.

Três grupos de dados, com papéis diferentes (ver README.md):

- **Evidência estrutural** (anterior às coordenadas dos pontos de aproximação):
  VALIDADA.xlsx (EXPOSITORES, PONTOS_APROXIMACAO, ORDEM_QUARTEIRAO) e
  POIs_Zonas_Barreiras.xlsx (BARREIRAS).
- **Topologia das vias**: cruzamentos e arestas CORREDOR de ``nos.csv`` /
  ``arestas.csv``. Não são produto do defeito investigado.
- **Estado atual dos pontos de aproximação** (coordenada, arestas ACESSO):
  produto do ``grafo.py`` defeituoso. Lido SOMENTE para montar o diff
  atual × proposto — nunca como evidência de onde o ponto deveria estar.

Nenhuma função deste módulo escreve em arquivo.
"""
from __future__ import annotations

import csv
import os
from dataclasses import dataclass, field

import openpyxl

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
ASSETS_DIR = os.path.join(PROJECT_ROOT, 'assets', 'base_espacial')
DOCS_DIR = os.path.join(PROJECT_ROOT, 'docs', 'base_espacial')

VALIDADA = 'ExpoGo_ABCasa_Base_Espacial_VALIDADA.xlsx'
BARREIRAS = 'ExpoGo_ABCasa_POIs_Zonas_Barreiras.xlsx'

# Arquivos oficiais que a ferramenta nunca pode alterar.
PROTECTED_FILES = (
    os.path.join(ASSETS_DIR, 'nos.csv'),
    os.path.join(ASSETS_DIR, 'arestas.csv'),
    os.path.join(DOCS_DIR, 'ExpoGo_Grafo.xlsx'),
)


def _xlsx_rows(path: str, sheet: str) -> list[dict]:
    wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    try:
        rows = wb[sheet].iter_rows(values_only=True)
        header = next(rows)
        return [
            {header[i]: row[i] for i in range(len(header)) if header[i]}
            for row in rows
            if any(v is not None for v in row)
        ]
    finally:
        wb.close()


def _csv_rows(path: str) -> list[dict]:
    # Parser com suporte a aspas: campos textuais contêm vírgulas.
    with open(path, encoding='utf-8-sig', newline='') as f:
        return list(csv.DictReader(f))


def split_vias(text) -> list[str]:
    """'Avenida O, Avenida P' -> ['Avenida O', 'Avenida P']."""
    return [p.strip() for p in str(text or '').split(',') if p.strip()]


@dataclass
class Sources:
    """Tudo o que a regra precisa, já indexado."""

    expositores: dict                 # ID -> linha de EXPOSITORES
    pontos: dict                      # 'P|PAxxxx' -> linha de PONTOS_APROXIMACAO
    ordem: list                       # linhas de ORDEM_QUARTEIRAO
    barreiras: list                   # linhas de BARREIRAS
    nodes: dict                       # id -> linha de nos.csv
    edges: list                       # linhas de arestas.csv
    crossing_of: dict = field(default_factory=dict)    # (rua, avenida) -> id
    adjacency: dict = field(default_factory=dict)      # id -> [(vizinho, via, tipo, peso, id_aresta)]

    def __post_init__(self):
        for n in self.nodes.values():
            # Cruzamento, para a auditoria, é rua x avenida. Um CRUZAMENTO só
            # com uma via é junção de circulação (F5.1B.1: a passagem NIX/CLEAN
            # com a Rua 14): não delimita trecho e é atravessado (ver
            # junction / corridor_linked / through_junctions).
            if n['tipo'] == 'CRUZAMENTO' and n['rua'] and n['avenida']:
                self.crossing_of[(n['rua'], n['avenida'])] = n['id']
        for e in self.edges:
            via = e['via'] or None
            self.adjacency.setdefault(e['origem'], []).append((e['destino'], via, e['tipo'], float(e['peso']), e['id']))
            self.adjacency.setdefault(e['destino'], []).append((e['origem'], via, e['tipo'], float(e['peso']), e['id']))

    # ---------------- topologia das vias (não afetada pelo defeito) ----------------
    def xy(self, node_id: str) -> tuple[float, float]:
        n = self.nodes[node_id]
        return float(n['x']), float(n['y'])

    def crossings_on(self, via: str) -> list[tuple[float, str, str]]:
        """Cruzamentos da via, ordenados pela coordenada ao longo dela:
        [(coordenada, via perpendicular, id do cruzamento)]. x para Rua,
        y (imagem, +y para baixo) para Avenida."""
        out = []
        for (rua, avenida), cid in self.crossing_of.items():
            x, y = self.xy(cid)
            if rua == via:
                out.append((x, avenida, cid))
            elif avenida == via:
                out.append((y, rua, cid))
        return sorted(out)

    def junction(self, node_id: str) -> bool:
        """Junção de circulação: CRUZAMENTO sem as duas vias cadastradas."""
        n = self.nodes.get(node_id)
        return bool(n) and n['tipo'] == 'CRUZAMENTO' and not (n['rua'] and n['avenida'])

    def through_junctions(self, start: str, via: str) -> set:
        """Cruzamentos (rua x avenida) alcançados a partir de [start] por
        arestas CORREDOR da [via], atravessando só junções."""
        seen, todo, out = {start}, [start], set()
        while todo:
            cur = todo.pop()
            for nb, v, tipo, _w, _id in self.adjacency.get(cur, []):
                if v != via or tipo != 'CORREDOR' or nb in seen:
                    continue
                seen.add(nb)
                if self.junction(nb):
                    todo.append(nb)
                elif nb in self.crossing_of.values():
                    out.add(nb)
        return out

    def corridor_linked(self, a: str, b: str, via: str) -> bool:
        """Existe CORREDOR na via ligando os dois cruzamentos (direto ou
        atravessando junções de circulação)?"""
        return b in self.through_junctions(a, via)

    # ---------------- estado atual do PA (somente para o diff) ----------------
    def current_access(self, pid: str) -> list[tuple[str, str, float, str]]:
        """Arestas atuais do PA: [(vizinho, via, peso, id)]. Uso exclusivo do diff."""
        return sorted((nb, v or '', w, eid) for nb, v, _t, w, eid in self.adjacency.get(pid, []))


def load(assets_dir: str = ASSETS_DIR, docs_dir: str = DOCS_DIR) -> Sources:
    exp = {e['ID']: e for e in _xlsx_rows(os.path.join(docs_dir, VALIDADA), 'EXPOSITORES')}
    pontos = {'P|' + p['ID Ponto']: p for p in _xlsx_rows(os.path.join(docs_dir, VALIDADA), 'PONTOS_APROXIMACAO')}
    ordem = _xlsx_rows(os.path.join(docs_dir, VALIDADA), 'ORDEM_QUARTEIRAO')
    barreiras = [b for b in _xlsx_rows(os.path.join(docs_dir, BARREIRAS), 'BARREIRAS') if b.get('Efeito')]
    nodes = {n['id']: n for n in _csv_rows(os.path.join(assets_dir, 'nos.csv'))}
    edges = _csv_rows(os.path.join(assets_dir, 'arestas.csv'))
    return Sources(exp, pontos, ordem, barreiras, nodes, edges)
