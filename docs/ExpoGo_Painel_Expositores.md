# ExpoGo — Painel dos Expositores

> Implementado em 2026-11-14 sobre as contas, os vínculos, as permissões e
> os convites da F6.1/F6.2. Este documento registra o que o painel faz, as
> regras de acesso e os contratos que o app Flutter vai consumir. **O app
> ainda não consome nenhuma destas rotas**: feed, curtidas, comentários e
> métricas dependem da instrumentação do app, em etapa posterior.

## 1. Acesso

- **Habilitação:** só o administrador do ExpoGo. Ele cria o espaço da
  empresa na edição, associa o cadastro, habilita e gera o convite do
  responsável. Isso já existia (F6.2). O cadastro no catálogo não dá
  acesso a ninguém.
- **Ativação:** o convite é aceito em `/portal/convite`, com o código (ou o
  link `.../convite#t=<código>`, em que o código vai no fragmento e não é
  enviado ao servidor).
  - Quem já tem conta entra com e-mail e senha.
  - Quem não tem cria a conta **com o e-mail do convite**, já verificada.
  - O código é de uso único, tem validade de 7 dias e vale só para aquele
    e-mail. Ele chega por e-mail, quando houver provedor, ou pelo canal
    seguro de quem o gerou, e é a prova de posse do endereço.
- **Quem entra no portal:** o responsável e todo funcionário com ao menos
  uma permissão (`PORTAL_PERMISSIONS`). Antes, só o responsável e o
  delegado entravam. A regra foi ampliada para que o vendedor publique pelo
  painel. Funcionário sem nenhuma permissão continua sem acesso.
- **Permissões:** cada página confere a sua:

| Permissão | O que libera |
|---|---|
| `publicacoes.publicar` | Criar, editar, publicar, retirar e excluir **as próprias** publicações |
| `publicacoes.gerir` | O mesmo para **todas** as publicações da empresa |
| `estatisticas.ver` | Painel de indicadores |
| `equipe.gerir` | Convidar vendedores, definir permissões, suspender, reativar e revogar (delegação, só concedida pelo responsável) |

- **Revogação:** quem perde o acesso ao portal tem as sessões de portal
  encerradas na mesma transação. Isso vale para:
  - suspensão ou revogação do vínculo;
  - retirada de todas as permissões;
  - suspensão da empresa pelo administrador.

  Além disso, toda requisição revalida o vínculo e a empresa
  (`app/authz.py`). Antes de confirmar, a sessão é reconferida com a conta
  travada (regra E5-B).
- **Sessão no navegador:** o token da sessão de portal fica só no cookie
  de sessão assinado (HttpOnly, SameSite=Lax, `Secure` em produção). Todo
  formulário leva CSRF.
- **Várias empresas:** a conta escolhe o contexto em `/portal/empresas`.
  Todas as rotas têm o espaço na URL, e o espaço de outra empresa responde
  404.

## 2. Convites da equipe sem e-mail

Sem provedor de e-mail configurado, o convite do vendedor é gerado e o
código aparece **uma vez** para quem o gerou (`Cache-Control: no-store`),
como o convite do administrador (F6.2/E2). O código nunca é gravado: só o
hash. Com provedor configurado, o mesmo fluxo envia o e-mail.

## 3. Publicações

- **Campos:**
  - título: de 3 a 120 caracteres;
  - descrição: até 2.000 caracteres, texto simples;
  - imagens: até 6, PNG ou JPEG, até 5 MB e 6.000 px por lado.
- **Validação das imagens:** o tipo é conferido pelo conteúdo, não pela
  extensão. Os arquivos ficam fora do banco, endereçados pelo SHA-256.
  São servidos com `nosniff`, `Content-Security-Policy: default-src
  'none'; sandbox` e `Content-Disposition: inline`.
- **Ciclo:** rascunho → publicada ⇄ retirada.
  - A exclusão é lógica, com confirmação: a publicação some do painel e do
    feed.
  - As imagens sem uso são apagadas depois do commit.
  - O histórico (`publication_events`) fica.
- **Vínculos de cada publicação:** pertence ao **espaço** da empresa, que é
  estável na edição, e à edição. O estande e o código do expositor vêm da
  revisão de referência: a publicada ou, sem ela, a mais recente.

## 4. Feed do comprador (contrato para o app)

Todas as rotas estão sob `/api/v1`.

| Rota | Autenticação | Descrição |
|---|---|---|
| `GET /feed/{edicao}?limit=&before=` | pública | Publicadas, de empresas **ativas**, da mais recente para a mais antiga. `next_before` para a próxima página. |
| `GET /feed/{edicao}/publicacoes/{id}` | pública | Detalhe. |
| `GET /feed/imagens/{image_id}` | pública | Imagem de publicação visível. |
| `POST/DELETE /feed/publicacoes/{id}/curtida` | sessão do app | Curtir e desfazer, idempotente (uma por conta). |
| `GET /feed/publicacoes/{id}/comentarios` | pública | Autor = nome público ou "Visitante", nunca o e-mail. |
| `POST /feed/publicacoes/{id}/comentarios` | sessão do app | 1 a 500 caracteres; 20 por conta a cada 10 min. |
| `DELETE /feed/publicacoes/{id}/comentarios/{cid}` | sessão do app | Só o próprio. |

**Cada item do feed** traz:
- `id`, `title`, `body`, `published_at` e `images[]` (`url`, `width`,
  `height`);
- `likes`, `comments` e `liked_by_me`, preenchido só com a sessão do app;
- `exhibitor`, com `space_id`, `name`, `category` e:
  - `code`: o id do expositor no catálogo do app (ex.: `EXP201`), para o
    "Como chegar";
  - `stands[]`, com `code`, `label` e `arrival_node_id`.

**Identidade do comprador:** curtir e comentar exigem a sessão do app
(`Authorization: Bearer`, finalidade `mobile`), de uma conta verificada.
A sessão de portal é recusada (403). Nenhum e-mail ou identificador
informado pelo cliente vale como prova. **Dependência:** o cadastro de
contas exige o envio do e-mail de verificação. Sem provedor configurado,
compradores não conseguem criar conta, e curtidas e comentários ficam
prontos no servidor, mas sem uso real.

## 5. Métricas (contrato para o app)

`POST /api/v1/metricas/{edicao}/eventos` recebe:

```json
{"events": [{"event_id": "<uuid>", "kind": "rota_solicitada",
             "exhibitor_code": "EXP201",
             "occurred_at": "2026-11-14T15:02:11-03:00",
             "publication_id": "<opcional: id público da publicação>"}]}
```

A resposta é `{"accepted": n, "duplicates": n, "rejected": [{"event_id",
"reason"}]}`.

**Tipos de evento:**
- `rota_solicitada`: toque em "Como chegar";
- `navegacao_iniciada`;
- `chegada_confirmada`: "Cheguei aqui" no checkpoint final;
- `visita_marcada` e `visita_desmarcada`: marcação manual na lista de
  visitas;
- `favorito_adicionado` e `favorito_removido`.

**Regras de recebimento:**
- `event_id` é um UUID gerado no aparelho e único no servidor. Reenviar o
  lote (offline, nova tentativa) não duplica nada.
- `occurred_at` é obrigatório, com fuso. São recusados momentos mais de
  10 min no futuro ou com mais de 90 dias. O servidor grava também o
  momento de recebimento.
- O código do expositor precisa estar associado a **um** espaço da edição.
  A publicação, quando informada, precisa ser da mesma empresa.
- Até 200 eventos por lote e 120 lotes por IP a cada 10 min.
- Não há identificação do visitante no evento: não se contam visitantes
  únicos.
- Uma chegada confirmada **não** é prova de presença física.

## 6. Painel de indicadores

Período de 7, 30 ou 90 dias, "desde a habilitação" ou personalizado, em
horário de Brasília. A troca de edição/empresa é pelo contexto.

**Cartões:**
- rotas solicitadas;
- navegações iniciadas;
- chegadas confirmadas;
- taxa de conclusão: chegadas ÷ navegações iniciadas, "—" sem navegações;
- favoritos adicionados (e removidos);
- marcados como visitados;
- curtidas e comentários no período;
- publicações no ar e total.

**Gráficos diários:** rotas, navegações, chegadas e curtidas.

**Tabela por publicação:** curtidas, comentários e rotas solicitadas a
partir dela.

Tudo vem dos registros gravados. Sem registros, o painel mostra zero ou
"sem registros".

## 7. Dependências restantes

- **App Flutter:**
  - consumir o feed, curtidas e comentários;
  - enviar os eventos de métricas, com fila offline e `event_id`;
  - ligar o "Como chegar" ao `exhibitor.code`.

  Até lá, os indicadores de navegação ficam em zero no uso real.
- **E-mail (SMTP):** sem provedor, os convites são repassados
  manualmente, e compradores não conseguem criar conta.
- **Produção:** HTTPS e `EXPOGO_INVITE_BASE_URL` apontando para
  `https://<host>/portal`.
