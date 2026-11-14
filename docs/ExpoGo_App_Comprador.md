# ExpoGo — App do comprador (integração com os painéis)

> Implementado em 2026-11-14/15 sobre o app existente, que já tinha mapa,
> rotas, checkpoints, Minha Feira, relatórios e sincronização de uma
> edição. Este documento registra o que foi acrescentado, como cada fluxo
> funciona e o que depende de configuração externa.

## 1. Servidor

O endereço vem do build:

```
flutter build apk --release --dart-define=EXPOGO_SYNC_URL=https://<servidor>
```

Sem ele, o app funciona só com os dados locais: mapa, busca, rotas e Minha
Feira. Edições, novidades, conta e envio de métricas ficam indisponíveis,
e a tela de cada um avisa isso. Em release, só HTTPS é aceito; HTTP só em
desenvolvimento e só para o próprio computador.

Todas as chamadas passam por `ApiClient`, com as mesmas regras do cliente
de pacotes:
- nenhum redirecionamento é seguido;
- há prazo por etapa e prazo total;
- o tamanho das respostas é limitado;
- o token só vai no cabeçalho `Authorization`, nunca em log ou mensagem.

## 2. Edições

1. Depois do boot, em segundo plano, o app consulta `GET /api/v1/edicoes`
   e guarda o catálogo em `expogo_edicao.json`, para uso offline.
2. A edição-alvo é:
   - a que o comprador escolheu (Mais → Edição da feira);
   - senão, a padrão do catálogo;
   - senão, a ativa.
3. Se o alvo é outra edição, o `PackageUpdater` baixa o pacote dela por
   hash, confere tamanho e SHA-256 de cada arquivo e deixa o pacote
   **pendente**.
4. **A troca só acontece no próximo boot**, sem rota ativa. A regra de
   ativação (`decideActivation`) aceita outra edição só quando ela é o
   alvo explícito.
5. Na ordem de preferência, o boot usa:
   - o pacote pendente validado;
   - a cópia guardada mais nova da edição;
   - o pacote embutido, se for da mesma edição.

   Sem nenhum deles, continua a edição em uso. Um pacote incompleto ou
   corrompido nunca substitui o válido.
6. As cópias de cada edição ficam guardadas, então voltar para a 2026
   funciona mesmo sem rede.
7. O Minha Feira abre depois do boot, na edição ativa. Favoritos, visitas
   e gastos são separados por edição, e os da edição anterior ficam
   guardados.

## 3. Novidades (feed)

- **Aba Novidades:** `GET /api/v1/feed/{edição ativa}`, com paginação.
  Leitura sem conta. As imagens têm limite de tamanho e cache em memória.
  Erro ou falta de rede mostram uma mensagem e não afetam o mapa.
- **Como chegar:** procura o código do expositor (`exhibitor.code`) no
  catálogo **local** da edição e abre o mesmo fluxo do "Criar rota até
  aqui". Se o expositor não está no mapa da edição em uso, avisa e não
  cria rota.
- **Curtidas e comentários:** só com a conta. A curtida mostra o total
  confirmado pelo servidor, e uma falha não simula curtida. Um 401 encerra
  a sessão local.

## 4. Conta do comprador

Usa só o que o backend tem, na seção Mais → Minha conta:
- **Entrar:** `POST /auth/login`. Exige conta com e-mail verificado; a
  sessão do app vale 30 dias, e o token fica no armazenamento seguro do
  sistema (`flutter_secure_storage`).
- **Criar conta e confirmar:** `POST /auth/register` e
  `POST /auth/email/verify`, com o código recebido por e-mail.
- **Sair:** `POST /auth/logout`.

**Dependência:** o cadastro e a confirmação exigem o envio de e-mail pelo
servidor (SMTP). Sem ele, o servidor responde 503, e o app explica que só
contas já confirmadas podem entrar. O app nunca marca um e-mail como
verificado.

## 5. Métricas

Os eventos ficam numa fila local (`expogo_eventos.db`), com `event_id`
(UUID v4) e o momento real. São eles:

| Evento | Quando |
|---|---|
| `rota_solicitada` | "Como chegar" (feed, com a publicação) e "Criar rota até aqui" |
| `navegacao_iniciada` | início da navegação, com `journey_id` novo |
| `chegada_confirmada` | "Cheguei aqui" no último checkpoint, mesma `journey_id` |
| `favorito_adicionado` / `favorito_removido` | Minha Feira, só expositores |
| `visita_marcada` / `visita_desmarcada` | marcação manual no Minha Feira |

**Envio:**
- só com a sessão do app de conta verificada, em lotes de até 200;
- um evento só sai da fila depois da resposta do servidor (aceito,
  duplicado ou recusado);
- sem conta ou sem rede, fica guardado;
- eventos com mais de 89 dias são descartados.

Gastos e orçamento nunca entram na fila. Chegada confirmada não é prova de
presença física.

## 6. Navegação: corrigir a localização e corredor bloqueado

O menu "…" na tela de navegação tem quatro ações separadas:

- **Corrigir minha localização:** o comprador escolhe um ponto navegável
  (lado de expositor, cruzamento ou POI) e a rota é refeita até o mesmo
  destino.
- **Informar corredor bloqueado:** o comprador escolhe um trecho restante
  da rota. As arestas dele saem de uma **cópia em memória** do grafo, só
  nesta jornada, e a rota é refeita a partir do último checkpoint
  confirmado. Dá para desfazer.
- **Alterar destino:** encerra esta rota e começa outra.
- **Encerrar navegação.**

Em todo recálculo, a rota e o progresso atuais só são trocados se a nova
rota for encontrada. Sem alternativa, nada muda e o app diz por quê. O
grafo certificado nunca é alterado, e o roteador é o mesmo
(`RecommendedRouteService` com `MulticriteriaRouter`).

## 7. Limitações reais

- **Sensores:** não foram usados para alertas de desvio nesta etapa. O
  módulo de confiança continua experimental e fora do fluxo (CLAUDE.md
  §23.1). Alertas por sensor exigiriam validação física, que não houve.
- **Correção de localização:** é feita pela lista de pontos com busca, não
  por toque na planta.
- **Validação física:** a troca de edição e o envio de métricas foram
  testados contra servidores locais que imitam a API. Ainda falta
  validar com o backend real e em aparelho.
- **Conta:** sem SMTP, compradores novos não conseguem criar conta, e por
  isso não há curtidas, comentários nem envio de métricas no uso real.
