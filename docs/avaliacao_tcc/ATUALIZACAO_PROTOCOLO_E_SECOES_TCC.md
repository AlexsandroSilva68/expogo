# Atualização do protocolo de avaliação e das seções relacionadas do TCC

Documento de apoio para atualizar o TCC (`TCC_ExpoGo_Completo_V2_corrigido.docx`). Não altera o TCC: reúne os textos propostos, as alterações decorrentes em outras seções e as observações para o autor.

**Escrito para:** os autores, que aplicarão os textos ao documento principal.

## Observações para o autor (ler antes de aplicar)

1. **Esta atualização precisa entrar no .docx antes das sessões de teste.** Os critérios de aceite só valem se estiverem fixados por escrito antes da coleta (regra 4 das instruções). Depois da coleta, não podem ser alterados.
2. **O que mudou em relação ao plano anterior:**
   - o ambiente passa a ser **de bancada**, sem deslocamento físico e sem a base reduzida do corredor da UNIP;
   - os participantes passam a ser **4 profissionais de outros setores da empresa de um dos autores**, que frequentam eventos como feiras e bienais;
   - a base usada é a **base completa da ABCasa**, a mesma da análise de sensibilidade.
3. **Esse desvio em relação ao plano original deve ficar declarado no texto.** Os textos abaixo já fazem isso, com a justificativa de acesso e disponibilidade. A banca cobrou a validação controlada, não o local.
4. **Pontos que dependem de decisão ou confirmação sua** estão marcados com **[DECIDIR]** ou **[CONFIRMAR]**. Nada foi preenchido com dados que não existem.
5. **Os nomes dos participantes não aparecem.** Eles são identificados como P01 a P04.
6. **Não invente datas.** Onde o texto pede data, use a data real da sessão, anotada no dia. Os campos estão como `[DATA]`.
7. **A planilha de registro e a tabulação** serão entregues à parte, por arquivo próprio.

---

## 1. Seção 3.2 — substituir o segundo parágrafo

**Substituir o parágrafo que começa em "A verificação computacional e a análise de sensibilidade utilizam a base espacial completa da feira..." por:**

> A verificação computacional, a análise de sensibilidade e o teste de usabilidade utilizam a base espacial completa da feira. A avaliação com usuários foi conduzida em ambiente controlado de bancada: o aplicativo, instalado em um dispositivo físico com a rede desativada, é operado sobre a planta e a base da ABCasa Fair, sem deslocamento físico dos participantes. O plano inicial previa um percurso real em um corredor da UNIP, representado por uma base espacial reduzida; a alteração decorreu da indisponibilidade de um espaço físico adequado e de participantes em número suficiente no período da avaliação. O ambiente de bancada permite verificar se o usuário seleciona origem e destino, interpreta as instruções, identifica na planta o local de cada ponto de referência, percebe um desvio e recalcula a rota. Não permite verificar o reconhecimento dos pontos de referência no espaço físico, o deslocamento, a escala, a densidade de público nem a semelhança visual dos corredores do pavilhão. A validação no ambiente-alvo, durante a edição de 2027 da feira, é estabelecida como etapa futura (seção 8.4).

**[DECIDIDO em 2026-12-07]** O motivo da alteração (espaço físico e participantes) está confirmado pelo autor.

---

## 2. Seção 3.6.2 e 3.6.3 — acréscimos para reprodutibilidade

Estes acréscimos fixam, antes da coleta, as definições que afetam os números da Tabela 3. Estão na Metodologia, e não em Resultados.

**Acrescentar ao final da seção 3.6.2:**

> As estatísticas de tempo (média, mediana e percentil 95) são calculadas sobre todas as medições individuais de cada configuração, isto é, 100 pares com cinco repetições, o que totaliza 500 medições por configuração. O percentil 95 é obtido pelo método do posto mais próximo: o elemento de posição ceil(0,95 × n) da lista ordenada. O cronômetro envolve apenas o cálculo da rota, e não a carga dos dados nem o desenho do resultado.

**Acrescentar ao final da seção 3.6.3:**

> Os pares são sorteados com um gerador pseudoaleatório de 32 bits (mulberry32), de resultado idêntico em qualquer plataforma, a partir da semente 2026. A origem é um ponto de aproximação (lado de estande) ou um cruzamento (rua e avenida), e o destino é um expositor, com todos os seus pontos de aproximação, como no aplicativo. Descartam-se pares em que a origem pertence ao próprio destino e pares sem rota. O algoritmo de Dijkstra de referência é executado com a mesma regra de passagem do aplicativo e desempata caminhos de mesmo custo pelo primeiro encontrado, na ordem de adjacência do grafo; como o número de mudanças de via do Dijkstra depende desse desempate, ele é registrado. O acréscimo de custo é calculado como (custo ÷ Dmin − 1) × 100, em que Dmin é o custo do Dijkstra. Considera-se que a rota recomendada é distinta da rota do Dijkstra quando seu custo é maior que Dmin ou quando possui menos mudanças de via. Os resultados do aplicativo são conferidos por uma reimplementação independente do critério em Python, que não utiliza o código do aplicativo.

**Observação:** essas definições estão fixadas no código em `tool/benchmark_roteamento/`. A reimplementação em Python serve de conferência cruzada. Os tempos de Python não entram no TCC.

---

## 3. Seção 3.6.4 — substituir integralmente

**Sugestão de título:** "3.6.4 Teste de usabilidade em ambiente controlado de bancada".

> O teste é conduzido em bancada, conforme a seção 3.2, com quatro participantes voluntários, identificados por P01 a P04. Os participantes são profissionais de outros setores da empresa em que um dos autores atua, que frequentam eventos como feiras e bienais e não integram a equipe do projeto. Os participantes tiveram contato informal prévio com versões anteriores do protótipo, durante o desenvolvimento, sem treinamento formal; por esse motivo, não podem ser considerados usuários sem experiência prévia, e o grau de contato de cada um é registrado e tratado como ameaça à validade (seção 7.2). A amostra de quatro participantes dá ao teste caráter exploratório e formativo, apropriado à descoberta de problemas de usabilidade (Nielsen; Landauer, 1993), e não permite inferência estatística para a população de compradores.
>
> Cada sessão é individual e segue o roteiro do Apêndice B: apresentação e assinatura do termo de consentimento (Apêndice E), explicação do objetivo do teste sem treinamento na interface, execução de quatro tarefas (T1 a T4) e aplicação do SUS e do questionário específico. O dispositivo opera com a rede desativada (modo avião), de modo que a sessão também verifica a operação offline em dispositivo físico (métrica M2.1). Como não há deslocamento, o avaliador apresenta ao participante um cartão de cenário com a origem e o destino, e o participante executa as tarefas sobre a planta exibida pelo aplicativo:
>
> - **T1:** escolher a origem e o destino do cartão de cenário e iniciar a rota;
> - **T2:** ler a primeira instrução, indicar na planta o ponto em que a etapa termina e confirmar o primeiro checkpoint;
> - **T3:** confirmar, em sequência, os checkpoints seguintes até o destino, indicando na planta o local de cada um antes de confirmá-lo;
> - **T4:** diante de uma posição diferente da prevista, informada pelo avaliador no cartão de cenário (equivalente a um desvio), usar os recursos de ajuda do aplicativo para informar a posição e recalcular a rota.
>
> As origens e os destinos variam entre os participantes. O avaliador não presta auxílio, salvo em caso de bloqueio, situação em que a tarefa é registrada como concluída com ajuda. Para cada tarefa, registram-se a conclusão (sem ajuda, com ajuda ou não concluída), o tempo, os erros de interpretação de instruções, o número de checkpoints confirmados, o número de checkpoints cuja localização na planta foi indicada corretamente e as observações. O valor de referência de tempo corresponde ao desempenho de um membro da equipe que conhece o aplicativo, executando as mesmas tarefas no mesmo dispositivo e cenário, procedimento adotado na ausência de histórico de uso (Nielsen, 1993). Os resultados são reportados por tarefa, com média e desvio-padrão e, para as taxas de conclusão, com intervalo de confiança de 95% calculado pelo método de Wald ajustado, recomendado para amostras pequenas (Sauro; Lewis, 2016). A pontuação do SUS é calculada conforme Brooke (1996) e interpretada com base na média de referência de 68 pontos (Lewis, 2018) e na escala adjetiva de Bangor, Kortum e Miller (2009). Os problemas observados são classificados quanto à frequência e à gravidade.

**[DECIDIDO em 2026-12-07: Opção 1. O participante indica a localização na planta, impressa ou em imagem, o que permite medir a métrica em bancada.] Métrica M3.4.** O Quadro 3 define M3.4 como "proporção de checkpoints confirmados no local correspondente", o que exige deslocamento físico. Em bancada ela não pode ser medida como está. Há duas opções:

- **Opção 1 (recomendada):** adaptar a métrica para "proporção de checkpoints cuja localização na planta foi indicada corretamente pelo participante antes da confirmação", mantendo o critério de ≥ 90%. A adaptação é declarada no Quadro 3 e no texto, **antes da coleta**.
- **Opção 2:** manter a redação original e registrar M3.4 como **não avaliada nesta rodada**, com justificativa. É mais conservadora, mas deixa a eficácia do reconhecimento de checkpoints sem evidência.

O texto acima já usa a Opção 1.

---

## 4. Seção 3.6.5 — acrescentar parágrafo

**Acrescentar após o primeiro parágrafo:**

> Em razão do tamanho da amostra (n = 4), os critérios de aceite do teste de usabilidade são lidos como indicativos. A taxa de conclusão de 90% por tarefa exige, com quatro participantes, a conclusão sem ajuda por todos, pois a falha de um participante reduz a taxa a 75%; o intervalo de confiança de 95% é, por consequência, amplo, e é reportado ao lado da taxa. Os resultados descrevem o desempenho dos participantes observados e não se generalizam para a população de compradores. Os critérios do Quadro 3 foram fixados em [DATA], antes da primeira sessão.

**[DATA]:** use a data real em que este texto for incluído no documento, antes da primeira sessão.

---

## 5. Alterações decorrentes em outras seções

| Seção | O que alterar |
|---|---|
| **Quadro 3 (M3.4)** | Conforme a decisão da seção 3 deste documento (Opção 1 ou 2). |
| **Quadro 4** | Sem alteração. As métricas M3.1 a M3.6 continuam ligadas ao objetivo (c). |
| **4.2 e Quadro 5 (RF-07 a RF-11)** | Por orientação do professor, o Quadro 5 passa a listar só o que está implementado. Conferência em `docs/avaliacao_tcc/CONFERENCIA_RF07_RF11.md`. **Ver a subseção 5.1 abaixo** com os textos prontos. |
| **Apêndice A (Quadro 17)** | Atualizar RF-07 a RF-11 conforme o item anterior. |
| **7.1, último parágrafo** | A frase "a correção manual de origem, planejada" deve acompanhar o novo status. |
| **8.4, item (iv)** | Remover "correção manual da origem" e "bloqueio local de trechos" dos trabalhos futuros, se confirmados como implementados. Os sensores como sinal auxiliar continuam. |
| **6.1, Quadro 10** | Remover a linha "Base espacial do corredor da UNIP". Na linha "Teste de usabilidade", registrar: 4 participantes, datas reais das sessões, duração média e "bancada, modo avião". |
| **6.3, primeiro parágrafo** | Trocar "no corredor da UNIP descrito na seção 3.2" por "em bancada, descrita na seção 3.2", e "N" por 4. Descrever o perfil dos participantes (experiência em eventos). |
| **Quadro 13, primeira linha** | "Navegação por checkpoints e operação offline em Android físico — Realizada no teste de usabilidade" passa a "Operação offline e interpretação das instruções verificadas em bancada; deslocamento físico pendente". |
| **7.2 (limitações)** | Acrescentar as ameaças da seção 6 abaixo. |
| **Resumo e Abstract** | Trocar "ambiente controlado" por "em bancada", com 4 participantes. Só preencher os números depois da coleta. |
| **Quadro 16, objetivo (c)** | "Validação com usuários em ambiente controlado" deve dizer "em bancada, com amostra exploratória". |
| **8.4, item (i)** | Substituir pelo texto da seção 8 deste documento. |
| **Apêndice B** | Trocar "no corredor da UNIP" por "em bancada" e substituir as tarefas pelas da seção 3. Acrescentar o cartão de cenário. |
| **Apêndice E** | Trocar "tarefas de navegação em um corredor da universidade" por "tarefas de navegação em um aparelho celular, sobre a planta de uma feira". |
| **Quadro 8 e 5.1 (M1: corredor de teste)** | **Não alterar.** Refere-se a um protótipo inicial, sem relação com a avaliação. |


### 5.1 Textos para o Quadro 5 e parágrafos relacionados (só o implementado)

Retirados: **RF-09** (alterar destino como recálculo a partir da origem confirmada: hoje a ação encerra a rota e recomeça) e **RF-11** (sugestão por sensores: não está no fluxo). Mantidos e reescritos conforme o comportamento real: RF-07, RF-08 e RF-10. **[DECIDIDO em 2026-12-07]** Os identificadores são mantidos, sem renumerar; a lacuna é explicada por uma nota (texto abaixo).

**Quadro 5, linhas a substituir (RF-07 a RF-11):**

| ID | Requisito | Prior. | Critério de aceite | Situação |
|---|---|---|---|---|
| RF-07 | Corrigir a origem durante a navegação | Média | O visitante informa onde está por busca (estande, rua e avenida ou ponto de interesse); a rota é refeita até o mesmo destino | Implementado |
| RF-08 | Bloquear uma via ou um trecho da rota localmente e recalcular | Média | Exclui a via ou o trecho apenas naquela navegação, sem alterar a revisão certificada; permite desfazer | Implementado |
| RF-10 | Informar a ausência de rota | Média | Informa de forma explícita; mantém a rota anterior; não cria passagem nem registra chegada | Implementado |

**Parágrafo que antecede o Quadro 5 (substituir a frase sobre prioridades e a frase "Os requisitos RF-07 a RF-11 ..."):**

> A prioridade foi atribuída segundo a contribuição de cada requisito ao núcleo da navegação: alta para o roteamento, a orientação e a atualização dos dados; e média para o apoio à seleção de destinos e para os mecanismos de mitigação. Os requisitos RF-07, RF-08 e RF-10 derivam da especificação de mitigação de riscos da navegação, aprovada conceitualmente em 5 de novembro de 2026, e foram implementados no recurso "Preciso de ajuda" da navegação. O requisito RF-15 está fora do escopo avaliado.

**Parágrafo da especificação de mitigação (o que cita sensores e "toca no mapa"; substituir as duas últimas frases):**

> A especificação de mitigação preserva o mapa 2D e os checkpoints. Dela foram implementadas a correção da origem, na qual o comprador informa onde está por busca e a rota é refeita até o mesmo destino, e o bloqueio local de uma via ou de um trecho, válido apenas para a navegação em curso e sem alteração da revisão certificada.

**Linha de rastreabilidade (a que traz "RF-07 a RF-11 ... Planejados; RF-10 parcial"):**

| RF-07, RF-08 e RF-10 | Correção de origem, bloqueio local e ausência de rota | Cenários de aceitação da especificação de mitigação | Implementados |

**Nota para o Quadro 5 (logo abaixo dele):**

> Nota: os identificadores RF-09 (alterar o destino com recálculo a partir da origem confirmada) e RF-11 (sugestão de correção a partir de indícios de desvio por sensores auxiliares) foram mantidos fora do quadro por não estarem implementados na versão avaliada; a numeração dos demais requisitos foi preservada para manter a correspondência com a especificação de mitigação e com o histórico do projeto.

**[DECIDIDO em 2026-12-07] Trabalhos futuros (seção 8.4, acrescentar como item próprio):**

> (x) implementar os requisitos de mitigação não contemplados na versão avaliada: a alteração do destino durante a navegação com recálculo a partir da origem confirmada (RF-09) e a sugestão discreta de correção a partir de indícios persistentes de desvio, obtidos de sensores auxiliares (RF-11), sem deslocar o marcador e sem tratar a rotação isolada do aparelho como alerta. Na versão atual, a ação "Alterar destino" encerra a rota em curso e inicia a escolha de um novo destino.

(Trocar "(x)" pela letra seguinte da lista de 8.4.)

**Ressalva:** o status "Implementado" de RF-07, RF-08 e RF-10 vem da leitura do código e dos testes automatizados, sem ensaio no aparelho. Se possível, conferir os três uma vez no celular antes de entregar.

---

## 6. Texto para a seção 7.2 (ameaças à validade do teste com usuários)

**Acrescentar ao parágrafo das ameaças:**

> No teste de usabilidade, a amostra é de quatro participantes, de conveniência, pertencentes ao ambiente profissional de um dos autores, o que pode induzir respostas favoráveis. Os participantes tiveram contato informal prévio com versões anteriores do aplicativo, o que pode facilitar a execução das tarefas e reduzir a ocorrência de problemas de aprendizagem. A avaliação ocorreu em bancada, sem deslocamento físico; por isso, o reconhecimento dos pontos de referência no espaço físico, o efeito do deslocamento sobre a leitura das instruções e a influência do público não foram avaliados. A presença do avaliador pode influenciar o desempenho, e o tempo de referência provém de um único usuário experiente. Os participantes frequentam feiras e eventos, o que os aproxima do perfil de comprador, mas não são compradores profissionais da ABCasa Fair.

---

## 7. Histórico de ajustes de interface (proposta para a seção 5.7)

**Escopo:** só entram mudanças ligadas à navegação. Funcionalidades comerciais (feed, reações, painéis, dashboards, e-mails e assistente) ficam de fora, conforme a correção de escopo da banca.

**Texto sugerido para o final da seção 5.7:**

> Durante o desenvolvimento, versões do protótipo foram apresentadas de modo informal a quatro profissionais de outros setores da empresa em que um dos autores atua, que frequentam eventos como feiras e bienais. Os comentários não foram registrados com data nem de forma sistemática; por esse motivo, não constituem evidência de validação e não são utilizados na avaliação dos capítulos 6 e 7. As sugestões motivaram os ajustes de interface de navegação resumidos no Quadro [N], cujas datas correspondem à implementação registrada no histórico de versões, e não às conversas.

**Quadro [N] – Marcos e ajustes da interface de navegação (datas de implementação, segundo o histórico de versões)**

Primeira parte: marcos de implementação do fluxo de navegação (anteriores aos ajustes motivados pelo uso cotidiano).

| Data | Marco | Registro |
|---|---|---|
| 15/09/2026 | Instruções de rota | `69e3999` |
| 17/09/2026 | Seleção de origem e destino; rota recomendada integrada às instruções | `ebb3db3`, `b7d70a1` |
| 18/09/2026 | Navegação por checkpoints | `efc75b3` |
| 29/09/2026 | Design system e Início; instruções por referências estruturadas; novo fluxo de origem, destino e encerramento | `79e57f7`, `409dc2e`, `16cae71` |
| 30/09/2026 | Base visual da planta da feira | `ee8819e` |
| 19/10/2026 | Busca global no Início | `3185289` |
| 27/10/2026 | Planejamento de rotas no mapa | `195be3a` |

Segunda parte: ajustes de interface de novembro de 2026.

| Data | Ajuste | Registro |
|---|---|---|
| 14/11/2026 | Correção da localização e sinalização de corredor bloqueado durante a rota | `f6e86db` |
| 15/11/2026 | Etapa explícita na navegação e leitura mais clara das instruções | `7d65493` |
| 15/11/2026 | Origem e destino reunidos em um único cartão | `6e7d4d5` |
| 15/11/2026 | Início no formato de aplicativo de mapa; marca no mapa, botão de começar rota e busca por voz | `da5efbc`, `e923a31` |
| 15/11/2026 | Seleção de ruas e avenidas em duas etapas | `51f9d23` |
| 15/11/2026 | Instruções de chegada a banheiros e acessos mais claras | `9deb124` |
| 17/11/2026 | Recurso "Preciso de ajuda": "Errei o caminho" e via bloqueada | `35aea98` |
| 17/11/2026 | "Onde você está agora?", com busca, dica e atalhos | `2169b2d` |
| 18/11/2026 | Busca por voz associada à base e bloqueio simplificado | `41215f8` |
| 18/11/2026 | Leitura por voz de nomes em maiúsculas como palavra | `1f8d2ce` |
| 18/11/2026 | Ícone de ajuda com ponto de interrogação | `633de1d` |
| 18/11/2026 | Preferências de voz e vibração e repetição da instrução | `9390262` |

As datas são as da implementação, e não as das conversas com os participantes. As conversas ocorreram no cotidiano de trabalho e não foram registradas. O quadro não atribui nenhum ajuste a uma pessoa específica.

**[DECIDIDO em 2026-12-07]** A frase sobre a atribuição das sugestões ("dois dos quatro") foi removida, por vir de memória, sem registro. A frase "não conheciam o projeto" também saiu: os quatro tiveram contato informal prévio com versões anteriores, em grau igual, e isso consta no texto do 3.6.4 e nas ameaças à validade (7.2).

---

## 8. Texto para a seção 8.4, item (i): projeção da validação na ABCasa Fair de 2027

**Substituir o item (i) por:**

> (i) realizar a validação no pavilhão durante a edição de 2027 da ABCasa Fair, com compradores presentes ao evento. Até a data desta redação, não houve contato com a organização do evento, e a realização depende de sua autorização. Propõem-se dois cenários, de acordo com a autorização obtida. No cenário completo, com autorização da organização, o teste é conduzido com no mínimo dez compradores, em duas etapas: um piloto, no período de montagem, para ajustar o protocolo e conferir os pontos de referência no pavilhão, e a coleta, durante o evento. No cenário mínimo, sem acesso especial, o aplicativo é disponibilizado, em colaboração com um expositor conhecido, ainda não definido, a compradores que visitem o estande, e o teste limita-se a tarefas de navegação a partir desse ponto, com a limitação de que o pavilhão não é percorrido de forma sistemática. Em ambos, aplica-se o protocolo do Apêndice B, com o deslocamento físico real, a mesma lista de tarefas (T1 a T4) e as métricas M3.1 a M3.6 do Quadro 3, incluindo a métrica M3.4 em sua forma original, medida no local. Acrescentam-se o registro da operação sem rede no pavilhão e a frequência de origens informadas de forma incorreta. A participação exige consentimento (Apêndice E), e os dados são registrados por código, sem identificação nominal. Os resultados dessa etapa não são equiparados aos do teste controlado em bancada, que permanece como avaliação preliminar.

**[DECIDIDO em 2026-12-07]** O cenário mínimo está confirmado como plano. Até esta data não há autorização da organização nem expositor escolhido, e o texto diz isso sem prometer nada em nome de ninguém.

---

## 9. O que continua pendente e depende da equipe

- Ficha catalográfica oficial e declaração de uso de IA no modelo da UNIP.
- Número de dispositivos do teste físico do pedômetro (marco M4), que consta na seção 6.2.
- Sessões reais com P01 a P04, com a planilha de registro.
- Execução da medição de tempo no dispositivo físico (celular conectado ao computador).

## 10. Dados já coletados (medidos em 2026-12-07, commit 234338f)

Fonte: `docs/avaliacao_tcc/sensibilidade/` e `docs/avaliacao_tcc/AMBIENTE_E_RODADA.md`. Todos os números vêm de medição; nada foi estimado.

### 10.1 Tabela 3 — sensibilidade da tolerância (100 pares, semente 2026, base de 1.100 nós e 2.112 arestas)

| Configuração | Acréscimo médio de custo | Acréscimo máximo | Mudanças de via (média) | Pares com rota distinta |
|---|---|---|---|---|
| Dijkstra | 0% | 0% | 2,71 | — |
| Tolerância 0% | 0% | 0% | 1,82 | 42% |
| Tolerância 1% | 0,029% | 0,771% | 1,76 | 47% |
| Tolerância 2% (adotada) | 0,138% | 1,923% | 1,69 | 52% |
| Tolerância 5% | 0,552% | 4,709% | 1,54 | 60% |
| Tolerância 10% | 1,648% | 9,924% | 1,39 | 65% |

- "Rota distinta" = custo acima do mínimo ou menos mudanças de via que o Dijkstra.
- Wilcoxon 0% × 2%: W = 0; p = 0,000311; 13 pares com diferença (aproximação normal).
- M6.1 atendido (reduz mudanças com p < 0,05 e acréscimo médio ≤ 1%). M1.3 atendido (nenhuma rota com mais mudanças de via que o Dijkstra, em 100% dos pares).
- Conferência independente em Python: 500 rotas, 0 divergência.

### 10.2 Tempo de cálculo no aparelho (M4.1)

Xiaomi 2303ERA42L, Android 15, 7,9 GB de memória; 500 medições por configuração.

| Configuração | Média (ms) | Mediana (ms) | p95 (ms) |
|---|---|---|---|
| Dijkstra | 0,935 | 0,896 | 2,143 |
| Tolerância 2% | 4,494 | 4,004 | 7,904 |
| Maior p95 entre as tolerâncias do roteador | — | — | 8,135 |

Critério M4.1 (média ≤ 1 s e p95 ≤ 2 s): atendido. Limite: medição em teste de integração, não em uso real com a interface ativa.

### 10.3 Suíte automatizada (flutter test, mesmo commit)

Duas rodadas completas, cada uma com 1 falha em teste diferente (`visitas_swipe_test` na primeira; `edition_switch_test` na segunda, por tempo limite e arquivo temporário em uso no Windows). Ambos passam isolados. M5.1 (100% da suíte) **não foi atendido em rodada única**; o texto deve dizer isso. Cobertura e análise estática constam no registro da rodada.

### 10.4 Material do teste de usabilidade (bancada, P01–P04) já pronto

- Cartões de 5 cenários: `usabilidade/CARTOES_CENARIO.md`; versão para imprimir (só a parte do participante, sem o T4): `usabilidade/CARTOES_PARA_IMPRIMIR.docx`.
- Gabarito do avaliador (instruções e checkpoints produzidos pelo app real, rota inicial e rota refeita no T4): `usabilidade/GABARITO_AVALIADOR.md`. Conferido por teste automatizado: os 5 cenários têm rota e rota refeita.
- Planilha de tabulação: `usabilidade/TABULACAO_USABILIDADE.xlsx`. Fórmulas conferidas com dados de teste em cópia descartada (tempo médio 13,5 e desvio 1,29 sobre 12–15 s; 36/40 checkpoints = 90,0%, Agresti–Coull 76,4%–96,6%; SUS 75,0), o que bate com o cálculo manual.
- O que a conferência por código **não** substitui: um ensaio de uma pessoa usando a interface do aplicativo.
- Nenhum dado de participante existe ainda. As Tabelas 1 e 2 e os Quadros 12, 14 e 16 só podem ser preenchidos depois das sessões.

### 10.5 Tempo de referência (M3.2)

Referência do usuário experiente, T1 e T2 juntos, uma execução por cenário: C1 30 s, C2 31 s, C3 32 s, C4 32 s (informado pelo autor em 2026-12-07; ver `AMBIENTE_E_RODADA.md`).

- **Atenção na Tabela 1:** o modelo tem "Tempo de referência (s)" por tarefa (T1 e T2 em linhas separadas). Como a referência foi medida com T1 e T2 juntos, a razão é calculada sobre T1+T2. Na Tabela 1, usar uma linha "T1+T2" para tempo e razão, ou declarar na legenda que o tempo de referência cobre as duas tarefas somadas.
- **Redação sugerida para o texto:** "O tempo de referência foi obtido por um dos autores, usuário experiente do aplicativo, no mesmo dispositivo, executando T1 e T2 em sequência, com um único cronômetro contínuo do início de T1 até a conclusão de T2, e uma execução por cenário (30 a 32 s). A razão tempo/referência é calculada sobre o tempo somado de T1 e T2 de cada participante. Por provir de uma única pessoa, a referência é limitada e deve ser lida como ponto de comparação, não como padrão."
- **Cronômetro:** contínuo de T1 a T2, confirmado pelo autor. Os participantes devem ser medidos do mesmo modo (um cronômetro, do comando de T1 até a conclusão de T2).

## 11. Apêndices B e E — o que precisa mudar para a bancada

Conferido no TCC V2 em 2026-12-07 (por leitura do texto exportado; o .docx não foi alterado).

### 11.1 Apêndice E (termo de consentimento) — substituir o texto

O V2 fala em "corredor da universidade" e em "riscos da caminhada comum em um corredor". O teste agora é de bancada e os participantes são profissionais da empresa de um dos autores, então o termo precisa dizer isso e deixar clara a voluntariedade.

> **Termo de consentimento livre e esclarecido**
>
> Você está sendo convidado(a) a participar de um teste de usabilidade do aplicativo ExpoGo, desenvolvido como Trabalho de Conclusão de Curso na Universidade Paulista – UNIP. O objetivo do teste é avaliar se o aplicativo é compreensível e prático para orientar compradores em ambientes internos. Você realizará algumas tarefas em um celular, sem se deslocar: escolherá uma origem e um destino, lerá as instruções da rota e indicará, em uma planta, onde fica cada ponto de confirmação. Em seguida, responderá a um breve questionário. A duração será informada pelo avaliador.
>
> A participação é voluntária. Você pode recusar ou desistir a qualquer momento, sem prejuízo de qualquer natureza, inclusive em sua relação profissional com a empresa de um dos autores. Não há riscos além dos do uso comum de um celular. Seu nome não será registrado nos resultados: você será identificado(a) apenas por um código. Os dados serão usados somente para fins acadêmicos e armazenados com os autores do trabalho.
>
> Declaro que li e compreendi as informações acima e concordo em participar.
>
> Participante: ______________________________   Data: ___ /___ /______
> Avaliador: ________________________________

**[CONFIRMAR]** A frase sobre a relação profissional foi acrescentada por mim, por causa do vínculo dos participantes com a empresa de um dos autores. Mantenha se concordar. Se o curso exigir aprovação de comitê de ética ou modelo próprio de termo, use o modelo da instituição.

### 11.2 Apêndice B (roteiro) — ajustes

- **Frase de abertura:** trocar "realizado no corredor da UNIP, com o dispositivo em modo avião" por "realizado em bancada, com o dispositivo em modo avião".
- **Tarefas:** manter T1 a T4 e acrescentar a indicação na planta, conforme a seção 3.6.4: em T2, o participante indica na planta onde termina a primeira etapa antes de confirmar; em T3, indica a localização de cada checkpoint antes de confirmar; em T4, informa a posição dada pelo avaliador pelo "Preciso de ajuda" e a rota é refeita.
- **Tempo:** registrar T1 e T2 com um cronômetro contínuo do comando de T1 até a conclusão de T2, como na referência (seção 10.5).
- **Questionários SUS e E1–E6:** nenhuma mudança. O E6 pergunta se usaria o aplicativo em uma feira; permanece válido, mas é opinião em bancada.
- **Registros:** código do participante, data, dispositivo, cenário, tempo, conclusão, erros e checkpoints com localização correta, como na planilha.

### 11.3 Regra operacional das sessões (vem do V2)

O V2 afirma que as tarefas são executadas **com o dispositivo em modo avião**, e que a sessão também verifica a operação offline (M2.1). Portanto, **em todas as sessões o celular precisa estar em modo avião**. Anotar qualquer falha atribuível à falta de rede.

## 12. Plano B: o que fazer se as sessões com usuários não ocorrerem antes da entrega

**Use esta seção só se as sessões de bancada (P01–P04) não forem realizadas.** Se forem, ela não entra no TCC.

Ponto de atenção: o item 7 da banca aceita declarar a limitação, "indicando as condições necessárias para sua realização futura, distinguindo os testes controlados de uma eventual validação na ABCasa Fair em 2027". Por isso, o que não for feito hoje **não vai todo para a projeção de 2027**: ele se divide em dois itens separados. O G17, por outro lado, exige resultados; sem as sessões, o TCC atende ao item 7, mas não ao G17 nesse ponto. Declare isso, sem chamar de atendido.

### 12.1 O que muda no TCC se não houver sessões

| Onde | O que fazer |
|---|---|
| Tabelas 1 e 2, Quadro 12 | Não preencher. Trocar por uma frase: "não foram coletados dados de usuários nesta versão". Não deixar campos vazios nem inventar valores |
| Quadro 14 (M3.1 a M3.6) | Registrar "não avaliada" nas seis métricas. M2.1 continua com a verificação manual em modo avião informada pelos autores |
| Seção 6 (resultados do teste com usuários) | Descrever o protocolo e os materiais prontos (cenários, gabarito, planilha, termo), e declarar que a coleta não foi realizada |
| 7.1 (Discussão) | Q2 e Q3: dizer que a eficácia, a eficiência e a satisfação com usuários não puderam ser avaliadas, e que a verificação de roteamento e de tempo (M1, M4, M5, M6) não substitui essa avaliação |
| 8.1 (Quadro 16), objetivos b e c | Marcar como "parcialmente atendidos" ou "não verificados com usuários", conforme o critério de cada objetivo |
| Resumo e Abstract | Retirar qualquer afirmação de validação com usuários. Manter só o que foi medido (sensibilidade, tempo no aparelho, cobertura) |
| Apêndices B e E | Mantidos como protocolo e termo previstos, sem a frase "foi apresentado a cada participante" |

### 12.2 Texto para a seção 8.4: dois itens distintos

> (i) executar a validação controlada em bancada, conforme o protocolo do Apêndice B, com quatro a dez participantes, termo de consentimento (Apêndice E), tarefas T1 a T4, SUS e questionário específico, usando os cenários, o gabarito e a planilha de tabulação já preparados. O protocolo está pronto e não foi executado nesta versão. Os resultados dessa etapa, quando existirem, valem como avaliação preliminar e não substituem a validação com deslocamento físico.
>
> (ii) realizar a validação no pavilhão durante a edição de 2027 da ABCasa Fair, com compradores presentes ao evento, conforme o texto da seção 8 deste documento (cenário completo e cenário mínimo), com a ressalva de que, até a data desta redação, não há autorização da organização nem expositor escolhido.

### 12.3 Recomendação

Cada sessão leva cerca de 5 minutos por cenário. Com 4 participantes, o conjunto cabe em uma ou duas horas, então vale tentar realizá-las antes de recorrer a este plano. O plano B existe para não deixar o TCC com campos vazios caso isso não seja possível.

---

## 13. Resultados das sessões de 8/12/2026 e revisão de consistência (aplicados no V3)

Esta seção reúne, para quem for mesclar este documento ao TCC principal, os textos finais que já estão no `TCC_ExpoGo_Completo_V3_atualizado.docx`. As fontes são o relato do autor (`usabilidade/REGISTRO_SESSOES_INFORMADO.md`) e os dados de `AMBIENTE_E_RODADA.md`. **Não há valores de SUS, de E1 a E6 nem tempos por tarefa**: não foram disponibilizados e não foram criados.

### 13.1 Seção 6.3 (resultados com usuários)

> O teste foi realizado em 8/12/2026, em bancada, conforme a seção 3.2, com 4 participantes (três do sexo masculino e uma do sexo feminino, com idades entre 25 e 40 anos, todos com certa familiaridade com o aplicativo, por contato informal anterior), segundo o protocolo da seção 3.6.4. O consentimento foi verbal, sem termo assinado (seção 7.2). A Tabela 1 apresenta os resultados de eficácia e de eficiência por tarefa.

> A taxa de conclusão sem ajuda foi de 100% nas quatro tarefas (T1 a T4): os quatro participantes concluíram todas sem auxílio. Com n = 4, o intervalo de confiança de 95% pelo método de Wald ajustado é de 45,4% a 100% (Tabela 1), e o critério de aceite da métrica M3.1 (≥ 90%) foi atendido nas quatro tarefas, com a ressalva do tamanho da amostra. Segundo os autores, as sessões levaram entre 1 minuto e 1 minuto e 30 segundos, mas os tempos não foram disponibilizados por tarefa nem por participante; por isso, a razão em relação ao tempo de referência (M3.2) não foi calculada e a métrica não pôde ser avaliada. Os quatro participantes tiveram a mesma confusão nas instruções de curva: a instrução é apresentada ao chegar ao checkpoint, momento em que a direção do deslocamento já mudou. A confusão foi breve e resolvida por eles, sem auxílio, ao observar a planta e a instrução. Como não houve contagem de erros por percurso, as métricas M3.3 e M3.4 não foram quantificadas. Todos os percursos foram executados com o dispositivo em modo avião, sem falha atribuída à ausência de rede (M2.1).

> O SUS e o questionário específico foram aplicados aos quatro participantes, e os autores descrevem as respostas como positivas. Os valores individuais não foram disponibilizados para o registro neste trabalho; por isso, a pontuação média do SUS (M3.5), a classificação na escala de Bangor, Kortum e Miller (2009) e a média do questionário específico (M3.6) não são reportadas, e esses critérios não puderam ser verificados. O Quadro 12 sintetiza o problema de usabilidade observado.

### 13.2 Tabela 1

| Tarefa | Concluída sem ajuda – n (%) | IC 95% (Wald ajustado) | Com ajuda | Tempo médio ± DP (s) | Referência (s) | Razão |
|---|---|---|---|---|---|---|
| T1 – Iniciar rota | 4 (100%) | 45,4% – 100% | 0 | Não disponibilizado por tarefa | 30 a 32 (T1 e T2 somados) | Não calculada |
| T2 – Seguir até o primeiro checkpoint | 4 (100%) | 45,4% – 100% | 0 | Não disponibilizado por tarefa | ver T1 | Não calculada |
| T3 – Confirmar checkpoints até o destino | 4 (100%) | 45,4% – 100% | 0 | Não disponibilizado por tarefa | – | – |
| T4 – Recalcular após desvio | 4 (100%) | 45,4% – 100% | 0 | Não disponibilizado por tarefa | – | – |

Tabela 2: SUS e E1 a E6 com média, desvio-padrão e mínimo–máximo como "Não reportado".

### 13.3 Quadro 12 (problema observado)

| Problema | Tarefa | Frequência | Gravidade | Encaminhamento |
|---|---|---|---|---|
| Instrução de curva (por exemplo, "vire à esquerda") apresentada ao chegar ao checkpoint, o que deixa a direção da curva ambígua por um instante | Etapas com curva (T2 e T3) | 4 de 4 | Baixa (recuperação espontânea, sem auxílio) | Antecipar o aviso da curva na instrução da etapa anterior e verificar em teste futuro |

### 13.4 Quadro 14 (linhas de usabilidade e M2.1)

| Métrica | Resultado | Critério atendido |
|---|---|---|
| M2.1 | Todas as sessões em modo avião, em dispositivo físico, sem falha atribuída à ausência de rede (seção 6.3) | Sim |
| M3.1 | Taxa de conclusão sem ajuda de 100% nas quatro tarefas (4 de 4; IC 95%: 45,4% a 100%) | Sim, com amostra pequena |
| M3.2 | Não calculada: tempos de 1 min a 1 min 30 s, sem registro por tarefa | Não avaliada |
| M3.3 | Confusão recorrente nas instruções de curva em 4 de 4 participantes, sem contagem por percurso | Não verificável |
| M3.4 | Sem contagem; todas as etapas concluídas sem ajuda | Não avaliada |
| M3.5 | SUS aplicado; pontuação não reportada (respostas descritas como positivas) | Não avaliada |
| M3.6 | Questionário aplicado; média não reportada (respostas descritas como positivas) | Não avaliada |

### 13.5 Consentimento verbal

Não houve termo assinado. No V3: 3.6.4 (obtenção do consentimento, verbal), 6.3, 7.2 e Apêndice E ("modelo não aplicado nas sessões"):

> Este modelo não foi aplicado nas sessões de 8/12/2026, nas quais o consentimento foi verbal; permanece como modelo para as próximas etapas.

### 13.6 Seção 7.1 e Conclusão

> A contrapartida dessa substituição é a intervenção do usuário durante o percurso, cuja aceitabilidade foi examinada no teste de usabilidade: os quatro participantes concluíram sem ajuda as quatro tarefas (M3.1 atendida, com intervalo de confiança amplo por n = 4), e as métricas M3.4 e M3.5 não foram quantificadas. Como a pontuação do SUS não foi reportada, não é possível compará-la com a média de referência de 68 pontos (Lewis, 2018); a descrição das respostas como positivas pelos autores não substitui a medida. Considerando a observação de Harrison, Flood e Duce (2013) sobre a carga cognitiva de interações móveis realizadas durante o deslocamento, o problema observado (Quadro 12) está ligado a esse ponto: a instrução de curva dada ao chegar ao checkpoint exigiu que os participantes recorressem à planta para ajustar a direção, o que ilustra o custo de decisões tomadas no momento da confirmação; ele foi breve e resolvido sem auxílio, em bancada e sem deslocamento, de modo que o efeito em movimento não foi avaliado.

### 13.7 Ajustes de consistência feitos no V3

- UNIP como local do teste trocada por "bancada" em 6.3 e nas limitações (3.2 mantém a menção só para explicar a mudança de plano).
- Mitigação descrita como "planejada" onde já está implementada: 4.7, Quadro 7, 5.6, 7.1 (sensores e alteração do destino com recálculo continuam planejados).
- Números de testes: 1.350 (1º/11/2026) mantido com a rodada de 7/12/2026 (1.946 aprovados e 1 falha instável por rodada) no Resumo, Abstract, 6.2 e Conclusão.
- Campo `[DATA]` da 3.6.5 trocado por: adaptações de M3.2 e M3.4 definidas em 7/12/2026, antes das sessões de 8/12/2026.
- Sumário e lista de quadros: o documento atualiza os campos ao abrir no Word.
