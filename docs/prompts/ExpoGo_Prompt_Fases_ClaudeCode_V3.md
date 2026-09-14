# ExpoGo — Prompt de implementação por fases (V2)

Projeto de TCC: aplicativo de navegação indoor para a ABCasa Fair.
A **base espacial já está pronta e validada**. Esta etapa é implementação.

---

> **Leia antes:** `ExpoGo_Decisoes_A_B_C.md` fecha três conflitos entre este prompt e o
> `CLAUDE.md` — peso não é metro, o Módulo 5 não entra no novo fluxo, e a conversão do eixo Y.
> O `CLAUDE.md` deve ser atualizado antes de autorizar a Fase 1.

## Arquivos de entrada

| Arquivo | Conteúdo |
|---|---|
| `grafo/nos.csv` | 1.099 nós |
| `grafo/arestas.csv` | 2.127 arestas |
| `grafo/ExpoGo_Grafo.xlsx` | os dois acima + aba LEIA-ME |
| `ExpoGo_ABCasa_Base_Espacial_VALIDADA.xlsx` | 372 expositores, pontos de aproximação, ordem dos quarteirões |
| `ExpoGo_ABCasa_POIs_Zonas_Barreiras.xlsx` | POIs, banheiros, barreiras, zonas, controles de acesso |
| `ExpoGo_Referencias_Ponto.xlsx` | 885 rótulos para a tela de confirmação de origem |

**Organização:** só `nos.csv` e `arestas.csv` vão para `assets/base_espacial/` e são
declarados no `pubspec.yaml`. As planilhas são fonte de desenvolvimento e ficam em
`data/source/`, fora do APK. Se o app precisar de outros dados em runtime, gerar CSV ou JSON
a partir delas.

---

## Regras invioláveis

Não são preferências. Quebrar qualquer uma produz rota errada sem gerar erro visível.

1. **O peso não é metro.** É comprimento geométrico relativo em unidades da planta.
   Nunca converter, nunca exibir. Serve só para comparar custos.

2. **Barreiras são ausência de aresta.** Não há lista a consultar em tempo de execução:
   as arestas simplesmente não existem. **Não reconstruir a malha a partir do grid completo
   de ruas e avenidas** — isso ressuscitaria ligações inexistentes, como a Rua 6 atravessando
   o pavilhão.

3. **POI, POI_WC e CONTROLE são destino, não passagem.** O roteador não pode expandir
   *através* desses nós. Sem essa regra, um banheiro ligado a duas avenidas vira atalho
   gratuito entre elas — erro que já ocorreu na construção desta base.

4. **Usar os arquivos como fonte.** Não deduzir posições a partir de nomes de rua ou avenida.

---

## FASE 0 — Auditoria do repositório

O ExpoGo já tem implementação anterior: `GraphNode`, `GraphEdge`, A*, SQLite, câmera,
sensores. **Não criar arquitetura paralela.**

Antes de escrever qualquer código:

1. Ler o `CLAUDE.md` do repositório
2. Inspecionar as classes e repositórios existentes de grafo e roteamento
3. Rodar `flutter analyze` e a suíte de testes atual; registrar o estado inicial
4. Mapear o que é reaproveitável e o que precisa mudar para acomodar a nova base
5. Propor o plano de alteração **antes** de executar

Não apagar nem reescrever módulos estáveis sem necessidade demonstrada.

---

## FASE 1 — Carregar e validar o grafo

**Critérios de aceite — verificar por tipo, não só o total:**

| Tipo de nó | Esperado |
|---|---|
| APROXIMACAO | 885 |
| CRUZAMENTO | 165 |
| POI_WC | 32 |
| POI | 14 |
| CONTROLE | 3 |
| **Total** | **1.099** |

| Tipo de aresta | Esperado |
|---|---|
| ACESSO | 1.763 |
| CORREDOR | 293 |
| ACESSO_WC | 35 |
| ACESSO_POI | 33 |
| PORTAO | 3 |
| **Total** | **2.127** |

Mais:
- Busca em largura a partir dos 3 nós `CONTROLE` alcança **todos** os 1.099
- Nenhum nó `APROXIMACAO` sem aresta
- Nenhuma aresta apontando para nó inexistente

Se qualquer critério falhar, **parar e reportar**. Não seguir para a Fase 2.

---

## FASE 2 — Roteamento

### O critério

Minimizar o número de mudanças de via, **sujeito a** distância ≤ 1,02 × distância mínima.
Em empate de curvas, menor distância.

Medição em 150 pares aleatórios da base:

| Critério | Pernas | Excesso médio | Pior caso |
|---|---|---|---|
| Distância pura | 4,01 | 0% | 0% |
| Penalidade fixa 150 | 2,85 | 1,68% | 14,7% |
| **Tolerância 2%** | **2,74** | **0%** | **0%** |

A tolerância deve ser **configurável**.

### Algoritmo — atenção à poda

```
1. Dmin = menor distância entre origem e destino (Dijkstra ou A*)
2. limite = Dmin * 1.02
3. buscar a rota de menor número de mudanças de via com distância <= limite
4. empate em curvas -> menor distância
```

**Cuidado crítico na etapa 3.** O estado é `(nó, via de chegada)` — a via importa porque
a troca de via é o que se conta. Mas **não basta guardar o melhor (curvas, distância) por
estado e descartar o resto**: um caminho que chega com *mais curvas e menos distância* pode
ser o único que ainda cabe no orçamento adiante. Descartá-lo produz "rota não encontrada"
ou rota pior, sem erro aparente.

Duas implementações seguras:

- **Fronteira de Pareto por estado** — guardar o conjunto de pares `(curvas, distância)`
  não dominados; descartar só o que for dominado nas duas dimensões.
- **Busca indexada por curvas** — para k = 0, 1, 2, … testar se existe caminho com no
  máximo k trocas dentro do limite; devolver o primeiro k viável.

Com 1.099 nós, qualquer uma roda de sobra.

### Destino com múltiplos pontos

Um expositor tem vários pontos de aproximação — o BTC DECOR tem 7.

**A escolha do ponto de destino é global, não local.** Primeiro obter a menor distância até
*qualquer* ponto do expositor; esse valor define o limite de 2%. Só então escolher, entre
todas as rotas dentro do limite, a de menos mudanças de via.

Não escolher o ponto geometricamente mais próximo e otimizar curvas depois: o resultado
pode ser pior que o ótimo global.

**Origem:** o usuário escolhe o lado (Fase 4). **Destino:** o sistema decide, sem perguntar.

### Heurística

Todas as arestas deste grafo têm peso igual à distância L1 entre as coordenadas dos seus
extremos — inclusive as de acesso a POI, que foram recalculadas. Por isso a heurística de
Manhattan **é admissível** para a etapa 1 (distância mínima).

Ainda assim, **comece com Dijkstra puro na validação**. Com ~1.100 nós o desempenho é
irrelevante, e isso elimina a heurística como fonte de dúvida enquanto o resto é testado.
Trocar por A* depois, verificando que as rotas não mudam.

Para a etapa 3 (minimizar curvas sob restrição) a heurística de distância **não se aplica
diretamente** — o custo primário ali é número de curvas, não comprimento.

---

## FASE 3 — Instruções em texto

Agrupar o caminho em trechos contínuos por via; cada mudança de via vira uma instrução.

**Direção da curva:** produto vetorial entre o vetor de chegada e o de saída no cruzamento.

**Atenção ao eixo Y.** Os CSVs trazem coordenada de imagem (+y para baixo); o domínio do
ExpoGo usa +y para cima, e a conversão acontece na importação (ver `ExpoGo_Decisoes_A_B_C.md`,
item C). O sinal do produto vetorial depende de qual das duas você está usando:

| Convenção | Regra |
|---|---|
| CSV cru, +y para baixo | cross > 0 → **direita** |
| Domínio ExpoGo, +y para cima | cross > 0 → **esquerda** |

Como as instruções são geradas sobre coordenadas já convertidas, vale a **segunda** linha.
Se isso passar despercebido, todas as instruções trocam esquerda por direita de forma
sistemática — erro consistente e difícil de notar em teste isolado.

Formato esperado:

```
1. Saindo de DECÔ, siga pela Rua 11 até o cruzamento com a Avenida Q e vire à direita.
2. Siga pela Avenida Q: GIRA IMPORT fica à sua direita.
```

**Casos com tratamento próprio:**

- **Última perna** — funde com a chegada, não vira frase solta.
- **Origem e destino na mesma via** — uma frase só, sem citar cruzamentos.
- **Banheiro TERMINAL** — "siga até o fim da {via}". Não repetir o nome da via duas vezes
  nem usar o nome completo do módulo, longo demais para uma instrução.
- **Transição sem curva detectável** — dizer "siga pela {via} até a {próxima}" e **omitir a
  direção**. Não inventar continuidade como "que vira a Avenida E": a Rua 9 não vira Avenida
  E; a pessoa chega ao fim de uma e entra na outra.

**Teste:** gerar instruções para algumas centenas de pares aleatórios e procurar frases
absurdas — via repetida, "cruzamento" entre duas avenidas, instrução vazia.

---

## FASE 4 — Interface

**Tela 1** — busca do expositor de destino, por nome ou categoria.

**Tela 2** — confirmação do lado da origem. Aparece **só quando o expositor de partida tem
mais de um ponto de aproximação** (342 dos 372 têm). Usar a coluna `Rótulo para o app` de
`ExpoGo_Referencias_Ponto.xlsx`, que já desambigua os stands grandes:

```
Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 9
Rua 8 — entre a Avenida I e a Avenida J — lado da Rua 7
```

**Tela 3** — a rota passo a passo, com o mapa.

**Zonas:** 17 POIs e 7 banheiros ficam na zona pública, antes do controle de acesso, e não
recebem rota — a planta não desenha a circulação daquela área. Devem aparecer na busca com
aviso de que ficam fora da área de expositores.

---

## FASE 5 — Validação final

- Rota entre todos os pares de expositores: **nenhuma pode falhar**
- Rotas com custo acima de 3× a distância geométrica direta: **sinalizar para inspeção
  manual**, não reprovar. Uma barreira legítima pode obrigar desvio grande.
- Instruções geradas para amostra grande, revisadas à procura de frases sem sentido
- Rotas desenhadas sobre a imagem da planta e conferidas por quem conhece a feira

---

## Limitações conhecidas (registrar no TCC, não corrigir)

- **Coordenadas aproximadas.** Assume-se que cada rua corre num único eixo Y. Não é exato
  perto da diagonal do canto nordeste.
- **Posição dentro do quarteirão.** Stands distribuídos proporcionalmente pela ordem na
  fileira, não medidos individualmente.
- **20 expositores com status PROVÁVEL.** Dúvida sobre o *nome*, não o endereço — rótulo
  truncado na planta. Ex.: a planta escreve "LILIAN GIFT DESK", a lista traz "LILIAN GIFT
  DESIGN".
- **"XTRAN"** aparece na planta e não consta na lista oficial.
- **Faixa ciano.** Cinco stands (ALUMÍNIO NACIONAL, LEHAVÍ, XDX, JAVICK BY SUTT, MAI HOME)
  têm faixa de natureza não confirmada. Tratada como fechamento nos quatro primeiros, por
  alinhamento vertical contínuo somado a observação de campo.
- **Zona pública sem malha.** A planta não desenha corredores ali.
- **Critério "escadinha" não implementado.** Mesma distância do mínimo, 6,13 pernas, mas
  passa por 139 stands contra 98 — candidato a "rota panorâmica" numa versão futura.

---

## Ordem de execução

Fase 0, depois 1 e 2, com os critérios de aceite verificados. Só então 3 e 4.

**Se um critério estrutural falhar, parar e reportar.** Não autorizar interface nem
instruções enquanto o grafo não estiver carregando e roteando corretamente.

O histórico deste projeto justifica o rigor: durante a construção da base apareceram
corredores atravessando stands, barreiras furadas por arestas de acesso, POIs virando
atalho, nós posicionados no cruzamento errado e IDs invertidos que deixaram 90% do grafo
inalcançável. **Todos passavam nos testes superficiais.** Cada um só caiu em verificação
geométrica ou inspeção visual das rotas.
