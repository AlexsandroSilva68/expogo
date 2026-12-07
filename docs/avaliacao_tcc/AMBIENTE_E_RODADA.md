# Registro do ambiente e da rodada de medição (Quadro 10)

Dados efetivamente medidos em 2026-12-07. Itens "pendente" ainda não foram coletados.

| Item | Valor |
|---|---|
| Commit do código medido | 234338f |
| Sistema (computador) | Windows 10 Pro 10.0.19045 |
| Flutter / Dart | 3.47.5 / 3.13.4 |
| Base espacial | 1.100 nós, 2.112 arestas |
| Semente do sorteio | 2026 |
| Pares origem–destino | 100 |
| Repetições por par e configuração | 5 (mais 1 execução de aquecimento descartada) |
| Tolerâncias | 0, 1, 2, 5 e 10% (mais Dijkstra de referência) |
| Dispositivo Android (M4.1) | Xiaomi 2303ERA42L, Android 15, MemTotal 7.892.276 kB (medido em 2026-12-07, modo de teste de integração, 100 pares × 6 configurações × 5 repetições = 3.000 medições) |

## Hashes SHA-256 da base espacial (16 primeiros caracteres)

| Arquivo | Hash |
|---|---|
| arestas.csv | c58d92ef56caebc8 |
| arestas_geometria.csv | fd11dfa78ed81117 |
| expositores.csv | 265a3f88246fd11e |
| nos.csv | 36663124a98284ad |
| pois.csv | e7a37c7361a41ff8 |
| referencias_ponto.csv | 79e2cf7cca554c19 |

## Sensibilidade da tolerância (computador)

- Conferência independente (Python × aplicativo): 500 rotas, 0 divergência.
- Mudanças de via médias: 1,820 (0%) e 1,690 (2%).
- Wilcoxon 0% × 2%: W = 0,0; p = 0,000311; 13 pares com diferença (aproximação normal).
- Acréscimo médio de custo a 2%: 0,138% (máximo 1,923%).
- M6.1: atendido. M1.3: atendido.

## Tempo de cálculo no aparelho (M4.1)

Cada linha: 500 medições individuais (100 pares × 5 repetições); média, mediana e p95 em ms.

| Configuração | Média | Mediana | p95 |
|---|---|---|---|
| Dijkstra | 0,935 | 0,896 | 2,143 |
| Tolerância 0% | 4,624 | 4,235 | 8,131 |
| Tolerância 1% | 4,553 | 3,973 | 8,135 |
| Tolerância 2% (valor do aplicativo) | 4,494 | 4,004 | 7,904 |
| Tolerância 5% | 4,433 | 4,025 | 7,653 |
| Tolerância 10% | 4,264 | 3,972 | 7,491 |

- Critério M4.1 (média ≤ 1 s e p95 ≤ 2 s): **atendido** em todas as configurações do roteador (maior p95: 8,135 ms). O tempo do Dijkstra de referência é do benchmark, não do aplicativo.
- As rotas e custos calculados no aparelho são idênticos aos do computador; o resumo estatístico no aparelho repete a conferência independente (500 rotas, 0 divergência).
- Medição com o aparelho em teste de integração, não em uso real com a interface ativa.

## Suíte completa de testes (flutter test --coverage)

Duas rodadas no mesmo commit, no mesmo computador:

- Rodada 1 (14:08–14:15): 1 falha, `visitas_swipe_test`; passou 2 vezes quando executado isoladamente.
- Rodada 2 (14:19–14:26): 1 falha, `edition_switch_test` (estouro de 30 s e arquivo temporário em uso no Windows durante a limpeza); passou 2 vezes quando executado isoladamente.
- Em nenhuma das duas rodadas todos os testes passaram. As falhas foram em testes diferentes, que passam isolados, o que aponta para instabilidade sob carga (tempo limite e bloqueio de arquivo no Windows) e não para defeito de função. Isso é uma inferência: a causa não foi investigada a fundo.
- Portanto, M5.1 (100% da suíte) **não foi atendido em rodada única**; o texto do TCC deve dizer isso.

## Números da suíte, cobertura e análise estática (2026-12-07, commit 234338f)

- Rodada 1: 1.946 aprovados, 1 ignorado, 1 falha (`visitas_swipe_test`). Rodada 2: 1.946 aprovados, 1 ignorado, 1 falha (`edition_switch_test`). A soma por rodada é de 1.948 testes; o último registro anterior (1º/11/2026) era de 1.350 aprovados e 1 ignorado.
- **Cobertura de linhas dos módulos de grafo e roteamento (M5.3, critério ≥ 80%):** 92,91% (367 de 395 linhas, 14 arquivos de `lib/domain/graph/` e `lib/domain/routing/`); igual nas duas rodadas. **Atendido.** Menor cobertura por arquivo: `via_progress.dart`, 55,6% (10 de 18 linhas).
- Cobertura de linhas do aplicativo inteiro, como informação adicional: 85,28% (12.852 de 15.071) na rodada 1 e 85,26% na rodada 2.
- **Análise estática (M5.2, critério 0 ocorrências):** `flutter analyze` sem ocorrências ("No issues found"). **Atendido.**
- **M5.1 (100% aprovados):** não atendido em rodada única (ver acima).
- O relatório bruto de cobertura (`lcov.info`) não está no repositório.

## Modo avião e ensaio de cenário (informado pelo autor em 2026-12-07)

Dispositivo: Xiaomi 2303ERA42L, Android 15, aplicativo release compilado do commit 7169463.

- **M2.1 (funcionamento sem rede):** o autor executou o fluxo em modo avião e informou que funcionou. Não foram registrados passo a passo nem horário; o roteiro preenchido não foi devolvido. Para o TCC, descrever como "verificação manual, informada pelos autores, sem registro por passo".
- **Ensaio de cenário:** o autor informou que o ensaio funcionou. Não foi registrado qual cenário nem se a rota coincidiu com o gabarito em cada instrução.
- Se o roteiro (`usabilidade/ROTEIRO_ENSAIO_MODO_AVIAO_E_REFERENCIA.md`) for preenchido depois, ele substitui estas linhas.

## Tempo de referência do usuário experiente (M3.2), informado pelo autor em 2026-12-07

Executado no Xiaomi 2303ERA42L, aplicativo release do commit 7169463, em bancada, com T1 e T2 cronometrados **juntos**, uma execução por cenário:

| Cenário | T1+T2 (s) |
|---|---|
| C1 | 30 |
| C2 | 31 |
| C3 | 32 |
| C4 | 32 |

- O cronômetro correu de forma contínua, do início de T1 até a conclusão de T2 (sem reinício entre as duas tarefas), conforme informado pelo autor.
- Como há uma execução por cenário, não há regra de "melhor" ou "média" a aplicar.
- Os participantes devem ser cronometrados nos mesmos T1 e T2 juntos. A razão tempo/referência de cada participante é o T1+T2 dele dividido pela referência do cenário dele; critério M3.2: ≤ 2.
- Limites: valor informado pelo autor, não cronometrado por este registro; o cronômetro e o responsável pela medição não foram anotados; a referência vem de uma única pessoa e uma única execução por cenário (ameaça à validade já descrita na seção 7.2).
- A planilha `usabilidade/TABULACAO_USABILIDADE.xlsx` tem a aba "Referencia" e as colunas Q a S na aba "Sessoes" para a razão. Fórmulas conferidas com dados de teste em cópia descartada.
