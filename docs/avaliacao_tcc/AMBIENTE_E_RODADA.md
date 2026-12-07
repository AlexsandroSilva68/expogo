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
| Dispositivo Android (M4.1) | pendente (nenhum aparelho conectado por USB até o momento) |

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
- Os tempos deste computador não substituem a medição no aparelho (M4.1).

## Suíte completa de testes (flutter test --coverage)

Duas rodadas no mesmo commit, no mesmo computador:

- Rodada 1 (14:08–14:15): 1 falha, `visitas_swipe_test`; passou 2 vezes quando executado isoladamente.
- Rodada 2 (14:19–14:26): 1 falha, `edition_switch_test` (estouro de 30 s e arquivo temporário em uso no Windows durante a limpeza); passou 2 vezes quando executado isoladamente.
- Em nenhuma das duas rodadas todos os testes passaram. As falhas foram em testes diferentes, que passam isolados, o que aponta para instabilidade sob carga (tempo limite e bloqueio de arquivo no Windows) e não para defeito de função. Isso é uma inferência: a causa não foi investigada a fundo.
- Portanto, M5.1 (100% da suíte) **não foi atendido em rodada única**; o texto do TCC deve dizer isso.
