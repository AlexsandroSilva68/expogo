# Campanhas geométricas da base operacional

Ferramenta das correções físicas de corredor feitas depois do M2 (a partir do
M3.2.3B). **Não usa nem altera o `apply_m2.py`**, que é a campanha M2 histórica,
encerrada em pós-L3.

## Modelo

```
baseline pós-M2 (+ traçado vazio do M3.2.3A)  +  delta da campanha  =  base operacional
```

| Conceito | O que é | Onde |
|---|---|---|
| Baseline pós-M2 | estado histórico imutável, reconstruível | commit `af1e402`; `tool/approach_audit/pos_m2_fixture.py` |
| Manifesto da campanha | autoridade sobre o **delta** (só sobre ele) | `lote_m323b.json` |
| CSVs operacionais | artefato materializado que o app consome | `assets/base_espacial/` |
| SQLite | derivado dos CSVs na importação | app |

O `ExpoGo_Grafo.xlsx` é **referência histórica pós-M2**: a campanha não o lê nem o
escreve, e ele não espelha a base operacional.

`arestas_geometria.csv` é **gerado** pela campanha a partir do manifesto (cabeçalho
`id_aresta,ordem,x,y`, coordenada de imagem, pontos intermediários na ordem
origem → destino da aresta). Não é editado à mão; o app só o consome.

## Uso

```
python tool/geometry_campaign/campaign.py status   lote_m323b.json          # BASELINE | APLICADO
python tool/geometry_campaign/campaign.py validate lote_m323b.json          # estado + derivação completa
python tool/geometry_campaign/campaign.py apply    lote_m323b.json          # dry-run
python tool/geometry_campaign/campaign.py apply    lote_m323b.json --write  # grava
python tool/geometry_campaign/campaign.py revert   lote_m323b.json          # dry-run
python tool/geometry_campaign/campaign.py revert   lote_m323b.json --write  # grava
python tool/geometry_campaign/campaign.py recover                           # transação interrompida
```

Códigos de saída: 0 ok; 2 argumentos inválidos; 3 recusado (nada escrito por esta
chamada).

## Manifesto

Por registro, a identidade estrutural completa — nó: todos os campos menos `y`;
aresta: `origem`, `destino`, `tipo`, `via`, `sentido` (o `id` da aresta sozinho não
basta) —, valor antes e depois, traçado e justificativa. Além disso: as arestas
incidentes que **não** mudam de peso (auditadas), o snapshot dos nós e arestas
protegidos (retidos, PA0668, GS INTERNACIONAL, ZEIN, INTERPONTE), contagens,
convenção de coordenadas, regra do peso, evidências e os SHA-256 de entrada e saída
dos três CSVs.

## Garantias

- **Estado reconhecido por hash e por registro.** Só `BASELINE` (hashes de entrada
  e todos os registros no "antes") ou `APLICADO` (hashes de saída e todos no
  "depois"). Parcial, adulterado ou desconhecido é recusado, nomeando o motivo.
- **Apply** recusa reaplicação; **revert** recusa o que não for exatamente o estado
  posterior — antes de escrever, prova que cada campo autorizado está no valor
  "depois" e que nada mais difere da saída esperada.
- **Só campos autorizados mudam:** `y` dos nós e `peso` das arestas do manifesto, e o
  traçado gerado. As demais linhas são mantidas byte a byte (conferido).
- **Tudo o que é derivado é recalculado** a partir da baseline e das decisões
  primárias (novas coordenadas e traçados): conjunto de arestas incidentes, peso
  L1 de cada uma (no formato do valor anterior), ortogonalidade (nenhuma aresta
  incidente fica diagonal), contagens e hashes. Divergência do manifesto = recusa.
- A regra "peso = L1 do percurso físico" vale **só para as arestas da campanha**;
  não é imposta à base inteira.

## Transação e recuperação

Os três arquivos são trocados um a um (não é atômico entre arquivos):

1. temporários (`.m3tmp`) e backups (`.m3bak`) duráveis;
2. journal `assets/base_espacial/.m3transaction.json` em `PREPARED`, com os
   hashes antes/depois de cada arquivo;
3. troca de cada arquivo, conferindo antes que ele ainda é o "antes";
4. conferência do resultado, journal `COMMITTED`, limpeza.

Exceção tratada no meio → rollback imediato ao "antes". Processo interrompido →
qualquer comando seguinte recusa (resíduo) até `recover`:

- `PREPARED`: cada arquivo volta ao "antes" — só se estiver no "antes" (nada a
  fazer) ou no "depois" com backup íntegro; qualquer outro hash é **conflito**,
  nada é sobrescrito e o journal fica para intervenção humana;
- `COMMITTED`: confere que os três estão no "depois" e limpa;
- sem journal: remove só temporários/backups/lock (os oficiais não foram tocados).

Um lock (`.m3lock`, criação exclusiva) impede duas operações simultâneas. Lock
órfão sem processo: conferir `status` e remover o arquivo à mão. Resíduos do
`apply_m2` também bloqueiam a campanha (resolver com `apply_m2.py --recover`).

## Testes

```
python -m unittest discover -s tool/geometry_campaign -p "test_*.py" -v
```

Escrevem só em cópias temporárias da baseline pós-M2 (do Git); a working tree é só
lida, nos testes de integridade operacional (`pós-M2 + M3.2.3B = working tree` e
`revert(working tree) = pós-M2`).
