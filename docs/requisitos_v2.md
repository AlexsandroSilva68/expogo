# Requisitos V2 — ExpoGo: Sistema de Navegação Indoor com Orientação Visual Guiada

> Este documento é a referência de requisitos consultada durante a
> implementação (ver `CLAUDE.md`, seção 20–21). Ele reflete a arquitetura já
> fechada do projeto. Não adicione, remova ou reinterprete requisitos aqui
> sem que isso seja pedido explicitamente — se uma dúvida de implementação
> não estiver coberta por um requisito existente, sinalize a lacuna em vez
> de assumir um comportamento novo.

## Como ler este documento

Cada requisito tem um código (RF/RN/RNF) e uma tag de status:

- **`[MVP]`** — faz parte do núcleo obrigatório, implementar na ordem definida no `CLAUDE.md` (seção 23).
- **`[P2/P3]`** — fora do MVP; não implementar antes do núcleo estar completo e validado.
- **`[FUTURO]`** — funcionalidade explicitamente futura/desejável, condicionada a sobra de tempo após o MVP.

---

## 1. Requisitos Funcionais

### 1.1 Localização inicial e desambiguação

| Código | Descrição | Status |
|---|---|---|
| RF01 | Permitir a seleção da localização inicial a partir de pontos previamente cadastrados no grafo. Não aceitar coordenadas livres. | `[MVP]` |
| RF02 | Disponibilizar autocomplete para a localização inicial, restringindo a seleção a pontos válidos cadastrados. | `[MVP]` |
| RF03 | Solicitar o lado/ponto de referência quando a origem selecionada possuir múltiplas frentes possíveis (ex.: estande com acesso por mais de um corredor). | `[MVP]` |

### 1.2 Destino e busca

| Código | Descrição | Status |
|---|---|---|
| RF04 | Permitir a seleção de um destino cadastrado, incluindo expositor e ponto de interesse. | `[MVP]` |
| RF05 | Permitir a pesquisa de expositores pelo nome, inclusive offline, a partir dos dados sincronizados no SQLite local. | `[MVP]` |
| RF22–RF29 | Categorias, subcategorias, palavras-chave, busca por categoria/proximidade, quantidade solicitada de expositores, pontos de interesse próximos, assistente com IA. | `[P2/P3]` |

### 1.3 Grafo e roteamento

| Código | Descrição | Status |
|---|---|---|
| RF06 | Representar o ambiente navegável como um grafo local (nós e arestas), executado e persistido no próprio aplicativo. | `[MVP]` |
| RF07 | Garantir que rotas nunca utilizem conexões fisicamente impossíveis. Áreas não navegáveis (paredes, interior de estandes) **não geram aresta no grafo** — não são representadas como aresta com flag `false` (ver `CLAUDE.md`, seção 7). | `[MVP]` |
| RF07.1 | Permitir que uma aresta fisicamente existente seja marcada como `ativa`/`inativa`, para bloqueio temporário de um trecho (ex.: corredor interditado). Opcional para a primeira versão do MVP. | `[MVP]` (opcional na primeira entrega) |
| RF08 | Associar a cada aresta uma distância aproximada em metros, como dado cadastrado (medido manualmente na UNIP; aproximado na ABCasa quando não houver escala oficial) — nunca calculada a partir das coordenadas dos nós. | `[MVP]` |
| RF09 | Calcular automaticamente uma rota válida entre origem e destino, localmente no aplicativo, via A*. A heurística (distância euclidiana) só deve ser usada quando as coordenadas locais estiverem em escala métrica consistente com as distâncias cadastradas; caso contrário, usar `h(n) = 0` (equivalente a Dijkstra) — ver `CLAUDE.md`, seção 8. | `[MVP]` |
| RF10 | Calcular e apresentar a distância aproximada total da rota encontrada. | `[MVP]` |
| RF09.1 | Quando não existir caminho válido entre origem e destino, retornar um resultado explícito de "sem rota" — nunca lançar exceção não tratada. | `[MVP]` |

### 1.4 Calibração e orientação

| Código | Descrição | Status |
|---|---|---|
| RF11 | Realizar calibração inicial explícita: solicitar que o usuário aponte o aparelho para uma referência conhecida indicada na tela e confirme, estabelecendo a orientação relativa ao grafo. Nunca calibrar automaticamente. | `[MVP]` |
| RF14 | Estimar o deslocamento aproximado do usuário combinando contagem de passos (pedômetro) e orientação relativa, sem depender de posição absoluta. | `[MVP]` |
| RF15 | Acompanhar alterações de orientação do dispositivo via sensor de rotação relativa (sem depender do magnetômetro/bússola como referência principal). | `[MVP]` |

### 1.5 Navegação por HUD

| Código | Descrição | Status |
|---|---|---|
| RF12 | Permitir o início da navegação utilizando a câmera do dispositivo como fundo visual do HUD (sem processamento de imagem). | `[MVP]` |
| RF13 | Exibir uma seta direcional 2D em HUD sobre o vídeo da câmera, indicando a próxima ação de navegação. | `[MVP]` |
| RF41 | Apresentar instrução antecipada (ex.: "prepare-se para virar") ao estimar a aproximação de um ponto de decisão, antes da instrução definitiva. | `[MVP]` |
| AR-3D | Seta de Realidade Aumentada ancorada espacialmente ao ambiente real (ARCore/ARKit). | `[FUTURO]` |

### 1.6 Checkpoints e confiança

| Código | Descrição | Status |
|---|---|---|
| RF16 | Calcular um nível de confiança (alta, intermediária ou baixa) de que o usuário atingiu o próximo checkpoint, combinando distância estimada, rotação observada e o trecho esperado da rota. Heurística por regras — nunca filtro de Kalman ou probabilístico (ver `CLAUDE.md`, seção 15). | `[MVP]` |
| RF16.1 | Confiança alta: avançar automaticamente para a próxima instrução, sem interromper o usuário. Esse avanço **não deve ser tratado como recalibração de posição absoluta** — apenas como atualização do estado da navegação (ver RF16.4 e `CLAUDE.md`, seção 17). | `[MVP]` |
| RF16.2 | Confiança intermediária: solicitar confirmação simples do usuário (ex.: "Chegou ao cruzamento com a Avenida B?"). | `[MVP]` |
| RF16.3 | Confiança baixa: interromper a orientação automática e solicitar recalibração/atualização manual da posição. | `[MVP]` |
| RF16.4 | Somente checkpoints confirmados manualmente, ou por uma referência absoluta conhecida, podem redefinir a posição de referência (recalibração real). Checkpoints detectados automaticamente atualizam o estado da navegação, mas não corrigem a posição de forma absoluta. | `[MVP]` |
| RF17 | Verificar se uma mudança de direção realizada é compatível, em distância e ângulo, com o próximo trecho esperado da rota. | `[MVP]` |
| RF17.1 | Alertar sobre possível direção incorreta quando uma rotação significativa ocorrer muito antes da distância esperada até o próximo checkpoint (ex.: "Possível direção incorreta. Continue em frente"), sem pretensão de precisão absoluta. | `[MVP]` |
| RF18 | Alertar o usuário quando o nível de confiança indicar possível saída da rota. | `[MVP]` |
| RF40 | Identificar perda de confiança no rastreamento e solicitar recalibração antes de continuar com orientação potencialmente incorreta. | `[MVP]` |

### 1.7 Recuperação e chegada

| Código | Descrição | Status |
|---|---|---|
| RF19 | Permitir que o usuário atualize manualmente sua localização a qualquer momento durante a navegação. | `[MVP]` |
| RF20 | Recalcular a rota localmente (A*/SQLite) após atualização manual da localização. | `[MVP]` |
| RF21 | Informar ao usuário quando o ponto de acesso ao destino for alcançado, encerrando a navegação. | `[MVP]` |

### 1.8 Dados, offline e sincronização

| Código | Descrição | Status |
|---|---|---|
| RF42 | Disponibilizar os parâmetros de decisão (distância de proximidade de checkpoint, tolerância angular, confiança mínima, divergência permitida) como valores configuráveis, não fixos no código. | `[MVP]` |
| RF43 | Sincronizar grafo, expositores e categorias do backend (FastAPI) para o banco local (SQLite), em pacote único, quando houver conexão disponível. Sincronização sob demanda, não em tempo real. | `[MVP]` |
| RF44 | Manter a navegação (origem, destino, rota, checkpoints, HUD) integralmente funcional offline após a sincronização inicial dos dados. | `[MVP]` |

### 1.9 Fora do MVP (referência — não implementar agora)

| Código | Descrição | Status |
|---|---|---|
| RF22–RF39 | Categorias avançadas, subcategorias, buscas por proximidade sofisticadas, pontos de interesse próximos, favoritos, histórico de visitas, resumo de visita, mapa da jornada, avaliação por estrelas, assistente com IA, navegação por voz, mapa 2D complementar. | `[P2/P3]` |

---

## 2. Regras de Negócio

| Código | Descrição |
|---|---|
| RN01 | A localização inicial deve corresponder a um ponto previamente cadastrado. |
| RN02 | Uma origem com múltiplas frentes não pode ser utilizada sem a identificação do lado/ponto de referência correspondente. |
| RN03 | O destino de um expositor corresponde a um ponto de acesso cadastrado, nunca ao interior do estande. |
| RN04 | Somente conexões existentes no grafo (fisicamente possíveis) podem compor uma rota. Uma aresta `inativa` (bloqueio temporário) também não pode ser utilizada enquanto assim marcada. |
| RN05 | As distâncias da UNIP são obtidas por medição manual. As distâncias da ABCasa, sem escala oficial, são tratadas como aproximadas — nesse caso, a heurística do A* deve usar `h(n) = 0`. |
| RN06 | No ambiente de validação da UNIP, salas são representadas principalmente por suas portas/pontos de acesso — não é necessário mapear o interior das salas. |
| RN09 | Consultas de proximidade devem usar distância caminhável pelo grafo, nunca distância em linha reta. |
| RN12 | A navegação deve poder ser recuperada por meio de nova indicação manual de localização a qualquer momento. |
| RN13 | A orientação captada pelos sensores é sempre relativa à calibração mais recente — nunca ao norte geográfico. O sistema não deve apresentar nem depender de valores de orientação absoluta. |
| RN14 | Avanço automático de checkpoint, confirmação pontual e recalibração são determinados pelo nível de confiança (RF16) — nunca por confirmação manual obrigatória em todo checkpoint. |
| RN15 | A contagem de passos (pedômetro) é uma estimativa aproximada e nunca deve ser usada isoladamente como posição do usuário. |
| RN16 | A navegação já iniciada não é interrompida pela ausência de conexão com o backend, desde que os dados necessários já tenham sido sincronizados. |
| RN17 | Uma área não navegável (parede, interior de estande) nunca gera uma aresta no grafo — a ausência de conexão é modelada pela ausência da aresta, não por uma flag. Um estado `ativo`/`inativo` só se aplica a conexões fisicamente existentes, para bloqueio temporário. |
| RN18 | Um checkpoint detectado automaticamente (confiança alta) pode avançar o estado da navegação, mas não deve ser tratado como uma correção absoluta de posição. Somente confirmação manual ou referência absoluta conhecida redefine a posição de referência. |
| RN19 | Durante a navegação guiada, pressupõe-se que o usuário mantenha o dispositivo à frente do corpo, em direção aproximadamente compatível com o deslocamento. Esse comportamento é uma premissa de uso, não algo a ser detectado ou compensado pelo sistema no MVP. |

---

## 3. Requisitos Não Funcionais

| Código | Descrição |
|---|---|
| RNF01 | Usabilidade: as funções principais devem ser utilizáveis sem treinamento prévio. |
| RNF02 | Desempenho: consultas e cálculo de rota local devem responder em tempo adequado para uso interativo. |
| RNF03 | Compatibilidade: o aplicativo deve operar em dispositivos Android com câmera, giroscópio/acelerômetro e sensor de passos, sem exigir suporte a ARCore/ARKit no MVP. |
| RNF04 | Responsividade: as interfaces devem se adaptar aos tamanhos de tela suportados. |
| RNF05 | Confiabilidade: o sistema nunca gera deliberadamente rotas por conexões inexistentes ou inativas no grafo. |
| RNF06 | Recuperabilidade: o usuário deve conseguir recuperar a navegação após perda de confiança no rastreamento. |
| RNF07 | Integridade: os dados de pontos, conexões, expositores e categorias devem manter relacionamentos consistentes entre SQLite (local) e PostgreSQL (servidor). |
| RNF08 | Manutenibilidade: a estrutura de dados deve permitir atualizar mapas, expositores e categorias sem alterar significativamente o núcleo de roteamento. |
| RNF09 | Modularidade: roteamento local, dados/sincronização, sensores/heurística e HUD devem ter responsabilidades separadas (ver estrutura de pastas em `CLAUDE.md`, seção 22). |
| RNF10 | Segurança e privacidade: dados de usuário armazenados, quando existirem, devem ter mecanismos adequados de proteção e controle de acesso. |
| RNF11 | Avaliabilidade: a precisão e viabilidade da navegação devem ser mensuradas por testes físicos no ambiente de validação (UNIP), com parâmetros ajustados empiricamente. |
| RNF12 | Disponibilidade offline: a navegação (origem, destino, rota, checkpoints, HUD) permanece funcional sem conexão com o backend após a sincronização inicial. |
| RNF13 | Parametrização: distância de proximidade de checkpoint, tolerância angular, confiança mínima e divergência permitida são configuráveis, não fixos no código-fonte. |

---

## 4. Notas de implementação

- Ao implementar o roteamento (RF09), sempre verificar a origem/qualidade dos
  dados de coordenadas do grafo em uso antes de decidir se a heurística
  euclidiana do A* pode ser aplicada (ver RN05).
- Ao implementar RF16/RF16.4, manter claramente separados, no código, o
  conceito de "avançar o estado da navegação" (o quê o app mostra a seguir)
  do conceito de "corrigir a posição de referência" (recalibração) — não são
  a mesma operação, mesmo quando disparados pelo mesmo evento de confiança
  alta.
- Ao modelar o grafo (RF06–RF08), não criar uma tabela ou campo para
  "navegável = true/false" em arestas — a existência da aresta já é a
  informação de navegabilidade. Reservar um campo `ativo`/`inativo` apenas
  para bloqueio temporário (RF07.1), que é opcional na primeira entrega do MVP.
