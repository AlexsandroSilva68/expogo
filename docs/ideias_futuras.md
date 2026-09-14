# Ideias Futuras — ExpoGo

Este documento registra ideias levantadas durante o desenvolvimento do ExpoGo.

As funcionalidades descritas aqui são possibilidades de evolução do sistema e
não fazem parte automaticamente do MVP ou do escopo atual do projeto.

A inclusão de uma ideia neste documento não representa compromisso de
implementação. As funcionalidades serão avaliadas posteriormente considerando
relevância para o problema, complexidade, tempo disponível e estágio de
desenvolvimento do projeto.

---

## 1. Dois modos de navegação até o destino

Após selecionar um expositor ou ponto de interesse, permitir que o usuário
escolha como deseja acompanhar a rota calculada pelo ExpoGo.

### Possíveis modos

- Navegação guiada pela câmera utilizando HUD e indicações direcionais.
- Navegação pela planta digital, exibindo a rota como uma linha sobre o mapa.

Os dois modos deverão utilizar a mesma rota calculada pelo algoritmo A*,
alterando apenas a forma de apresentação ao usuário.

---

## 2. Busca inteligente de destinos

Permitir consultas mais específicas para encontrar expositores ou pontos de
interesse de acordo com critérios definidos pelo visitante.

Exemplos:

- "Quero os 4 expositores de flores mais próximos."
- "Quais são os 5 expositores de cozinha mais próximos da Praça de Alimentação?"
- "Quais expositores desta categoria estão mais próximos de mim?"

O sistema poderá combinar informações de categorias, localização dos
expositores e custo das rotas no grafo.

Como evolução, poderá ser estudado o uso de IA para interpretar consultas em
linguagem natural e convertê-las em critérios estruturados de busca.

---

## 3. Descoberta de novos expositores

Criar uma funcionalidade para visitantes que não possuem um expositor
específico em mente e desejam descobrir empresas durante a feira.

O visitante poderá informar uma categoria de interesse, como:

- Cozinha
- Flores
- Decoração
- Móveis
- Utilidades domésticas

O ExpoGo apresentará expositores compatíveis e poderá ordená-los utilizando
critérios como proximidade pela rota navegável.

A funcionalidade poderá ajudar o visitante a descobrir empresas que não
estavam inicialmente em seu planejamento de visita.

---

## 4. Lista de visitas

Permitir que o visitante crie uma lista com os expositores que pretende
visitar durante a feira.

Possíveis recursos:

- Adicionar expositor à lista.
- Remover expositor.
- Marcar expositor como visitado.
- Visualizar expositores pendentes.
- Acompanhar quantidade de visitas realizadas.

Como evolução futura, poderá ser estudada uma funcionalidade para sugerir uma
ordem de visita que reduza o deslocamento total entre os expositores.

---

## 5. Favoritos

Permitir que o visitante marque expositores como favoritos.

Os favoritos poderão ser acessados posteriormente em uma área específica do
aplicativo e utilizados como apoio ao planejamento da visita.

Possível integração futura com a lista de visitas.

---

## 6. Avaliação de expositores

Permitir que visitantes registrem uma avaliação sobre os expositores
visitados.

Possíveis informações:

- Nota.
- Comentário.
- Registro de que o expositor foi visitado.

A implementação deverá ser avaliada posteriormente devido à necessidade de
armazenamento, identificação do usuário e possível moderação de conteúdo.

---

## 7. Planta digital interativa

Transformar a planta da feira em uma interface digital navegável dentro do
ExpoGo.

A planta poderá apresentar:

- Estandes.
- Ruas e corredores.
- Entradas e saídas.
- Banheiros.
- Praça de alimentação.
- Outros pontos de interesse.
- Localização dos expositores.
- Rota calculada pelo A*.

A planta digital também poderá servir como alternativa à navegação utilizando
a câmera.

---

## 8. Controle de orçamento da visita

Permitir que compradores definam previamente quanto pretendem gastar durante
a feira e acompanhem esse orçamento conforme realizam visitas e negociações.

Exemplo:

Orçamento definido: R$ 30.000

- Stand A: R$ 8.000
- Stand B: R$ 3.500
- Stand C: R$ 5.200

Total utilizado: R$ 16.700
Saldo disponível: R$ 13.300

### Possíveis funcionalidades

- Definir orçamento inicial da feira.
- Registrar valor gasto ou negociado em cada expositor.
- Consultar total utilizado.
- Consultar saldo disponível.
- Visualizar histórico de gastos por expositor.
- Associar um gasto ao expositor visitado.

### Motivação

Durante a observação do ambiente de feiras, foi identificado que alguns
visitantes/compradores utilizam cadernos, papéis e pranchetas para registrar
negociações e acompanhar gastos realizados durante o evento.

A funcionalidade poderá digitalizar parte desse processo e integrar o
planejamento financeiro à experiência de visita.

### Evoluções possíveis

Futuramente poderão ser estudados:

- Relatórios de gastos.
- Gastos por expositor.
- Gastos por categoria.
- Comparação entre orçamento planejado e realizado.
- Dashboards.
- Exportação dos registros.

---

## 9. Lista planejada de expositores + orçamento

Integrar a lista de visitas ao controle de orçamento.

O visitante poderá planejar quais empresas pretende visitar e, após cada
visita, registrar valores gastos ou negociados naquele expositor.

Fluxo possível:

Selecionar expositor
→ adicionar à lista
→ navegar até o expositor
→ marcar como visitado
→ registrar gasto/negociação
→ atualizar orçamento disponível.

Essa integração poderá transformar o ExpoGo não apenas em uma ferramenta de
localização, mas também em uma ferramenta de apoio ao planejamento da visita.

---

## 10. HUD direcional aprimorada

Evoluir a interface atual de navegação pela câmera.

Possibilidades:

- Setas direcionais com design mais moderno.
- Animações suaves.
- Indicação visual de curvas.
- Indicação de distância até o próximo checkpoint.
- Mensagens antecipadas como "prepare-se para virar".
- Rastro visual 2D acompanhando a seta.

O rastro deverá ser apenas um elemento visual da HUD, sem representar
ancoragem espacial no ambiente real.

Uma eventual navegação com elementos verdadeiramente ancorados no espaço
utilizando ARCore/ARKit deverá ser tratada como uma evolução separada.

---

## 11. Integração com dispositivos externos

Estudar futuramente a possibilidade de utilizar dispositivos externos para
fornecer evidências adicionais de movimento.

Exemplos:

- Smartwatch.
- Pulseiras.
- Sensores IMU.
- Dispositivos Bluetooth.
- Tecnologias de posicionamento como UWB.

O objetivo seria avaliar se esses dispositivos poderiam melhorar a estimativa
de deslocamento ou fornecer informações complementares aos sensores do
smartphone.

Essa funcionalidade não deverá tornar o uso de hardware externo obrigatório,
pois o ExpoGo deve buscar compatibilidade com diferentes smartphones dos
visitantes.

---

## Observação geral

Estas ideias deverão ser reavaliadas após a conclusão e validação do núcleo
atual do ExpoGo.

Antes de qualquer implementação, cada funcionalidade deverá ser analisada
quanto a:

- contribuição para o problema principal;
- complexidade técnica;
- dependências;
- tempo disponível;
- impacto no escopo do TCC;
- possibilidade de reaproveitamento da arquitetura existente.

Nenhuma funcionalidade registrada neste documento deve ser implementada
automaticamente sem uma decisão explícita de incorporá-la ao roadmap.