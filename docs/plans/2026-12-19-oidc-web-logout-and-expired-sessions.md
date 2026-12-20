# Plano: logout e sessão expirada no projeto web com OIDC

Status: concluído (2026-12-20). Suíte completa verde com YJIT ligado e desligado; o teste de alocação do redirect externo por GET ficou em 15 antes e depois, e o caminho do request aceito não mudou (sem benchmark). Desvio: o recarregamento do runtime ficou em duas linhas no `send`, com a página carregada há mais de 10 s no lugar do `sessionStorage`, e o orçamento subiu para 17 KB (decisão do usuário). Spike refeito sem o contorno do `form-action`: logout e recarregamento conferidos no navegador. Proposta:
[0078](../proposals/0078-oidc-web-logout-and-expired-sessions.md).

## Objetivo

Num projeto `web` com o `:oidc` e o `:secure_headers` padrão, o usuário
consegue sair (a sessão do provedor termina) e uma ação com a sessão vencida
leva ao login. O gerador escreve um logout que um formulário chama, e o
`boto check` roda sem as variáveis de produção.

## Fora de escopo

- `_method` (method override) para formulários HTML.
- Logout por front-channel ou back-channel.
- `id_token_hint` sem `keep_tokens`.

## Tasks

### 1. Página de saída no redirect externo (core)

- **Objetivo:** `redirect_to` com um objeto externo (`boto_redirect_location`)
  num request `POST`, `PUT`, `PATCH` ou `DELETE` que prefere HTML responde
  200 com uma página de saída no lugar do status do redirect.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/http/app/exit_page.rb` (novo):
    `Boto::App::ExitPage.response(url)` devolve
    `[200, { "content-type" => "text/html; charset=utf-8", "cache-control" => "no-store" }, [html]]`,
    com `<!DOCTYPE html>`, `<meta http-equiv="refresh" content="0; url=URL">`
    e `<a href="URL">Continue</a>`; a URL passa por `CGI.escapeHTML`; o resto
    são constantes congeladas.
  - `gems/boto-rb/lib/boto/http/app/response_builder.rb`: `redirect_response`
    usa a `ExitPage` quando `redirect.external`, o método não é `GET` nem
    `HEAD` e `HtmlPreference.html?(env["HTTP_ACCEPT"])`; o caminho de hoje não
    muda (o método e o `Accept` só são lidos num redirect externo).
  - Os `Set-Cookie` do endpoint seguem na página como seguem no 303: conferir
    onde o `endpoint_runner.rb` os junta à tripla e garantir que valem para a
    página também.
- **Testes:** `gems/boto-rb/test/boto/http/app/exit_page_test.rb` (HTML com a
  URL escapada: `"`, `<`, `&`; headers) e casos em
  `gems/boto-rb/test/boto/endpoint/redirect_test.rb`, pelo `Rack::MockRequest`
  de um app com um endpoint que redireciona para um objeto com
  `boto_redirect_location`: `POST` + `Accept: text/html` dá 200 com a página e
  o `Set-Cookie`; `GET` dá 303; `POST` com `Accept: application/json` dá 303;
  `POST` para um caminho do site dá 303. Um teste de alocação: um `GET` com
  redirect externo aloca o mesmo que hoje (medir antes da mudança e fixar o
  teto).
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` (com e sem
  `RUBY_YJIT_ENABLE=1`).

### 2. `X-Boto-Csrf: session` no 403 do `:csrf`

- **Objetivo:** quando a sessão não tem token CSRF (`session_token(env)` é
  `nil`), o 403 do token leva o header `x-boto-csrf: session`; um token errado
  numa sessão com token e o `Origin` divergente seguem sem o header.
- **Arquivos:** `gems/boto-rb-security/lib/boto/plugins/csrf.rb` (constantes
  para o nome e o valor do header; o `forbidden` recebe os headers extras).
- **Testes:** `gems/boto-rb-security/test/boto/plugins/csrf_test.rb`: sessão
  vazia + `POST` com um token qualquer dá 403 com o header; sessão com token +
  token errado dá 403 sem o header; `Origin` de outro site dá 403 sem o
  header; o corpo continua o `problem+json` de hoje.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 3. Runtime recarrega a página numa sessão vencida

- **Objetivo:** no `HttpTransport#send`, um 403 com `X-Boto-Csrf: session`
  recarrega a página (`location.reload()`), só numa página carregada há mais de 10 s
  (`performance.now()`); a recusa falha como hoje (`ProtocolError`). O 401 com `X-Boto-Login`
  continua como está.
- **Arquivos:** `gems/boto-rb-web/assets/boto-web/net/transport.js` (duas linhas no
  `send`; os testes trocam `location` e `performance` no `globalThis`), e
  `scripts/size.js` com o orçamento em 17 KB (feito na execução: a feature
  não cabia nos 16 KB).
- **Testes:**
  - `gems/boto-rb-web/test/js/net/transport.test.js`: 403 com o header
    recarrega e a ação falha com `ProtocolError`; numa página carregada
    há 10 s ou menos não recarrega; 403 sem o header não recarrega; o 401 de hoje segue igual.
  - `gems/boto-rb-web/test/e2e/expired-session.spec.js` (novo): em `/tally`,
    `page.context().clearCookies()`, clique em `bump`, a página recarrega e o
    clique seguinte conta (`Cliques: 1`), com o relógio do Playwright
    adiantado 11 s; sem adiantar, a página não recarrega.
  - Orçamento: `node scripts/size.js` abaixo de 17 KB.
- **Dependências:** 2 (o e2e precisa do header).
- **Comando:** `cd gems/boto-rb-web && npm test && npx playwright test
  test/e2e/expired-session.spec.js && node scripts/size.js`.

### 4. `boto g oidc-login` gera o logout com `POST`

- **Objetivo:** o `destroy` gerado declara `post "/logout"`.
- **Arquivos:** `gems/boto-rb-cli/templates/generate/oidc_login/destroy.rb.erb`
  (e o comentário do `destroy_test.rb.erb`, se citar o verbo).
- **Testes:** `gems/boto-rb-cli/test/boto/cli/commands/generate/oidc_login_test.rb`
  confere `post "/logout"` no arquivo gerado.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec ruby -Ilib -Itest
  test/boto/cli/commands/generate/oidc_login_test.rb`.

### 5. Configuração de produção com o env de development (CLI)

- **Objetivo:** uma peça que avalia a configuração de `production` de um
  projeto e, quando ela para num `KeyError` do env, completa a chave com o
  valor dos arquivos `.env*` de `development` (do projeto e da raiz da
  solution, pelo `Boto::Env::Files.read`) e tenta de novo, até passar ou
  achar uma chave que não existe em nenhum. Devolve a configuração e as
  chaves completadas.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/workspace/production_config.rb` (novo):
    `Boto::CLI::Workspace::ProductionConfig.new(plan, root:, env: ENV)` com
    `#configuration(name)` -> `Result(config, fallback_keys)` e
    `#app(name)` (o `Boto::Boot#app(name, start: false, env_name:
    "production")` com o mesmo env completado). O env completado entra no
    `Boto::Boot.new(..., process_env: env.to_h.merge(extras))`; o core não
    muda.
  - `gems/boto-rb-cli/lib/boto/cli/gemfiles/gem_check.rb`: usa a
    `ProductionConfig`; a mensagem de um `KeyError` sem valor em development
    ganha a dica da proposta.
- **Testes:** `gems/boto-rb-cli/test/boto/cli/workspace/production_config_test.rb`
  (projeto temporário: chave só no `.env.development.local` -> configuração e
  `fallback_keys`; chave em nenhum -> `KeyError` com a chave; projeto sem
  `plugin.env` -> `fallback_keys` vazio) e o caso da dica em
  `test/boto/cli/commands/check/gems_test.rb`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec ruby -Ilib -Itest
  test/boto/cli/workspace/production_config_test.rb
  test/boto/cli/commands/check/gems_test.rb`.

### 6. Aviso do check sobre as chaves de development

- **Objetivo:** o `boto check` avisa, sem falhar, as chaves que a
  configuração de produção só achou em development, citando os nomes e nunca
  os valores; o `oidc_plugin` do check usa a `ProductionConfig#app`, para os
  `weakened_options` aparecerem nesse projeto.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/warnings/env_fallback.rb`
  (novo, `MESSAGE` da proposta) e `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`
  (o aviso e o `oidc_plugin`; o arquivo já passa de 250 linhas, então a parte
  nova vai num método curto ou num módulo à parte, sem crescer o arquivo).
- **Testes:** `gems/boto-rb-cli/test/boto/cli/warnings/env_fallback_test.rb` e
  um caso em `test/boto/cli/commands/check/warnings_test.rb`: projeto com
  `plugin.env.fetch("X")` e `X` só no `.env.development.local` -> o check sai
  com 0, avisa `X` e não imprime o valor.
- **Dependências:** 5.
- **Comando:** `cd gems/boto-rb-cli && bundle exec ruby -Ilib -Itest
  test/boto/cli/warnings/env_fallback_test.rb
  test/boto/cli/commands/check/warnings_test.rb`.

### 7. Integração com o Keycloak: logout pelo navegador

- **Objetivo:** provar o fluxo da proposta contra o Keycloak da CI: `POST
  /logout/corp` com `Accept: text/html` responde a página de saída, a URL do
  `meta refresh` é a do `end_session_endpoint`, abri-la termina a sessão do
  Keycloak e volta ao app.
- **Arquivos:** `gems/boto-rb-oidc/test/integration/keycloak_test.rb` (um
  teste ao lado de `test_logout_ends_the_keycloak_session_and_goes_back_to_the_app`,
  lendo a URL do `meta refresh` com `CGI.unescapeHTML`).
- **Testes:** o próprio; sem `BOTO_TEST_KEYCLOAK_URL`, pula como os outros.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb-oidc && BOTO_TEST_KEYCLOAK_URL=... bundle exec
  ruby -Ilib -Itest test/integration/keycloak_test.rb`.

### 8. Documentação e CHANGELOG

- **Objetivo:** o site e o CHANGELOG descrevem o comportamento novo, nas duas
  línguas (`.claude/rules/docs-site.md`).
- **Arquivos:**
  - `site/guide/oidc.md` e `site/pt-BR/guide/oidc.md`: o logout com `post`, o
    botão de sair (formulário com `authenticity_token`), a página de saída
    depois do formulário, a ação com a sessão vencida (o 403 com
    `X-Boto-Csrf: session` e o recarregamento) e os provedores lidos do env
    no `boto check`.
  - `site/guide/endpoints.md` e o pt-BR (seção do redirect): a página de saída.
  - `site/guide/views.md` e o pt-BR: o recarregamento numa sessão vencida.
  - `site/reference/cli.md` e o pt-BR (`boto check`): o aviso das chaves de
    development.
  - `CHANGELOG.md` (`Unreleased`): os itens da proposta, com a troca do
    `delete` pelo `post` em projetos já gerados.
- **Testes:** a prova do site (build, htmlproofer e `check_coverage.rb`).
- **Dependências:** 1 a 6.
- **Comando:** a prova da `.claude/rules/docs-site.md`, em `site/`.

## Ordem

- Em paralelo: 1, 2, 4 e 5.
- Depois: 3 (de 2), 6 (de 5) e 7 (de 1).
- Por último: 8, a suíte completa (`bundle exec rake test` na raiz, com e sem
  YJIT), o spike `spikes/oidc-web` refeito sem a contorna do `form-action` e
  com o `delete` trocado, e a skill `sync-claude-context`.
