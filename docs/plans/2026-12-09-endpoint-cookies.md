# Plano: cookies no `Boto::Endpoint`

Proposta: [0057](../proposals/0057-endpoint-cookies.md) (aprovada).

## Objetivo

Um `Boto::Endpoint` lê e grava cookies (`get_cookie`, `set_cookie`,
`delete_cookie`), declarados com `cookie` e `sets_cookie`, com padrões
seguros, descritos no OpenAPI e no cliente TypeScript, e conferidos pelo
`boto check`.

## Fora de escopo

- Os cookies da página do template web (`Boto::Web::PageCookies`): saem com
  a proposta 0058, que tira os cookies da view.
- Cookies assinados ou criptografados pelo endpoint (o `:sessions` já faz
  isso).

## Tasks

### 1. Core: cookies no endpoint

- **Objetivo:**
  - DSL `cookie :nome` e `sets_cookie :nome, **opções` (opções validadas
    no boot: `path:`, `domain:`, `same_site:` em `:strict`/`:lax`/`:none`,
    `http_only:`, `secure:`; `:none` sem `secure: true` recusado).
  - Métodos de instância `get_cookie(nome)` (nil quando falta; lê o
    `Rack::Request#cookies` uma vez), `set_cookie(nome, valor, expires:,
    max_age:)` e `delete_cookie(nome)`.
  - Padrões `http_only: true`, `same_site: :lax`, `path: "/"`, e
    `secure: true` quando o request é HTTPS (`Rack::Request#ssl?`, que lê o
    `X-Forwarded-Proto`) ou o ambiente não é `development`.
  - O nome do cookie do `:sessions` (env `boto.session.cookie`) é recusado.
  - Em `development` e `test`, `get_cookie`/`set_cookie`/`delete_cookie` de
    um cookie não declarado levantam `ArgumentError` com o nome e a linha de
    DSL que falta.
  - O `EndpointRunner` aplica os `Set-Cookie` enfileirados na resposta, de
    sucesso e também na de um `Boto::Error` levantado pelo `call` (um
    `unauthorized` depois de `delete_cookie` precisa apagar o cookie).
- **Arquivos:**
  - `gems/boto-rb/lib/boto/endpoint/endpoint/dsl/cookies.rb` (DSL),
  - `gems/boto-rb/lib/boto/endpoint/cookies.rb` (`Boto::Endpoint::Cookies`:
    padrões, validação, fila no env, `apply`; a lógica de
    `gems/boto-rb-web/lib/boto/web/page_cookies.rb` serve de modelo),
  - a classe do endpoint (onde estão `not_found`/`unauthorized`) e o
    `Entry`/`EntryBuilder`, se a declaração precisar ir para a entry,
  - `gems/boto-rb/lib/boto/http/app/endpoint_runner.rb`.
- **Testes:** `gems/boto-rb/test/boto/endpoint/cookies_test.rb` e
  `.../dsl/cookies_test.rb`:
  - padrões e cada opção; `:none` sem `secure` recusado no boot;
  - `secure` por ambiente e por `X-Forwarded-Proto: https`;
  - mescla das opções declaradas com as da chamada;
  - `delete_cookie` expira com o path declarado;
  - cookie do `:sessions` recusado;
  - não declarado: erro em development/test, sem erro em production;
  - ida e volta com `Rack::MockRequest` (grava, lê no request seguinte,
    apaga), inclusive `Set-Cookie` numa resposta 401;
  - sem cookie declarado, o caminho do request não aloca nada a mais
    (`Set-Cookie` ausente, env sem a chave da fila).
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` (com e sem
  `RUBY_YJIT_ENABLE=1`).

### 2. Core: OpenAPI dos cookies

- **Objetivo:** cada `cookie` vira um parâmetro `in: cookie` (string,
  opcional) da operação; cada `sets_cookie` vira o header `Set-Cookie` na
  resposta de sucesso, com a descrição das opções (`HttpOnly; SameSite=...;
  Path=...`), e a operação ganha `x-boto-cookies: true`.
- **Arquivos:** `gems/boto-rb/lib/boto/openapi/operation.rb` (e o que ele
  usar para ler a declaração).
- **Testes:** `gems/boto-rb/test/boto/openapi/...`: parâmetro `in: cookie`,
  header `Set-Cookie`, `x-boto-cookies`; endpoint sem cookie com o
  documento igual ao de hoje.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 3. CLI: cliente TypeScript e `boto check`

- **Objetivo:**
  - O cliente gerado manda `credentials: "same-origin"` no `fetch` das
    operações com `x-boto-cookies` (e no leitor de SSE, se a operação de
    eventos tiver cookie). O parâmetro `in: cookie` não vira argumento da
    função (o navegador manda o cookie sozinho).
  - Aviso do `boto check` (`warnings/endpoint_cookie_csrf.rb`): um endpoint
    com verbo que altera estado (`post`, `put`, `patch`, `delete`) que
    declara `cookie :x`, num projeto sem `:csrf`, quando o `sets_cookie :x`
    do projeto não tem `same_site: :strict`: risco de CSRF.
  - Aviso do `boto check` (`warnings/undeclared_cookie.rb`): `get_cookie`,
    `set_cookie` ou `delete_cookie` com um nome literal que o endpoint não
    declara (análise do Prism, arquivo e linha).
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/frontend/type_script_client.rb`,
  `type_script_operation.rb`, `type_script_events.rb`;
  `gems/boto-rb-cli/lib/boto/cli/warnings/endpoint_cookie_csrf.rb`,
  `undeclared_cookie.rb`; `commands/check.rb`.
- **Testes:** os do cliente (snapshot do TypeScript com e sem cookie) e um
  por aviso em `test/boto/cli/warnings/`, mais o do `boto check` em
  `test/boto/cli/commands/check/`.
- **Depende de:** 2.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 4. Fechamento (sem subagente)

- Site, nas duas línguas: guia de endpoints (seção de cookies), referência
  da DSL e do `boto check`, guia de autenticação (refresh token num cookie
  como exemplo).
- CHANGELOG em `Added`; benchmark (o `EndpointRunner` é caminho quente).
- Suíte completa com e sem YJIT; prova do site.
- **Depende de:** 1, 2 e 3.

## Ordem

1, depois 2, depois 3, depois 4. As tasks mexem em camadas que dependem uma
da outra (a declaração, o documento, o cliente que lê o documento).
