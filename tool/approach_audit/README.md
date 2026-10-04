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

## Aplicador dos M2 (`apply_m2.py`)

> **Campanha histórica, encerrada em pós-L3** (commit `af1e402`). Desde o
> M3.2.3B a base operacional é `pós-M2 + campanhas geométricas`
> (`tool/geometry_campaign/`), e o `apply_m2.py` não é usado sobre ela: o
> `--estado` da working tree recusa (estado misto), por desenho. A suíte
> histórica (`EstadoOficialVigente`) prova o pós-M2 sobre a fixture
> materializada do Git (`pos_m2_fixture.py`), sem ler a working tree e sem
> depender de revert do M3. Nada abaixo mudou.

`audit.py` continua somente leitura. A escrita dos M2 fica isolada em
`apply_m2.py`, que **não tem regra geométrica própria**: o trecho vem de
`rule.decide`; o aplicador só muda a representação do ponto.

```
python tool/approach_audit/apply_m2.py --estado                    # estado dos lotes
python tool/approach_audit/apply_m2.py --lote L0_CANARIO           # preview, NÃO escreve
python tool/approach_audit/apply_m2.py --lote L0_CANARIO --apply   # grava (só com autorização)
python tool/approach_audit/apply_m2.py --recover                   # resolve transação interrompida
```

- **Lotes** em `lotes_m2.json` (versionado): L0_CANARIO (11 gabaritos humanos),
  L1_RUAS (98), L2_AVENIDAS_C_M (85, contém PA0208 e PA0006), L3_AVENIDAS_N_R
  (46) e RETIDOS (PA0029, PA0790, PA0391, PA0309 — nunca aplicáveis). Para cada
  ponto o manifesto guarda os valores antes/depois; a ferramenta recalcula e
  exige igualdade. Não existe `--all`; `--apply` exige `--lote`.
- **Transformação M2 normal:** muda só `x` (Rua) ou `y` (Avenida) do ponto,
  com a mesma fração histórica (`pos_fileira` ou 0,5) e o mesmo arredondamento
  do gerador (`round(v, 1)`: 2302,25 → 2302,2). A aresta para o cruzamento
  compartilhado mantém ID/destino/via e recebe peso novo; a outra mantém ID/via
  e troca destino e peso. Nenhuma aresta é criada ou removida.
- **Estado por lote (sem hash global rígido):**
  - impressão digital de **todos** os registros com só os campos mutáveis
    mascarados (x ou y do ponto-alvo pela própria via; destino e peso das
    arestas-alvo, derivadas da base e conferidas com o manifesto) — qualquer
    outro campo, inclusive dos próprios alvos (sentido, origem, via, tipo, ID,
    rótulo, metadados), invalida a base;
  - fotografia das divergências CSV × XLSX pré-existentes com **posição e valor**
    (aba, ID, campo, valor CSV, valor XLSX) — não corrigidas, só preservadas;
  - cada lote PENDENTE/APLICADO pelo manifesto; o **pertencimento** de cada ponto
    é recalculado da base (via real da regra → `lot_of`) e os pontos de lotes
    aplicados são conferidos pela estrutura real, sem confiar no manifesto.
  L1 só depois do L0 aplicado, e assim por diante; estado misto aborta;
  reaplicar é recusado.
- **Fail-closed:** tudo é validado e calculado em memória (inclusive a
  reclassificação pela auditoria e a releitura dos bytes novos) antes de
  escrever.
- **Escrita transacional (não atômica):** os três arquivos são trocados um a um;
  não existe atomicidade multi-arquivo. O protocolo é recuperável:
  lock → conferência TOCTOU → temporários `.m2tmp` (fsync, hash do AFTER) →
  backups `.m2bak` (fsync, hash do BEFORE) → journal `.m2transaction.json`
  PREPARED → nova conferência → para cada arquivo: o **destino** ainda é o
  BEFORE? (senão CONFLICT) → troca → journal registra os substituídos → os três
  são AFTER? (senão CONFLICT) → journal COMMITTED → limpeza → libera o lock.
  Nenhum oficial é trocado antes do journal PREPARED; nenhum backup é apagado
  antes de ROLLED_BACK ou COMMITTED estar gravado.
  - **Lock e propriedade:** aplicação e `--recover` usam o mesmo lock. A exclusão
    é do sistema operacional (`msvcrt.locking` no Windows, `flock` no POSIX) sobre
    um byte do `.m2lock`, e o SO a libera quando o processo morre. Dono vivo =
    lock do SO ocupado → recusa sem tocar em nada. Lock órfão = dono registrado
    (pid, token, operação, horário) com o lock do SO livre. O critério não
    depende de PID, então reuso de PID não engana. Só o dono (mesmo token) limpa
    ou remove o lock; a limpeza de arquivos nunca apaga o lock. Um `.m2lock`
    **existente** só é assumido se os metadados forem válidos (schema fechado:
    `pid` inteiro > 0, `token` de 32 hex, `operacao` apply/recover, `criado`
    ISO). Lock vazio, JSON inválido ou fora do schema: não é assumido, alterado
    nem removido (intervenção manual).
  - **Fases do journal:** PREPARED, CONFLICT, ROLLED_BACK, COMMITTED. Schema
    fechado e validado estritamente: versão, ID da transação, lote aplicável
    (nunca RETIDOS), fase, exatamente os três oficiais na ordem, SHA-256
    hexadecimal real, temporário/backup iguais ao caminho derivado, lista de
    substituídos, registro de conflito só na fase CONFLICT, checksum. O journal é
    registro verificável: os caminhos usados nas operações são sempre derivados
    internamente, nunca lidos do JSON.
  - **Rollback de exceção tratada:** volta os três ao BEFORE a partir dos backups
    (temporário + `os.replace`, nunca escrita truncante), grava ROLLED_BACK e só
    então limpa. Vale também com zero trocas: com o journal PREPARED já gravado,
    os três são conferidos (todos BEFORE) e ROLLED_BACK é gravado antes de
    apagar qualquer backup.
  - **Classificação antes de cada restauração** (rollback e `--recover` usam a
    mesma função): hash atual == BEFORE → não escreve; == AFTER → restaura o
    backup validado; outro → UNKNOWN → CONFLICT, sem sobrescrever e sem continuar
    as restaurações seguintes (o registro de conflito lista os já restaurados).
  - **Recuperação de transação órfã (`--recover`):** a execução normal encontra
    o journal e recusa. `--recover` assume o lock órfão (dois recoveries: só um
    consegue) e, conforme a fase: PREPARED → restaura o BEFORE, grava
    ROLLED_BACK e limpa; ROLLED_BACK → confere BEFORE e só termina a limpeza;
    COMMITTED → confere AFTER e só termina a limpeza (nunca volta). A limpeza é
    retomável: crash no meio dela (ou da restauração) é resolvido por um novo
    `--recover`, porque backups só somem depois da fase durável.
  - **Conflito externo:** oficial com hash diferente do BEFORE e do AFTER é
    conteúdo desconhecido. Nunca é sobrescrito nem restaurado automaticamente: a
    fase vira CONFLICT (arquivo, hash esperado, hash observado, momento), e o
    arquivo conflitante, o journal e os backups ficam preservados. A resolução é
    manual; `--recover` só prossegue quando os três oficiais estiverem de novo em
    BEFORE ou AFTER.
  - **Recusas sem alterar nada:** journal corrompido ou inválido, backup
    ausente/adulterado em PREPARED, oficial em estado desconhecido, lock de
    processo vivo, resíduos ou lock órfão sem journal (estado inconsistente —
    pelo protocolo nenhum oficial foi trocado; conferir e remover manualmente).
  - **Limitações reais:** fsync de diretório não existe no Windows (ignorado);
    uma alteração externa entre a conferência do destino e o `os.replace`
    imediatamente seguinte não é detectável (janela de uma chamada de sistema) —
    o mesmo vale entre a classificação e a troca de cada restauração; crash entre
    criar o lock e registrar o dono deixa um lock vazio, tratado como inválido
    (intervenção manual); no Windows, se outro processo mantiver o `.m2lock`
    aberto durante toda a janela de remoção do dono, o arquivo vazio que sobra
    também exige intervenção manual.
- **Diff mínimo:** CSV reescrito só nas linhas-alvo (com checagem de ida e volta
  dos bytes, inclusive rótulos com aspas); XLSX editado só nas células-alvo,
  localizadas por ID, com as demais entradas do pacote copiadas byte a byte.

## Fora desta fase

A posição dentro do trecho (`pos_fileira` e o fallback 0,5 do gerador original)
**não é corrigida**. O diff mostra a posição proposta com a fração histórica,
apenas para ilustrar. Pesos são custo geométrico relativo da planta — nunca metro.
