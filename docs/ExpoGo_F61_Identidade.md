# ExpoGo — F6.1: identidade, autenticação e permissões

> Fundação de backend para as contas externas: compradores, o acesso
> principal de cada expositor e os funcionários autorizados. Não há telas
> nesta fase: nem Flutter, nem Portal do Expositor, nem painel. O
> administrador do ExpoGo continua com a autenticação própria do painel
> (`admin_users`), que não foi alterada.

## 1. Decisões aprovadas que guiam o desenho

| Tema | Regra |
|---|---|
| Identidade | Uma conta pessoal por pessoa (`app_users`). Todo usuário é comprador; ser responsável ou funcionário é um **vínculo**, não outra conta. |
| Expositor | Um **espaço estável** por expositor em cada edição (`exhibitor_spaces`), independente das revisões. Não há identidade de empresa entre edições. |
| Acesso principal | Um por espaço (papel `responsavel`). O administrador habilita o expositor e convida o e-mail indicado pela empresa; a empresa decide quem usa esse acesso. |
| Funcionários | Conta **pessoal** verificada. O responsável autoriza o e-mail. Publicam pelo app com `publicacoes.publicar` e não acessam o portal. |
| Portal | No máximo **uma** sessão de portal ativa por conta: um login novo revoga a anterior. As sessões do app não têm limite. |
| E-mail | Sem provedor real: envio em memória só nos testes. Em produção, a operação falha com 503 e nunca simula o envio. |
| Validade | App 30 dias · portal 8 h · verificação 24 h · recuperação 1 h · convite 7 dias. |

## 2. Entidades

| Tabela | Conteúdo |
|---|---|
| `app_users` | Nome, nome público (opcional), e-mail normalizado e único, hash Argon2id, `email_verified_at`, ativo/inativo, **geração das credenciais** (`auth_generation`), datas de criação, atualização e troca de senha. |
| `user_sessions` | Sessão revogável: SHA-256 do token, finalidade (`mobile` ou `portal`), geração das credenciais na emissão, validade, último uso, revogação com motivo, sessão anterior (`rotated_from_id`, na renovação). |
| `user_tokens` | Tokens de uso único: `verificar_email` e `redefinir_senha`. Guarda o SHA-256, a validade, o consumo e a revogação. |
| `exhibitor_spaces` | Espaço estável do expositor na edição: id público aleatório (`public_id`, 32 hex), nome, estado (`pendente`, `ativo` ou `suspenso`). Registra quem criou e quem habilitou. |
| `exhibitor_space_links` | Associação explícita espaço ↔ `exhibitors` numa revisão. Registra o administrador que associou e a associação de origem (`copied_from_id`). |
| `exhibitor_memberships` | Vínculo conta ↔ espaço: papel, estado (`ativo`, `suspenso` ou `revogado`), quem concedeu (conta ou administrador), convite de origem, datas. |
| `exhibitor_membership_permissions` | Permissões concedidas a um funcionário, uma linha por permissão. |
| `exhibitor_membership_events` | Histórico do vínculo, só acrescentado: concedido (com o convite), permissões alteradas, suspenso, reativado, revogado. Guarda as permissões em vigor depois do evento e quem agiu. |
| `exhibitor_invitations` | Convite: espaço, e-mail destinatário, papel, SHA-256 do token, validade, emissor, aceite (data e conta), revogação. |
| `exhibitor_invitation_permissions` | Permissões oferecidas no convite. |
| `account_auth_attempts` | Limite de tentativas das contas externas, separado do `login_attempts` do painel. |

### Relacionamentos e restrições

```
editions ─┬─ edition_revisions ── exhibitors (muda de id a cada cópia)
          │                            ▲
          │        exhibitor_space_links (1 por espaço e revisão;
          │                            │   1 espaço por cadastro)
          └─ exhibitor_spaces ─────────┘   ← identidade estável
                 │
                 ├── exhibitor_memberships ── app_users ── user_sessions
                 │        └── *_permissions          └── user_tokens
                 └── exhibitor_invitations
                          └── *_permissions
```

- **Únicos:**
  - `app_users.email`;
  - `user_sessions.token_hash`, `user_tokens.token_hash` e `exhibitor_invitations.token_hash`;
  - `exhibitor_spaces.public_id`;
  - (`space_id`, `revision_id`) e `exhibitor_id` em `exhibitor_space_links`;
  - (`user_id`, `space_id`) em `exhibitor_memberships`.
- **Índices únicos parciais**, os mesmos no SQLite e no PostgreSQL:
  - `uq_portal_session_ativa`: uma sessão de portal não revogada por conta;
  - `uq_space_responsavel_ativo`: um responsável ativo por espaço.
- **Chaves estrangeiras:** todas as referências acima. Nada é apagado em cascata a partir das tabelas do painel.

## 3. Identidade estável dos expositores

- **A autorização nunca usa `Exhibitor.id`.** Ela usa o espaço, que não muda quando a revisão é copiada.
- **A associação é feita pelo administrador.** O comando é `space-link` e exige um cadastro da **mesma** edição. Ela nunca é inferida por nome ou código.
- **Cópia de revisão na mesma edição** (`copy_revision_data`): `copy_exhibitors` devolve a correspondência explícita "expositor de origem → cópia", e `copy_space_links` recria cada associação para a cópia correspondente, na mesma transação. Se alguma associação não tiver correspondente, a cópia inteira é desfeita.
- **Duplicar uma edição** cria outra edição, e os espaços são por edição. Por isso **nenhuma associação é levada** (sem identidade entre edições, como aprovado).
- **Observação:** hoje o painel só copia revisões ao duplicar edições. A cópia dentro da mesma edição está pronta e testada para quando a "nova revisão" existir.

## 4. Matriz de permissões

| Permissão | Responsável (portal) | Funcionário (app) | Comprador |
|---|:---:|:---:|:---:|
| `equipe.gerir` (convidar, alterar permissões, suspender, reativar, revogar funcionários) | ✔ | ✘ | ✘ |
| `publicacoes.publicar` | ✔ | só se concedida | ✘ |
| `publicacoes.gerir` | ✔ | ✘ | ✘ |
| `estatisticas.ver` | ✔ | ✘ | ✘ |
| Funções de comprador no app | ✔ (mesma conta) | ✔ (mesma conta) | ✔ |

- **Permissões do responsável:** vêm todas do papel. As do funcionário são só as gravadas, limitadas a `STAFF_GRANTABLE` (`publicacoes.publicar`).
- **Concessão:** ninguém concede o que não tem nem o que o funcionário não pode receber. Ninguém altera o próprio vínculo, nem convida o próprio e-mail.
- **Espaço:** só o administrador habilita ou suspende. Não existe rota de API para isso.

## 5. Autorização (`app/authz.py`)

Cada operação protegida passa por duas verificações centralizadas:

1. **`authenticate_bearer`**
   - O token `Bearer` resolve uma sessão não revogada e não expirada, de uma conta **ativa**. Isso é conferido a cada requisição, inclusive para uma conta desativada depois do login.
   - A finalidade da sessão precisa ser aceita pela rota.
2. **`exhibitor_context`**
   - O espaço da URL existe e está **ativo**.
   - A conta tem nele vínculo **ativo**, com o papel e a permissão exigidos.

**Isolamento entre expositores:**
- **Espaço sem vínculo, inexistente ou com vínculo revogado:** responde 404, igual nos três casos.
- **Identificadores do outro expositor:** um id de vínculo ou de convite de outro espaço, usado na URL do próprio espaço, também dá 404.
- **O que o cliente controla:** ele só escolhe o espaço (seleção explícita do contexto). Os privilégios vêm do vínculo gravado.
- **Corpos das requisições:** recusam campos desconhecidos com 422. Não dá para "enviar" um papel ou uma permissão.

As rotas só declaram o que exigem (`require_exhibitor(...)` em `app/api_common.py`); as regras não se repetem nelas.

## 6. Fluxos

### Cadastro e verificação

```
POST /auth/register ─► conta pendente + token de 24 h por e-mail
                       (e-mail já cadastrado: aviso ao dono, mesma resposta 202)
POST /auth/email/verify {token} ─► email_verified_at (uso único, atômico)
POST /auth/email/resend {email} ─► 202 sempre; o token novo invalida o anterior
```

### Login, sessões e renovação

- **App:** `POST /auth/login` abre uma sessão `mobile` de 30 dias e devolve o token uma única vez; o banco guarda só o hash.
- **Login recusado** quando a senha está errada ou a conta não existe (401, mesma resposta), a conta está inativa (403) ou o e-mail não foi verificado (403). A conta inativa e o e-mail não verificado só são informados depois da senha certa.
- **Limite:** 5 falhas por e-mail ou 20 por IP em 15 minutos. Durante o bloqueio, nem a senha certa é conferida.
- **Renovação** (`POST /auth/session/refresh`, só sessões `mobile`): revoga a sessão atual de forma condicional e emite outra. Duas renovações simultâneas não geram duas sessões.
- **Portal:** `POST /portal/auth/login` só para a conta que é acesso principal ativo de algum expositor. Na mesma transação, a conta é travada (`FOR UPDATE`), a sessão de portal anterior é revogada (motivo `nova_sessao_portal`) e a nova é criada. O índice parcial garante o mesmo no banco.

### Recuperação de senha

```
POST /auth/password/forgot {email} ─► 202 sempre; token de 1 h só para conta ativa
POST /auth/password/reset {token, new_password}
     ─► senha validada antes de consumir o token (uma senha curta não gasta o link)
     ─► troca a senha, marca o e-mail como verificado (provou a caixa de e-mail)
     ─► revoga os outros links de recuperação e TODAS as sessões da conta
```

Nenhuma senha é enviada por e-mail. Limite: 3 pedidos por e-mail e 20 por IP por hora.

### Convites

```
Administrador ─ space-invite-owner ─► convite (responsavel) para o e-mail da empresa
Responsável ─ POST /portal/.../invitations ─► convite (funcionario) + permissões
Destinatário ─ cadastro/verificação/login ─► POST /invitations/accept {token}
```

- **Uso único:** o aceite é um `UPDATE` condicional (não aceito, não revogado, não expirado), conferido pelas linhas afetadas.
- **Destinatário:** só a conta **verificada** com o e-mail do convite aceita (403 `invitation_for_other_account`). O convite continua valendo para a destinatária.
- **Convite repetido:** um convite novo para o mesmo e-mail no espaço revoga o pendente anterior.
- **Usuário existente:** aceitar um convite de outro espaço cria um vínculo adicional, independente. Um vínculo antigo do mesmo espaço (por exemplo, revogado) é reaproveitado, com o papel e as permissões do convite novo.
- **Responsável:**
  - o convite é recusado se o espaço já tem um responsável ativo (409 `owner_exists`);
  - dois aceites simultâneos de convites diferentes de responsável: o índice parcial deixa só um;
  - um funcionário convidado nunca rebaixa o responsável (409 `already_owner`).
- **Espaço suspenso:** não recebe convites nem aceites.

## 7. Revogação

| O que | Como | Efeito |
|---|---|---|
| Uma sessão | `POST /auth/logout`, `DELETE /auth/sessions/{id}` (só da própria conta) | Aquela sessão |
| Todas as sessões da conta | `POST /auth/sessions/revoke-all` | Inclusive a atual; sobe a geração das credenciais, então um login em andamento também não emite sessão |
| Sessão de portal anterior | Novo login no portal | Só a de portal; as do app continuam |
| Senha redefinida | `POST /auth/password/reset` | Todas as sessões; sobe a geração das credenciais (§11.2) |
| Conta desativada | `user-deactivate` (administrador) | Todas as sessões; login recusado. Uma sessão esquecida também é barrada, porque a conta é conferida a cada requisição |
| Vínculo de funcionário | `suspend` / `reactivate` / `revoke` (responsável) | Só aquele espaço. Suspender ou revogar fecha os convites pendentes desse e-mail no espaço (§11.1). A revogação é definitiva: a linha fica como histórico e a volta exige convite novo, emitido depois |
| Acesso principal | `space-revoke-owner` (administrador) | Vínculo revogado. As sessões de portal da conta caem se ela não for responsável por outro espaço |
| Espaço | `space-suspend` (administrador) | Todas as operações protegidas do espaço; os vínculos são preservados |

## 8. API (`/api/v1`)

Erros: `{"error": {"code": "...", "message": "..."}}`. Os 422 de validação de formato seguem o padrão do FastAPI (`{"detail": [...]}`). 401 traz `WWW-Authenticate: Bearer`.

| Método e caminho | Sessão | Corpo | Sucesso | Erros relevantes |
|---|---|---|---|---|
| `POST /auth/register` | — | `name`, `public_name?`, `email`, `password` | 202 `{"status":"accepted"}` | 422 `invalid_email`/`invalid_password`/`invalid_name`, 429, 503 `email_unavailable` |
| `POST /auth/email/verify` | — | `token` | 200 `{"status":"verified"}` | 400 `invalid_token` |
| `POST /auth/email/resend` | — | `email` | 202 | 429, 503 |
| `POST /auth/login` | — | `email`, `password` | 200 sessão¹ | 401 `invalid_credentials`, 403 `email_not_verified`/`account_disabled`, 429 |
| `POST /auth/session/refresh` | mobile | — | 200 sessão¹ | 401, 403 `wrong_session_purpose` |
| `POST /auth/logout` | qualquer | — | 204 | 401 |
| `GET /auth/sessions` | qualquer | — | 200 `{"sessions":[{session_id, purpose, created_at, expires_at, last_used_at, current}]}` | 401 |
| `DELETE /auth/sessions/{id}` | qualquer | — | 204 | 404 (de outra conta) |
| `POST /auth/sessions/revoke-all` | qualquer | — | 204 | 401 |
| `POST /auth/password/forgot` | — | `email` | 202 | 429, 503 |
| `POST /auth/password/reset` | — | `token`, `new_password` | 204 | 400 `invalid_token`, 422 |
| `GET /me` | qualquer | — | 200 `{id, name, public_name, email, email_verified}` | 401 |
| `GET /me/exhibitors` | qualquer | — | 200 `{"exhibitors":[vínculo²]}` | 401 |
| `POST /invitations/accept` | qualquer | `token` | 200 vínculo² | 400 `invalid_invitation`, 403 `invitation_for_other_account`/`email_not_verified`, 409 `owner_exists`/`already_owner`/`space_suspended` |
| `GET /exhibitors/{space_id}/context` | qualquer | — | 200 `{space_id, exhibitor_name, edition, role, permissions}` | 404 `not_found`, 403 `space_unavailable`/`membership_suspended` |
| `POST /portal/auth/login` | — | `email`, `password` | 200 sessão¹ (portal) | os do login + 403 `portal_not_allowed` |
| `POST /portal/auth/logout` | portal | — | 204 | 401, 403 |
| `GET /portal/exhibitors/{space_id}/team` | portal + `equipe.gerir` | — | 200 `{"members":[{membership_id, name, email, role, status, permissions, since}]}` | 403, 404 |
| `POST /portal/exhibitors/{space_id}/invitations` | portal + `equipe.gerir` | `email`, `permissions` | 201 `{invitation_id, email, permissions, expires_at}` | 403 `permission_not_grantable`, 422 `unknown_permission`/`self_invitation`, 503 |
| `GET /portal/exhibitors/{space_id}/invitations` | portal + `equipe.gerir` | — | 200 `{"invitations":[{invitation_id, email, permissions, state, expires_at}]}` | 403, 404 |
| `DELETE /portal/exhibitors/{space_id}/invitations/{id}` | portal + `equipe.gerir` | — | 204 | 404, 409 `invitation_closed` |
| `PUT /portal/exhibitors/{space_id}/members/{id}/permissions` | portal + `equipe.gerir` | `permissions` | 200 membro | 403 `self_change`/`permission_not_grantable`, 404, 409 `membership_revoked` |
| `POST /portal/exhibitors/{space_id}/members/{id}/suspend` · `reactivate` · `revoke` | portal + `equipe.gerir` | — | 200 membro | 403, 404, 409 |

¹ Sessão: `{access_token, token_type: "Bearer", session_id, purpose, expires_at}`.
² Vínculo: `{space_id, exhibitor_name, edition, space_status, role, status, permissions}`.

**Comandos do administrador** (`python -m app.cli`), sempre com `--admin <e-mail>`:
- `space-create`, `space-link`, `space-enable`, `space-suspend`;
- `space-invite-owner`, `space-revoke-owner`;
- `space-list` e `user-deactivate`.

## 9. Migração

`0010_identidade`, depois da `0009_no_de_chegada`:
- **Só acréscimos:** as 11 tabelas, os índices e os dois índices únicos parciais. Nenhuma tabela existente muda, e nenhum dado é apagado.
- **`downgrade`:** remove só essas tabelas.
- **Testes:** os dados do painel são preservados no `upgrade` e no `downgrade`, e os índices parciais funcionam (`tests/test_identity_migration.py`). O esquema migrado é igual ao dos modelos (`tests/test_migrations.py`).
- **Não foi executada** no banco administrativo real.

## 10. Proteção do banco de testes

A fixture `app` apaga e recria as tabelas. Agora, antes de qualquer teste, `tests/db_guard.py` interrompe a sessão de testes se o banco não for:

- **SQLite em memória** (o padrão); ou
- **PostgreSQL** que cumpra todas as condições:
  1. `EXPOGO_TEST_ENV=1`;
  2. servidor local;
  3. nome terminado em `_test`, repetido em `EXPOGO_TEST_DB_CONFIRM`;
  4. diferente de `expogo_admin` e de `EXPOGO_ADMIN_DATABASE_URL`;
  5. com a tabela-marcador `expogo_disposable_test_marker` contendo o próprio nome. Ela só é criada pelo container de `backend/docker-compose.test.yml`, que usa projeto, porta (55433) e armazenamento em memória (tmpfs) próprios.

## 11. Correções de segurança após a auditoria (2026-11-02)

A primeira auditoria do Codex reprovou a entrega por duas falhas de
criticidade alta. As duas tinham a mesma raiz: **uma decisão tomada com um
estado lido antes e aplicada depois, sem conferir de novo com a linha
travada**.

### 11.1 Convite antigo reativava um acesso revogado

- **Falha:**
  1. o funcionário está ativo e a empresa emite um convite novo para ele;
  2. a empresa suspende ou revoga o vínculo;
  3. o funcionário aceita o convite antigo, e o aceite reativava o vínculo,
     com as permissões do convite.
- **Causa:**
  - a suspensão e a revogação não fechavam os convites pendentes;
  - o aceite reaproveitava o vínculo existente sem olhar o motivo de ele
    estar inativo;
  - o aceite apagava `suspended_at` e `revoked_at`;
  - o aceite travava o convite antes do vínculo, a ordem inversa da
    revogação.
- **Correção** (`app/exhibitor_access.py`):
  1. **Fechamento na mesma transação:** suspender ou revogar (funcionário
     ou acesso principal) trava a linha do vínculo (`FOR UPDATE`) e fecha
     os convites pendentes daquele e-mail naquele espaço.
  2. **Ordem única das travas:** o aceite trava o **vínculo** antes de
     consumir o **convite**, a mesma ordem da revogação. Entre esses dois
     caminhos não há ciclo. A regra completa de ordem das travas está em §11.4.
  3. **Consumo condicional:** o convite só é consumido se ainda estiver
     aberto.
  4. **Defesa adicional:** um convite emitido até a última suspensão ou
     revogação do vínculo é recusado, mesmo que, por algum outro caminho,
     ainda estivesse aberto.
  5. **Histórico:** as datas do vínculo não são mais apagadas, e cada
     mudança vai para `exhibitor_membership_events`.
- **Garantia** (PostgreSQL, READ COMMITTED), com a revogação e o aceite ao
  mesmo tempo:
  - se a revogação trava primeiro, o aceite espera. Ao seguir, o convite já
    está fechado e o `UPDATE` condicional não consome nada
    (`invalid_invitation`);
  - se o aceite trava primeiro, a revogação espera e é aplicada depois.

  Nos dois casos o estado final é **revogado**. Só um convite emitido
  **depois** da revogação devolve o vínculo, e com exatamente as permissões
  dele. Os outros vínculos da mesma conta não são tocados: o fechamento é
  por espaço.

### 11.2 Login anterior à troca de senha criava sessão válida

- **Falha:**
  1. uma requisição confere a senha antiga;
  2. antes de criar a sessão, outra requisição redefine a senha e revoga as
     sessões;
  3. a primeira cria a sessão depois da revogação, e ela era aceita.
- **Causa:** a emissão da sessão confiava numa autenticação feita antes,
  sem conferir se as credenciais continuavam as mesmas.
- **Correção** (`app/identity.py`): **geração das credenciais**,
  `app_users.auth_generation`.
  - `authenticate` lê a geração **junto** com o hash da senha, relido do
    banco, e devolve `Authentication(user, generation)`.
  - `create_session` trava a linha da conta e confere que ela está ativa e
    que a geração é a mesma. Senão, nada é emitido (401
    `authentication_expired`). A sessão grava a geração.
  - `invalidate_credentials` (redefinição de senha, revogação global e
    desativação) trava a mesma linha, **sobe a geração** e revoga todas as
    sessões, na mesma transação.
  - `resolve_session` só aceita sessão cuja geração seja a atual da conta,
    o que protege além da revogação.
  - A renovação usa a geração da sessão renovada.
  - Um conflito no banco ao gravar a sessão responde 409
    `concurrent_change`, sem emitir nada.
- **Garantia** (PostgreSQL), com a emissão e a redefinição disputando a
  mesma linha da conta:
  - se a redefinição vem antes, a emissão encontra a geração nova e falha;
  - se a emissão vem antes, a redefinição revoga a sessão emitida, e a
    geração antiga a invalida.
- **Ordem das travas:** token → conta (na redefinição); só a conta (na
  emissão).
  - **Correção posterior (§11.4):** esta ordem não bastava. Outros caminhos
    gravavam a sessão antes de travar a conta, o que permitia uma espera
    circular.
- **Sem mudança de comportamento:**
  - a sessão única do portal continua igual, agora sob a mesma trava;
  - as sessões do app continuam sem limite.

### 11.3 Testes adicionados

- **`tests/test_security_fixes.py`** (17, rodam no SQLite):
  - suspender ou revogar fecha os convites pendentes;
  - convite antigo depois da revogação ou da suspensão é recusado, e o
    vínculo e as permissões ficam como estavam;
  - convite antigo reaberto à força continua recusado (defesa adicional);
  - nova autorização depois da revogação, só com as permissões novas;
  - reativação deliberada;
  - histórico completo;
  - isolamento do vínculo em outro expositor;
  - fechamento do convite do acesso principal;
  - autenticação antiga depois da redefinição, da revogação global e da
    desativação;
  - login com a senha nova;
  - revogação das sessões do app e do portal, com a sessão única do portal
    preservada;
  - sessão de geração antiga recusada mesmo sem revogação;
  - conflito na emissão falha com segurança (409);
  - renovação depois da redefinição.
- **`tests/test_identity_concurrency.py`** (+2, só no PostgreSQL):
  - aceite do convite antigo concorrente com a revogação (10 rodadas);
  - login concorrente com a redefinição de senha (10 rodadas).

A migração `0010_identidade` ainda não tinha sido aplicada em nenhum banco
real nem versionada. Por isso foi **ajustada no lugar**, com as colunas
`auth_generation` e a tabela `exhibitor_membership_events`, em vez de
ganhar uma `0011`.

### 11.4 Segunda auditoria: permissão retirada e ordem das travas

A segunda auditoria do Codex confirmou as correções de 11.1 e 11.2 e
encontrou dois problemas novos. Durante a correção apareceu um terceiro,
ligado ao segundo.

**a) ALTO: convite antigo devolvia uma permissão retirada.**

- **Falha:**
  1. o funcionário tem `publicacoes.publicar`, e há um convite pendente com
     essa permissão;
  2. o responsável retira a permissão;
  3. o funcionário aceita o convite antigo, e a permissão volta.
- **Causa:**
  - só a suspensão e a revogação fechavam os convites pendentes; a
    alteração de permissões e a reativação, não;
  - a emissão de convite não travava o vínculo do destinatário. Por isso,
    um convite emitido ao mesmo tempo que a retirada podia escapar do
    fechamento.
- **Correção:**
  - **Toda** decisão de gestão sobre um vínculo fecha os convites pendentes
    daquele e-mail naquele espaço, com o vínculo travado e na mesma
    transação: alterar permissões, suspender, reativar, revogar e revogar
    o acesso principal. A decisão mais recente prevalece.
  - A emissão de convite trava o vínculo do destinatário (se existir) antes
    de criá-lo, na mesma ordem (vínculo → convite).
  - **Defesa adicional, não principal:** um convite emitido antes da última
    decisão de gestão registrada em `exhibitor_membership_events` é
    recusado.
  - Uma nova concessão continua possível: um convite emitido depois da
    decisão, ou a alteração direta das permissões pelo responsável.
  - Convites de outros espaços e de outros destinatários não são tocados.
- **Revisão da mesma classe:**
  - papel: só muda pelo aceite de convite; o convite de acesso principal é
    emitido pelo administrador, e o de funcionário não rebaixa o
    responsável;
  - status: suspensão, reativação e revogação já fecham os convites;
  - acesso principal: a revogação fecha os convites dele.
  - **Fica de fora, de propósito:** suspender o **espaço** não fecha
    convites. Enquanto ele está suspenso, nenhum convite é aceito; ao ser
    reabilitado, os convites ainda válidos voltam a valer, porque nenhuma
    decisão sobre o vínculo os contradiz.

**b) MÉDIO: espera circular (deadlock) entre renovação e invalidação.**

- **Falha:** `resolve_session` gravava `last_used_at` no início de toda
  requisição, o que trava a linha da **sessão**. Em seguida, a renovação e
  a revogação global travavam a **conta**. Já a redefinição de senha (e a
  revogação global e a desativação) trava a conta e depois as sessões.
  Ordens opostas: as duas podem esperar uma pela outra para sempre.
- **Correção: regra única, conta → sessões.** Nenhuma escrita em
  `user_sessions` acontece sem a conta travada antes, na mesma transação.
  - `resolve_session` só lê; o último uso é gravado no fim da requisição
    (`touch_sessions`, chamado por `get_api_db` antes de confirmar),
    depois da trava da conta, no máximo uma vez por minuto por sessão.
  - `rotate_session`, `revoke_session` e `revoke_all_sessions` travam a
    conta antes de tocar nas sessões, como `create_session` e
    `invalidate_credentials` já faziam.
  - Com token de uso único, a ordem é token → conta → sessões. Nos vínculos
    é vínculo → convite, e a revogação do acesso principal faz vínculo →
    conta → sessões. Nenhum caminho faz conta → vínculo ou conta → token.
- **Conflitos transacionais do banco:**
  - deadlock (`40P01`), falha de serialização (`40001`) ou trava
    indisponível (`55P03`): a transação é desfeita e a resposta é 409
    `concurrent_change`;
  - qualquer outro erro do banco continua sendo erro, sem ser mascarado.

**c) Encontrado na correção: `FOR UPDATE` × chaves estrangeiras.**

- **O problema:** gravar uma linha com chave estrangeira para a conta (um
  evento com `actor_user_id`, um vínculo, uma sessão) faz o PostgreSQL
  tomar `FOR KEY SHARE` na conta. Com a conta travada em `FOR UPDATE`, duas
  requisições do mesmo responsável que gravam um evento e depois registram
  o último uso esperariam uma pela outra.
- **Comprovação:** trocando a trava por `FOR UPDATE` só para o teste, o
  PostgreSQL registrou "deadlock detected".
- **Correção:** as travas da conta e do vínculo passaram a ser
  `FOR NO KEY UPDATE`. Elas serializam entre si os mesmos caminhos, mas não
  conflitam com as chaves estrangeiras.

**Testes adicionados:**

- **`tests/test_security_fixes.py`** (+10, rodam no SQLite):
  - retirar a permissão fecha o convite pendente;
  - o convite antigo é recusado depois da retirada, inclusive reaberto à
    força;
  - nova concessão depois da retirada;
  - a reativação fecha os convites pendentes;
  - a retirada num expositor preserva o outro e os convites de outro
    destinatário;
  - histórico das permissões;
  - sem autoelevação pelo convite;
  - resolver a sessão não grava nada (e o último uso é registrado no fim);
  - conflito transacional vira 409, e outros erros do banco não são
    mascarados.
- **`tests/test_identity_concurrency.py`** (+9, só no PostgreSQL):
  - aceite do convite antigo concorrente com a retirada da permissão
    (10 rodadas);
  - renovação concorrente com redefinição de senha, revogação global e
    desativação (10 rodadas cada, com o estado final de todas as sessões
    da conta conferido);
  - resolver a sessão não segura trava (a redefinição conclui sem esperar);
  - teste determinístico de ordem das travas nas três ordens (renovação,
    redefinição e último uso primeiro): quem chega depois espera
    exatamente no `SELECT ... FROM app_users ... FOR NO KEY UPDATE`
    (conferido em `pg_stat_activity`), nunca numa sessão;
  - duas requisições simultâneas do responsável com evento e último uso
    (10 rodadas).

**Resultados obtidos** (PostgreSQL 17 descartável):

- os 16 testes de concorrência aprovados;
- suíte completa: 356 aprovados, 5 pulados, 0 falhas;
- nenhum deadlock no log do PostgreSQL, exceto o provocado de propósito na
  prova do item c;
- SQLite: 345 aprovados, 16 pulados (os de concorrência), 0 falhas.

### 11.5 Quarta auditoria: confirmação antes da resposta e travas dos tokens

**a) ALTO: HTTP 2xx antes da confirmação da transação.**

- **Falha:**
  - `get_api_db` registrava o último uso e confirmava a transação depois
    do `yield`;
  - no FastAPI instalado (0.162), uma dependência com `yield` de escopo
    padrão (`"request"`) só termina **depois** que a resposta foi enviada
    (`fastapi/routing.py`: a pilha `request` fecha depois de
    `await response(...)`);
  - uma falha no `commit` deixava o cliente com um 204 de uma operação
    desfeita. O Codex reproduziu com a revogação global: 204, rollback, o
    token continuava valendo e a geração não mudava.
- **Correção:**
  - `ApiDb = Depends(get_api_db, scope="function")`: a pilha `function`
    fecha logo depois do endpoint e **antes** do envio da resposta. O
    registro de último uso e o `commit` acontecem antes de responder, e
    uma falha neles vira a própria resposta;
  - as dependências que usam `ApiDb` (`require_session`,
    `require_exhibitor`) não são geradoras. Por isso, a regra do FastAPI
    que impede uma dependência geradora de escopo `request` de depender de
    uma de escopo `function` não se aplica;
  - a mesma instância de `Depends` é usada no endpoint e nas
    subdependências: uma sessão só por requisição, confirmada uma vez só;
  - os endpoints montam a resposta (dicionários) dentro da função, antes de
    a sessão ser fechada.
- **Comportamento de commit e rollback:**

  | Situação | Resposta |
  |---|---|
  | Sucesso | Último uso registrado, depois a confirmação, depois a resposta 2xx |
  | `AccessError` | Rollback, ou confirmação quando o erro pede (`persist`, ex.: falha de login que conta para o limite); depois a resposta de erro |
  | Conflito transacional reconhecido (`40P01`, `40001`, `55P03`), no endpoint, no registro de último uso ou no `commit` | Rollback e 409 `concurrent_change` |
  | Qualquer outro erro do banco | Rollback e o erro segue (500); não é mascarado |
- **Observação fora do escopo:** o painel administrativo da F5.4
  (`app/web.py`, `get_db`) usa o mesmo padrão de escopo `"request"`, e
  também confirma depois de enviar a resposta. Não foi alterado nesta fase;
  fica registrado para correção própria.

**b) MÉDIO: espera circular entre redefinições com tokens diferentes.**

- **Falha:** a redefinição A consumia (travava) o token A, depois travava a
  conta e depois revogava os outros tokens da conta. A redefinição B
  travava o token B e esperava a conta. A, com a conta, esperava o token B:
  ciclo.
- **Comprovação:** com a ordem antiga restaurada só no teste, o PostgreSQL
  registrou 3 "deadlock detected" em redefinições simultâneas com quatro
  links diferentes.
- **Correção: conta → tokens.**
  - O consumo primeiro descobre, só lendo, de qual conta é o token; depois
    trava a conta; só então tenta o consumo condicional.
  - A emissão de token também trava a conta antes de revogar os anteriores
    e criar o novo, o que mantém um só link válido por finalidade, mesmo
    com pedidos simultâneos.
  - Todo o ciclo de tokens de uma conta (emitir, consumir, invalidar os
    restantes, redefinir, verificar o e-mail) fica em série na trava da
    conta.
  - Contas diferentes não se bloqueiam.

**c) Mapa de travas adotado** (PostgreSQL; travas de linha `FOR NO KEY
UPDATE`, explícitas ou implícitas no `UPDATE`):

| Caminho | Ordem |
|---|---|
| Login, login do portal | tentativas (limite) → conta → sessões |
| Renovação, logout, revogar uma/todas, desativação | conta → sessões |
| Pedir link, reenviar verificação | tentativas → conta → tokens |
| Redefinir senha | conta → tokens → sessões |
| Verificar e-mail | conta → token → conta (a mesma linha, já travada) |
| Cadastro | conta nova → token → tentativas |
| Fim de toda requisição autenticada | (travas do endpoint) → conta → sessão (último uso) |
| Decisões do responsável (permissões, suspender, reativar, revogar) | vínculo → convites → eventos |
| Emitir convite (funcionário ou acesso principal) | vínculo do destinatário → convites |
| Aceitar convite | vínculo → convite → eventos |
| Revogar o acesso principal (administrador) | vínculo → convites → conta → sessões de portal |
| Revogar um convite pendente | só o convite |

- **Regras:**
  - conta antes de tokens e de sessões;
  - vínculo antes de convites;
  - nenhum caminho trava a conta e depois um vínculo, um convite ou as
    tentativas.
- **Chaves estrangeiras:** gravar uma linha que aponta para a conta, o
  vínculo, o espaço ou o convite toma `FOR KEY SHARE` no alvo. Esse
  bloqueio não conflita com `FOR NO KEY UPDATE`, nem com `UPDATE` de
  colunas que não são chave. Nenhum caminho altera colunas-chave ou apaga
  linhas referenciadas.
- **Exceções justificadas:**
  - **as tentativas de login vêm antes da conta:** só a conta é disputada
    depois delas, e nenhum caminho que trava a conta espera por
    tentativas;
  - **o cadastro trava a conta antes das tentativas:** a conta é nova, não
    confirmada, e nenhuma outra transação a enxerga;
  - **revogar um convite pendente trava só o convite:** não espera por
    nenhuma outra trava.
- **Limite do que se afirma:** os testes cobrem os cenários listados e
  confirmam esta ordem (inclusive em `pg_stat_activity`), mas **não provam
  ausência de deadlock em todo caminho possível**. A garantia vem da regra
  de ordem, e todo código novo precisa segui-la.

**d) Testes adicionados.**

- **`tests/test_security_fixes.py`** (+8, ciclo real do FastAPI via
  `TestClient`):
  - revogação global com `commit` falho: 409, e não 204; geração inalterada
    e token válido; sem falha, 204 e o token deixa de valer;
  - falha inesperada no `commit`: HTTP 500, estado inalterado;
  - falha no registro de último uso vira a resposta (409);
  - alteração de permissões com `commit` falho: permissões, histórico e
    convite pendente intactos;
  - aceite de convite com `commit` falho: convite não consumido, nenhum
    vínculo criado, e o convite segue utilizável;
  - operações bem-sucedidas continuam gravando;
  - dois links válidos da mesma conta: um redefine, o outro é invalidado,
    e sessões e geração são conferidas;
  - a emissão em série deixa um só link válido.
- **`tests/test_identity_concurrency.py`** (+4, PostgreSQL):
  - redefinições simultâneas com quatro links diferentes (10 rodadas): uma
    vence, as outras recebem `invalid_token`; geração +1, senha do
    vencedor, nenhum link restante, nenhuma sessão antiga;
  - emissão concorrente com redefinição (10 rodadas), com o estado final
    coerente com a ordem obtida;
  - ordem determinística das travas dos tokens (redefinição e emissão
    primeiro): a segunda transação espera exatamente na trava da conta.
- **Resultados** (PostgreSQL 17 descartável, porta 55433, `tmpfs`):
  - os 20 testes de concorrência aprovados;
  - suíte completa: 368 aprovados, 5 pulados, 0 falhas, nenhum deadlock no
    log durante a suíte;
  - SQLite: 353 aprovados, 20 pulados (os de concorrência), 0 falhas;
  - migrações aprovadas nos dois.

## 12. Limitações conhecidas

- **Provedor de e-mail:** não há. É **pendência obrigatória** antes da disponibilização pública; até lá, cadastro, recuperação e convites respondem 503 em produção.
- **Concorrência e migração no PostgreSQL** (validadas em 2026-11-02, num container descartável):
  - os 20 testes de concorrência passaram (7 originais, 9 da segunda auditoria e 4 da quarta, §11.4 e §11.5);
  - a intercalação forçada mostrou as esperas por trava e o resultado seguro nas quatro ordens possíveis;
  - a `0010` foi validada (`upgrade`, estrutura, índices parciais, `downgrade` e novo `upgrade`);
  - `tests/test_migrations.py` desconsidera só a tabela-marcador;
  - suíte completa no PostgreSQL: 368 aprovados e 0 falhas, depois das correções da quarta auditoria;
  - os testes de concorrência mostram que as travas se comportam como esperado nos cenários cobertos, mas **não provam ausência de deadlock em todos os caminhos possíveis**. A garantia vem da regra de ordem (§11.5, mapa de travas) e precisa ser mantida em todo código novo que grave sessões, tokens, vínculos ou convites.
- **Painel administrativo (F5.4):** `app/web.py` confirmava a transação depois de enviar a resposta (dependência de escopo `"request"`), o mesmo problema corrigido na API em §11.5. **Corrigido em tarefa própria** (2026-11-02, `Db = Depends(get_db, scope="function")`, testes em `tests/test_panel_transactions.py`), aprovado na auditoria do Codex.
- **Portal:** usa `Bearer` nesta fase. Cookie seguro (HttpOnly, SameSite=Strict, Secure) com proteção CSRF, sobre as mesmas sessões `portal`, fica para a F6.2.
- **Limite de tentativas por IP:** usa o endereço da conexão. Atrás de proxy, será preciso confiar no cabeçalho do proxy de forma controlada.
- **Desativação de conta:** só pela linha de comando. Não há reativação nem tela.
- **Renovação:** a sessão renovada recebe validade nova, sem teto absoluto de vida. Avaliar um teto quando o app usar a renovação.

## 13. Dependências para a F6.2

0. **Pré-requisito (pendência separada, F5.4; corrigido em 2026-11-02 e aprovado na auditoria do Codex):** corrigir a confirmação transacional tardia no painel administrativo (`app/web.py`, `get_db`), onde um HTTP 303 de sucesso pode sair antes de um `commit` que falha (reproduzido pelo Codex na criação de edição). Deve ser feito **antes** das funcionalidades administrativas da F6.2.

1. **Provedor real de e-mail** e os links das mensagens (verificação, recuperação, convite).
2. **Portal do Expositor:** sessão por cookie seguro com CSRF; telas de equipe e convites sobre as rotas `/portal/...`.
3. **App Flutter:**
   - login, cadastro e armazenamento seguro do token (Keystore/Keychain);
   - escolha explícita do expositor ativo (`/me/exhibitors` e `/context`);
   - acesso offline às funções locais independente da validade da sessão online, sem perda de favoritos, visitas, gastos ou relatórios.
4. **Publicações:** a rota de publicar deve exigir `require_exhibitor(SessionPurpose.MOBILE, permission="publicacoes.publicar")` e guardar a autoria (vínculo e conta), para que a revogação impeça novas publicações e preserve o histórico.
5. **Tela do painel** para espaços, associações e convite do acesso principal (hoje só pela linha de comando).
6. **Testes de concorrência e migração no PostgreSQL descartável.**

## 14. Correção posterior (F6.2): login no portal com a conta travada

> **Situação de auditoria:** correção **pendente de auditoria
> independente do Codex**.

- **Problema** (achado na F6.2/E4.2): `POST /portal/auth/login`
  conferia se a conta era acesso principal de um espaço **ativo** antes
  de travar a conta, e só depois criava a sessão (`create_session`, que
  trava a conta). Se a suspensão do último espaço ativo (ou a revogação do
  acesso principal) rodasse inteira entre os dois passos, ficava uma
  sessão de portal ativa sem espaço ativo. Isso foi reproduzido de forma
  determinística no PostgreSQL.
- **Correção:**
  - `identity.create_session` aceita `require`, uma condição de acesso
    conferida **com a conta já travada**, antes de emitir a sessão;
  - o login do portal (`api_exhibitors.open_portal_session`) passa nela
    a conferência do espaço ativo. Não há mais conferência sem trava.
  - O contrato da rota não mudou: mesma resposta, e `403
    portal_not_allowed` quando não há espaço ativo.
- **Por que basta:** só dois caminhos tiram o último espaço ativo de um
  acesso principal, `suspend_space` e `revoke_owner`. Os dois travam a
  mesma conta antes de confirmar e encerram as sessões de portal.
  - Se a retirada trava a conta primeiro, o login espera e então vê a
    retirada (recusa).
  - Se o login trava primeiro, a retirada espera e então encerra a sessão
    criada.
- **Ordem das travas:** o login trava só a conta (e depois as sessões),
  como o login do app; a suspensão e a revogação seguem espaço → edição →
  … → conta → sessões. Não há ciclo. O login do app não usa `require` e
  não mudou.

## 15. Correção posterior (F6.2): o aceite de convite trava o espaço

> **Situação de auditoria:** correção **pendente de auditoria
> independente do Codex**.

- **Causa:** `accept_invitation` lia a situação do espaço **sem trava**
  (`invitation.space.status`). A suspensão trava o espaço, grava a
  situação e procura o acesso principal ativo para encerrar as sessões de
  portal dele. Se o aceite confirmasse depois dessa busca e antes de a
  suspensão confirmar, ela não via o acesso principal novo e não travava
  a conta. Um login no portal nesse intervalo (que ainda lia o espaço
  ativo) criava uma sessão que sobrevivia à suspensão do último espaço
  ativo. Isso foi reproduzido no PostgreSQL: sem a trava, o aceite e o
  login terminam com sucesso durante a suspensão.
- **Correção:**
  - o aceite trava o espaço com `FOR SHARE` antes de tudo e relê a
    situação dele (`populate_existing`);
  - a suspensão, e toda ação do administrador sobre o espaço, trava a
    mesma linha com `FOR NO KEY UPDATE`, que conflita com `FOR SHARE`;
  - ou a suspensão termina antes (e o aceite a vê e recusa com
    `space_suspended`, sem consumir o convite), ou espera o aceite
    confirmar e então encontra o acesso principal novo e encerra as
    sessões de portal dele;
  - dois aceites no mesmo espaço não se bloqueiam (`FOR SHARE` é
    compatível consigo mesmo).
- **Ordem das travas do aceite:** espaço (`FOR SHARE`) → edição
  (`FOR SHARE`) → vínculo → convite → eventos e, no fim da requisição,
  conta → sessões (`touch_sessions`).
  - É a mesma ordem global das ações do administrador (espaço → edição →
    … → conta → sessões).
  - Nenhum caminho trava vínculo, convite ou conta e depois o espaço. A
    resolução da sessão do pedido só lê.
  - Logo, não há ciclo.
- **Sem mudança:**
  - contrato da API;
  - regras de e-mail verificado, de e-mail do convite e de uso único;
  - isolamento por espaço e por edição;
  - login do app.

## 16. Correção posterior (F6.2): decisão sobre o portal serializada por conta

> **Situação de auditoria:** problema confirmado pela auditoria
> independente do Codex; correção **pendente de auditoria**.

- **Causa:** `_revoke_portal_without_active_space` (chamada por
  `suspend_space` e `revoke_owner`) conferia, **sem trava**, se a conta
  ainda era o acesso principal de algum espaço ativo, e só travava a conta
  quando a decisão era encerrar o portal.
  - Com uma conta responsável por A e B, duas operações simultâneas
    (suspender ou revogar o acesso principal, em qualquer combinação) viam,
    cada uma, o outro espaço ainda ativo, porque a outra transação não
    tinha confirmado.
  - Nenhuma encerrava o portal. Depois dos dois commits, a conta ficava
    sem espaço ativo e com a sessão de portal válida.
  - Isso foi reproduzido no PostgreSQL: com o código anterior, as duas
    suspensões terminam, sobra 1 sessão de portal ativa e o token antigo
    responde 200 em `/me`.
- **Correção:** a conta é travada **sempre**, antes da conferência
  (`identity.lock_account`, o mesmo `FOR NO KEY UPDATE` de
  `_lock_account`), e a trava dura até o commit ou o rollback.
  - A segunda operação espera a primeira confirmar e só então confere.
  - Se nenhum espaço ativo resta, encerra **só** as sessões de portal.
  - Se resta outro espaço ativo, preserva o portal.
  - As sessões do app nunca são tocadas.
- **Correção da §14:** a afirmação de que a suspensão e a revogação
  "travam a mesma conta antes de confirmar" só valia quando a decisão era
  encerrar o portal. Agora vale sempre que há um acesso principal
  envolvido, e o login no portal (`require` sob a mesma trava) fica em
  série com todas essas decisões.
- **Ordem das travas:** espaço → edição → (vínculo → convites → eventos,
  na revogação) → conta → sessões. Depois da conta nenhum espaço é
  travado: a conferência só lê. Logo, duas operações em espaços
  diferentes da mesma conta não formam ciclo, porque cada uma só disputa a
  conta depois do próprio espaço.
- **Premissa de isolamento:**
  - o backend não configura isolamento, e o PostgreSQL usa o padrão
    `READ COMMITTED`, conferido por um teste (`SHOW transaction_isolation`)
    que falha se isso mudar;
  - em `READ COMMITTED`, cada comando vê o que já foi confirmado no
    instante em que começa; a conferência feita depois de esperar a trava
    vê o espaço que a outra transação tirou;
  - **limite:** em `REPEATABLE READ` ou `SERIALIZABLE`, a transação veria
    uma fotografia anterior. Essa garantia deixaria de valer, e o desenho
    teria de ser revisto (por exemplo, tratando a falha de serialização).
