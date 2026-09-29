# approach_audit — auditoria determinística dos pontos de aproximação

Ferramenta de desenvolvimento (fora do runtime Flutter). **Somente dry-run:** não
existe modo de escrita na base.

## Por que existe

O `grafo.py` original, que deu coordenadas aos 885 pontos de aproximação, tinha
um desempate que escolhia sempre o trecho de coordenada menor (oeste nas ruas,
norte nas avenidas) quando a âncora do ponto era um cruzamento — sem consultar
de que lado o estande está. Isso gerou os casos M1 (a via termina na âncora do
lado do estande) e M2 (o trecho certo existe, mas o ponto foi para o vizinho).

Esta ferramenta refaz a **Decisão A** (em qual trecho ou cruzamento o ponto
deveria estar) a partir dos dados estruturais e mostra o diff contra a base
atual. A aplicação de correções é uma etapa separada, por classe autorizada.

## Uso

Python 3 com `openpyxl`. A partir da raiz do projeto:

```
python tool/approach_audit/audit.py                          # resumo por classe
python tool/approach_audit/audit.py --format table           # um ponto por linha
python tool/approach_audit/audit.py --only M2_ALTA_CONFIANCA --format table
python tool/approach_audit/audit.py --format csv --output C:/temp/audit.csv
python -m unittest discover -s tool/approach_audit -p "test_*.py" -v
```

`--output` recusa qualquer caminho dentro do projeto. A checagem é feita pela
localização canônica, antes de abrir o arquivo: resolve caminho relativo, `..`,
aliases 8.3 do Windows, symlinks e junctions (`realpath` estrito do diretório
pai e do próprio arquivo, se existir) e compara por identidade com os arquivos
oficiais protegidos. Na dúvida, recusa (diretório inexistente, destino que é
diretório, erro de resolução).

## Dados usados como evidência

- `VALIDADA.xlsx`: colunas Rua, Avenida, Lado do Stand e Quarteirão de cada
  ponto; Lado dos pontos **irmãos**; ORDEM_QUARTEIRAO; Endereço Corrigido.
- `POIs_Zonas_Barreiras.xlsx`: BARREIRAS.
- `nos.csv` / `arestas.csv`: somente cruzamentos e arestas CORREDOR (topologia
  das vias, não afetada pelo defeito).

## Dados que NÃO são evidência

Coordenada, arestas ACESSO e pesos atuais dos pontos de aproximação — produto
do gerador defeituoso. São lidos apenas por `audit.py` para montar o diff
(trecho atual × proposto). `rule.py` não os lê; um teste troca esses dados por
lixo e verifica que a decisão não muda. O Lado do Stand do **próprio** ponto
também não decide o lado.

## Classificação × aplicação

| Classe | Ação sugerida |
|---|---|
| COERENTE, COERENTE_CRUZAMENTO | NONE |
| M2_ALTA_CONFIANCA (2 evidências concordantes, expositor sem correção manual) | MOVE_SEGMENT_CANDIDATE |
| M1_T_REAL_CONFIRMADO (fim de via + validação humana) | MOVE_TO_CROSSING_CANDIDATE |
| M1_CORREDOR_CURTO, M1_INDETERMINADO, M1_BARREIRA, M2_VALIDAR, AMBIGUO, BARREIRA, TRECHO_MULTISEGMENTO, TRECHO_DIVERGENTE, SEM_EVIDENCIA, CONFLITO_VALIDACAO_HUMANA | REVIEW |

A ação é só sugestão: nada é aplicado. M1 e M2 pendentes continuam exigindo
decisão humana.

Validações estruturais aplicadas a todo trecho que sustenta um ponto:

- **Perpendiculares (2 ou mais):** todas precisam existir na via; duplicadas
  viram `TRECHO_DIVERGENTE`; a ordem é a da topologia (não a do texto); se as
  referências delimitam mais de um trecho, `TRECHO_MULTISEGMENTO`.
- **Continuidade:** TRECHO, BLOCO e LADO exigem aresta CORREDOR entre os dois
  cruzamentos. Sem corredor: `BARREIRA` se uma barreira cadastrada cobre o
  trecho inteiro; senão `TRECHO_DIVERGENTE`. Nunca coerente, nunca movido.

## Validações humanas

`validacoes_humanas.json` guarda as confirmações de T real feitas na planta.
Elas não são regra espacial: `rule.py` precisa concluir primeiro "fim de via
no lado do estande"; só então a confirmação promove o caso. Se a estrutura
contradisser a confirmação, o ponto vira `CONFLITO_VALIDACAO_HUMANA`.

## Fora desta fase

A posição dentro do trecho (`pos_fileira` e o fallback 0,5 do gerador original)
**não é corrigida**. O diff mostra a posição proposta com a fração histórica,
apenas para ilustrar. Pesos são custo geométrico relativo da planta — nunca metro.
