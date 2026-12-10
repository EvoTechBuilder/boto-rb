# Plano: o caminho do cookie segue o prefixo do projeto

Proposta: [0068](../proposals/0068-cookie-path-prefix.md) (aprovada).

Status: concluído

## Objetivo

O `Set-Cookie` de um endpoint leva o `SCRIPT_NAME` na frente do `path`, e o
proxy do Vite gerado do spa acrescenta o prefixo da ref ao `path` dos
cookies, para que um cookie com `path=/auth` chegue a `/tickets/auth/...`
pelo gateway e pelo `boto run`.

## Fora de escopo

- O cookie do `:sessions` e os cookies da `boto-rb-web` (`PageCookies`,
  `store: :cookie`): seguem com `path=/`.
- Atualizar os spas de exemplo que não usam cookie (o `board` do
  `taskboard`).
- O console renovar o token depois de um 401 (fica na task 11 dos
  exemplos).

## Tasks

### 1. `path` com o `SCRIPT_NAME` no `Set-Cookie` (core)

- **Objetivo:** `Boto::Endpoint::Cookies.apply(env, headers)` escreve cada
  cookie (set e delete) com `path` = `env["SCRIPT_NAME"]` + `path`. Sem
  `SCRIPT_NAME` (nil ou `""`), as opções vão como hoje, sem alocar. Com
  prefixo, o `/` padrão vira `"/tickets/"`. A fila (`env[KEY]`) não muda.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/endpoint/endpoint/cookies.rb`
  - `gems/boto-rb/test/boto/endpoint/cookies_test.rb`
- **Testes:**
  - sem `SCRIPT_NAME`: `path=/auth`, como hoje;
  - com `/tickets`: `path=/tickets/auth`;
  - caminho padrão com `/tickets`: `path=/tickets/`;
  - `delete_cookie` com `/tickets`: o mesmo `path` do `set_cookie`;
  - um redirect com cookie e `/tickets`: `Location` e `Set-Cookie`
    prefixados.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`, com e sem
  `RUBY_YJIT_ENABLE=1`.

### 2. Proxy do spa reescreve o `path` dos cookies (CLI)

- **Objetivo:** no `templates/spa/vite.config.ts`, o proxy de cada prefixo
  ganha `configure: (proxy) => proxy.on("proxyRes", ...)`, que troca em cada
  `set-cookie` o `path=<p>` por `path=<prefix><p>` (sem `Path`, acrescenta
  `; path=<prefix>/`). O resto do cookie fica igual.
- **Arquivos:**
  - `gems/boto-rb-cli/templates/spa/vite.config.ts`
  - `gems/boto-rb-cli/test/boto/cli/commands/add/spa_test.rb`
- **Testes:** o `vite.config.ts` gerado tem o `proxyRes` e a troca do
  `path=`; os testes atuais do spa seguem passando.
- **Dependências:** nenhuma (roda em paralelo com a 1).
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`, com e sem
  `RUBY_YJIT_ENABLE=1`.

### 3. Console do helpdesk com o proxy novo

- **Objetivo:** o `examples/helpdesk/apps/console/vite.config.ts` recebe o
  trecho da task 2. Com `bin/boto run` e as gems reinstaladas, o login por
  `http://127.0.0.1:3001/tickets/auth/login` devolve
  `path=/tickets/auth`, e o refresh pelo mesmo caminho responde 200; no
  navegador, o console mantém a sessão depois do reload.
- **Arquivos:** `examples/helpdesk/apps/console/vite.config.ts`.
- **Dependências:** 1 e 2.
- **Comando:** `bin/boto test` e `npm run build` no console; `curl` com
  cookie jar pelo proxy.

### 4. Site e CHANGELOG

- **Objetivo:**
  - `site/guide/endpoints.md` e `site/pt-BR/guide/endpoints.md`, seção
    Cookies: o `path` ganha o prefixo de montagem (gateway), com exemplo;
  - `site/guide/spa.md` e `site/pt-BR/guide/spa.md`, seção "Running with
    `boto run`": o proxy reescreve o `path`, com o trecho para spas gerados
    antes;
  - `CHANGELOG.md`, em `[Unreleased]`: `Changed` (o `path` com o
    `SCRIPT_NAME`) e `Added` (o proxy do spa, com o trecho).
- **Dependências:** 1 e 2.
- **Comando:** a prova do site (`.claude/rules/docs-site.md`).
