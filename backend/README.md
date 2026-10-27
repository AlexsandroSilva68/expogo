# ExpoGo — Painel administrativo (F5.4)

Painel web para gerir as **edições** da feira. FastAPI, páginas HTML
(Jinja2) e PostgreSQL, conforme o `CLAUDE.md` (§5, §6 e §19) e o
ADR-F53-001.

O painel é **fonte de dados**: não calcula rotas e não participa da
navegação, que continua local no app. Nesta etapa ele não lê nem altera os
dados do app (CSVs, grafo, checkpoints e coordenadas).

## O que existe nesta etapa

- **Autenticação de administrador:**
  - senha guardada com Argon2id;
  - sessão em cookie assinado (HttpOnly, SameSite=Lax e, por padrão, só
    HTTPS);
  - CSRF em todos os formulários;
  - sessão renovada no login.
- **Gestão de edições:**
  - criar, renomear e duplicar;
  - mudar o estado: rascunho → em teste → publicada → arquivada;
  - nunca se apaga uma edição: ela é arquivada.
- **Publicação bloqueada:** fica bloqueada, com o motivo explicado, até as
  edições terem planta, estandes, expositores e grafo validados.

## Modelo de versionamento

```
Edição (editions)             slug imutável = editionId do app (ex.: abcasa-2026)
 └── Revisão (edition_revisions)   package_version 1, 2, 3...
      └── [futuro] planta, estandes, expositores, grafo   ← chave para a revisão
```

- **Cada edição tem dados independentes.** Os dados espaciais e cadastrais
  pertencerão à revisão.
- **Duplicar uma edição** cria uma edição nova com a revisão 1 apontando
  para a revisão de origem (`source_revision_id`). A cópia dos dados usará
  esse vínculo, e a edição de origem nunca é alterada.
- **Publicar** será: validar a revisão, marcá-la como publicada e marcar a
  anterior como substituída.

## Rodar localmente

Dentro de `backend/`:

1. Criar o ambiente e instalar as dependências:

   ```powershell
   python -m venv .venv
   .venv\Scripts\python -m pip install -r requirements-dev.txt
   ```

2. Subir o PostgreSQL. Precisa do Docker Desktop aberto e de
   `POSTGRES_PASSWORD` no arquivo `.env`, que fica fora do git:

   ```powershell
   docker compose up -d
   ```

3. Definir as variáveis de ambiente. O segredo precisa ter pelo menos 32
   caracteres:

   ```powershell
   $env:EXPOGO_ADMIN_DATABASE_URL = "postgresql+psycopg://expogo_admin:<senha>@127.0.0.1:55432/expogo_admin"
   $env:EXPOGO_ADMIN_SECRET_KEY = "<segredo aleatório>"
   $env:EXPOGO_ADMIN_COOKIE_SECURE = "0"   # só em desenvolvimento, sem HTTPS
   ```

4. Criar as tabelas e o primeiro administrador. A senha é pedida no
   terminal, e não existe usuário padrão:

   ```powershell
   .venv\Scripts\python -m alembic upgrade head
   .venv\Scripts\python -m app.cli create-admin --email voce@exemplo.com
   ```

5. Abrir o painel em http://127.0.0.1:8000/admin/login:

   ```powershell
   .venv\Scripts\python -m uvicorn --factory app.main:create_app --port 8000
   ```

## Testes

```powershell
.venv\Scripts\python -m pytest
```

Os testes usam SQLite em memória (e um arquivo temporário para as
migrações), sem precisar do PostgreSQL.
