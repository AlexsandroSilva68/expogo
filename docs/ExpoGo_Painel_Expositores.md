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
  - Quem não tem cria uma conta **provisória** com o e-mail do convite.
  - O código é de uso único, tem validade de 7 dias e vale só para aquele
    e-mail. Ele chega por e-mail, quando houver provedor, ou pelo canal
    seguro de quem o gerou.
  - **Aceitar o convite não verifica o e-mail** (auditoria, P1): a conta
    continua não verificada. Ela entra no portal (login web) pelo acesso
    empresarial, mas o login do app, as sessões `mobile`, a API de login do
    portal e tudo o que exige identidade verificada continuam recusados
    (`email_not_verified`) até a verificação pelo próprio e-mail.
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

- **Escritas:** cada escrita de publicação revalida, com as linhas
  travadas e no momento da gravação, a empresa, a edição, o vínculo e as
  permissões (`publications.lock_writer`), na ordem espaço → edição →
  vínculo → publicação. Uma revogação, suspensão ou arquivamento
  confirmado depois da conferência da página bloqueia a escrita.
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
  - A exclusão é lógica, com confirmação: a publicação e as imagens dela
    somem do painel e do feed.
  - Os **arquivos** das imagens nunca são apagados pelas operações do
    portal (auditoria, P1): são compartilhados por conteúdo, e apagar
    "o que parece sem uso" pode apagar o arquivo que outra publicação
    acabou de reutilizar. Os órfãos nunca são servidos.
  - O histórico (`publication_events`) fica.
- **Validação das imagens:** além do tipo e das dimensões pelo cabeçalho,
  a imagem é decodificada por inteiro (Pillow) antes de ser guardada.
  Arquivo truncado, só com cabeçalho ou com CRC errado é recusado.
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

`POST /api/v1/metricas/{edicao}/eventos` exige a **sessão do app**
(`Authorization: Bearer <token>`, finalidade `mobile`, conta verificada).
Sem ela, 401; com sessão de portal, 403; conta não verificada, 403. Não há
envio anônimo: nenhum identificador informado no corpo (e-mail, aparelho)
vale como credencial.

**Como o Flutter deve enviar (offline):**
1. Gravar cada evento numa fila local com `event_id` (UUID v4) e
   `occurred_at` (momento do aparelho, com fuso), no momento em que ele
   acontece.
2. Na navegação, gerar um `journey_id` (UUID v4) ao iniciar a rota e
   enviá-lo em `navegacao_iniciada` e na `chegada_confirmada` dessa mesma
   rota.
3. Quando houver rede e sessão válida (renovada por
   `/api/v1/auth/session/refresh` quando preciso), enviar a fila em lotes
   de até 200. Repetir o mesmo lote é seguro: `duplicates` em vez de
   `accepted`. Tirar da fila os `accepted`, os `duplicates` e os
   `rejected` (recusados não mudam com reenvio).
4. Sem conta verificada no aparelho, **não** enviar: os eventos ficam na
   fila (até 90 dias, depois disso o servidor os recusa).

O corpo é:

```json
{"events": [{"event_id": "<uuid>", "kind": "rota_solicitada",
             "exhibitor_code": "EXP201",
             "occurred_at": "2026-11-14T15:02:11-03:00",
             "publication_id": "<opcional: id público da publicação>",
             "journey_id": "<opcional: uuid da jornada de navegação>"}]}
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
- Até 200 eventos por lote; 120 lotes por IP e 60 por conta a cada 10 min.
- `journey_id`, quando presente, precisa ser um UUID (`jornada_invalida`).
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
- taxa de conclusão **por jornada** (auditoria, P2): das jornadas com
  `journey_id` **iniciadas no período** (pelo momento original do início),
  quantas têm `chegada_confirmada` da mesma jornada, em qualquer data
  posterior ao início (chegadas offline ou depois do fim do período
  contam; por isso a taxa de um período pode subir com eventos atrasados).
  Eventos sem jornada entram nas contagens, nunca na taxa. Com menos de 5
  jornadas, mostra "—" (dados insuficientes), nunca um percentual;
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

## Fluxo de convites e acessos (2026-11-15)

Fecha a integração entre o Painel Administrativo, o Portal dos Expositores
e o app. Há um único aplicativo para compradores e vendedores: as funções
de vendedor aparecem só com as permissões informadas pelo backend.

### Passo a passo

1. **Datas da edição** (página da edição → "Datas da feira"): primeiro e
   último dia, com fim igual ou depois do início (validado no serviço e no
   banco, `ck_edicao_datas_feira`). Sem datas, o painel mostra a pendência,
   e os acessos ficam sem validade definida. Nenhuma data é inventada.
2. **Associação obrigatória:** o administrador cria o acesso da empresa e o
   associa **explicitamente** a um expositor cadastrado na edição. Sem
   associação, o backend recusa habilitar e convidar (409
   `space_not_linked`). Nunca há associação automática por nome.
3. **Habilitação:** na primeira vez, a validade padrão é **23:59 do último
   dia da feira** (America/Sao_Paulo). Uma reabilitação mantém o prazo.
4. **Convite do responsável:**
   - **Por e-mail** (padrão, com SMTP): o e-mail traz a edição, o link
     individual de ativação, o código de reserva e as instruções. O código
     **nunca** aparece na tela.
   - **Repasse manual** (alternativa explícita): o código aparece uma vez
     para o administrador entregar por outro canal.
5. **Ativação:** o responsável abre o link, escolhe "Criar conta" (ou "Já
   tenho conta") e cria a senha.
   - Se o convite chegou **por e-mail**, a ativação confirma o e-mail da
     conta, e ela entra também no app sem segunda confirmação.
   - Convites manuais (ou antigos, sem canal) não confirmam.
6. **Equipe:** o responsável convida os vendedores pelo portal. Com SMTP, o
   convite vai por e-mail e a ativação também confirma o e-mail. O vendedor
   entra no app com o mesmo e-mail e publica conforme as permissões.
7. **Validade:** o administrador ajusta o prazo na página do acesso ("Válido
   até", ou "Usar o padrão"):
   - qualquer dia de hoje até 366 dias depois do fim da feira;
   - vale para o responsável e para todos os vendedores daquela empresa
     **naquela edição**.

### Regras de tempo
- **Gravação:** `exhibitor_spaces.access_ends_at` guarda o **instante UTC
  exclusivo** do término.
- **Exemplo:** "até 23:59 de 18/03" é gravado como 00:00 de 19/03 em São
  Paulo (03:00 UTC). O acesso vale enquanto `agora < access_ends_at`.
- **Segundos finais:** os segundos finais do dia continuam válidos, sem a
  lacuna de um "23:59:59" inclusivo.
- **Exibição:** sempre em horário de Brasília.

### Expiração
- **Onde é conferida:** no servidor, a cada operação, sem tarefa agendada:
  - contexto da empresa (app e API do portal);
  - escrita de publicações (com as linhas travadas);
  - gestão da equipe;
  - emissão e aceite de convites;
  - login e páginas do portal.
- **Sessões já abertas:** são recusadas na operação seguinte.
- **Códigos de erro:** `access_expired` (403) para acesso expirado,
  `space_unavailable` para suspenso e `forbidden` para sem permissão.
- **No portal:** a mensagem diz que o acesso expirou e até quando valeu.
- **No app:** o "Publicar" some, e o Perfil explica que o acesso de
  vendedor terminou nesta edição. As funções de comprador não mudam.
- **Histórico:** publicações, métricas, convites e eventos administrativos
  são preservados. As publicações já publicadas continuam no feed.
- **Isolamento entre edições:** um espaço por edição, com a sua própria
  validade. Expirar a ABCasa 2026 não bloqueia a 2027, e um acesso de 2026
  não dá acesso a 2027.

### Migração `0019_acesso_expositores` e registros antigos
A migração só acrescenta colunas nulas: as datas da edição, a validade do
espaço, o canal do convite e o prazo no histórico. Nenhum dado existente
muda. Para regularizar:

- **Edições sem datas:** cadastre as datas na página da edição.
- **Acessos sem validade** (ativos antes da 0019): na página do acesso,
  "Usar o padrão" ou "Válido até". Enquanto isso, eles não expiram
  sozinhos.
- **Acessos ativos sem associação:** continuam funcionando, para não
  bloquear ninguém de repente. A lista e a página mostram "Sem
  associação", e nenhum convite novo é emitido até associar o cadastro.
- **Convites antigos** (sem canal): continuam válidos até expirar, mas não
  confirmam o e-mail no aceite.

**Banco principal:** a migração foi aplicada só no banco de demonstração
(`expogo_admin_demo`), com backup verificado antes. O principal continua
como estava.
