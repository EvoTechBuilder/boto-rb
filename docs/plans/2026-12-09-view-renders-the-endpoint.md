# Plano: `Boto::View` renderiza o retorno do endpoint

Status: concluído (2026-12-09)

Proposta: [0058](../proposals/0058-view-renders-the-endpoint.md) (aprovada).

## Objetivo

A página do template web passa a ser um `Boto::Endpoint` comum (com
`returns`) mais uma `Boto::View` em `src/views/`, que só recebe o retorno
dele e chama endpoints nas ações (`call_endpoint`, `reload`). Componentes
ganham `source`. `Boto::PageEndpoint` sai. Lançamento na 2.0.0, junto com a
0057.

## Fora de escopo

- Página de erro HTML configurável: entra uma página mínima, sem DSL.
- Transporte WebSocket.
- Mudanças no compilador de templates além de onde ele lê os params da
  página.

## Decisões de implementação

- **Chamada no mesmo processo** (`call_endpoint`, `source`, GET da página):
  roda o `authorize` e o `rate_limit` do endpoint alvo, converte os kwargs
  pelos `params` dele (erro de validação vira 422), chama o `call` e
  serializa pelo `returns`, sem JSON. O principal é o do request que já
  passou pela pilha do endpoint espelhado. Um alvo com `authenticate`
  diferente do endpoint espelhado, ou que não pula o `:auth` quando o
  espelhado pula, é recusado no boot (a autenticação já aconteceu uma vez).
- **GET da página:** a extensão web liga uma view ao endpoint descoberto pelo
  caminho espelhado. A `Entry` ganha um campo `view` (nil por padrão); o
  `EndpointRunner` só olha o `Accept` quando ele existe. Uma rota só, sem
  `DuplicateRouteError`.
- **Ações** (`POST /_boto/web`): passam pela pilha do endpoint espelhado,
  como hoje passam pela da página; o snapshot guarda os params do endpoint.
- **Erros no HTML:** um `Boto::Error` num GET com `Accept: text/html` de um
  endpoint com view vira uma página mínima (`Boto::Web::ErrorPage`, status e
  título, sem detalhes).

## Tasks

### 1. Core: chamar um endpoint no mesmo processo

- **Objetivo:** `Builder#invoke(endpoint_class, env, **params)` devolve o
  retorno serializado (Hash ou Array) ou levanta o `Boto::Error` do alvo
  (`Unprocessable` com os erros dos params). Acha a `Entry` pela classe
  (índice montado no boot no `EndpointCatalog`). Recusa no boot o que a
  seção de decisões recusa (exposto como `Builder#check_invocable!(from:,
  to:)`).
- **Arquivos:** `gems/boto-rb/lib/boto/http/app/builder.rb`,
  `endpoint_catalog.rb`, `endpoint_runner.rb`, `response_builder.rb`
  (extrair `serialize_value` sem `JSON.generate`), um novo
  `gems/boto-rb/lib/boto/http/app/in_process_call.rb`.
- **Testes:** `gems/boto-rb/test/boto/http/app/in_process_call_test.rb`:
  retorno serializado (objeto e lista), param inválido (422), `authorize`
  negado (403), `rate_limit`, `Operation::Result` de falha, endpoint
  desconhecido, `authenticate` incompatível recusado.
- **Depende de:** 0057 concluída (o `EndpointRunner` muda nas duas).
- **Comando:** `cd gems/boto-rb && bundle exec rake test` (com e sem YJIT).

### 2. Core: o endpoint responde HTML quando tem view

- **Objetivo:** `Entry` ganha `view` (nil); `Builder#attach_view(endpoint_class,
  responder)` o preenche no boot. No `EndpointRunner`, com `view` e
  `Accept` que prefere `text/html`, o retorno do `call` (serializado) vai
  ao `responder.call(retorno, env)`, que devolve a tripla Rack; senão,
  JSON como hoje. Toda resposta `problem+json` desse request (plugin,
  guard, params ou o `call`) vira `responder.error(status, env)`, mantendo
  os headers (`Set-Cookie`, `WWW-Authenticate`, `Retry-After`).
- **Arquivos:** `gems/boto-rb/lib/boto/http/app.rb` (Entry),
  `builder.rb`, `endpoint_runner.rb`, `entry_builder.rb`.
- **Testes:** `.../endpoint_runner_view_test.rb`: HTML com
  `Accept: text/html`, JSON sem ele e com `application/json`, erro no
  caminho HTML, endpoint sem view sem mudança (e sem alocação a mais).
- **Depende de:** 1.
- **Comando:** o mesmo; benchmark antes e depois (skill `benchmark`).

### 3. Core: `views/` carrega classes sob `<Projeto>::Views`

- **Objetivo:** `src/views/**/*.rb` vira `<NS>::Views::...` no Zeitwerk;
  `_layouts/` e `_components/` são ignorados; `template_path_for` de um
  arquivo em `views/` é o `.html.erb` ao lado; o template de um componente
  segue em `views/_components/`. Sai o `Boto::ViewsLayoutError` (e
  `misplaced_view_files`, `view_file_destination`, o trecho do
  `Layout.check!`). `ProjectLayout#view_for_endpoint(path)` e
  `#endpoint_for_view(path)` dão o caminho espelhado.
- **Arquivos:** `gems/boto-rb/lib/boto/solution/project_layout.rb`,
  `project_loader.rb`, `layout.rb`, remover `views_layout_error.rb`;
  `gems/boto-rb-cli/lib/boto/cli/server/reload_setup.rb` (`.rb` de
  `views/` passa a ser código).
- **Testes:** `test/boto/solution/{project_layout,project_loader_views,layout}_test.rb`
  e o do reload.
- **Depende de:** nada (pode rodar em paralelo com 1).
- **Comando:** `cd gems/boto-rb && bundle exec rake test`;
  `cd gems/boto-rb-cli && bundle exec rake test`.

### 4. Web: `Boto::View` e o GET da página

- **Objetivo:**
  - `gems/boto-rb-web/lib/boto/view.rb`: `Boto::View < Boto::Component`
    com `layout`, `mount(retorno)`, `call_endpoint`, `reload`,
    `Boto::View::EndpointError` (`status`, `messages`) e
    `Boto::View::LayerError`; sem `env`, `request` nem `principal`
    (cookies ficam, na task 7); `call_endpoint` dentro do `mount` levanta
    `ArgumentError`.
  - `Registry`: views de `<NS>::Views`, cada uma ligada ao endpoint
    espelhado (sem endpoint, sem `get`/`query` ou sem `returns`:
    `RegistryError`); template obrigatório.
  - `AppExtension`: `builder.attach_view(endpoint, PageResponder)` no lugar
    de `builder.endpoint(PageRoute.for(...))`; `PageResponder` monta a
    view com o retorno, renderiza com o layout e serve `ErrorPage` nos
    erros.
  - Sai `page_endpoint.rb` e `page_route.rb`; `page_cookies.rb` fica para
    a task 7.
- **Arquivos:** os acima, mais `web/registry.rb`, `web/runtime.rb`,
  `web/layouts.rb`, `web/view_loader.rb`, `web/error_page.rb`,
  `web/compiler/module_writer.rb` e `web/compiler/type_scope.rb`,
  `web/renderer/render_context.rb` (os params vêm do endpoint).
- **Testes:** `test/boto/view_test.rb` (substitui `page_endpoint_test.rb`),
  `web/registry_test.rb`, `web/page_request_test.rb`,
  `web/layout_app_test.rb`, `web/app_extension_test.rb`; os helpers de
  `test/support/app/endpoints/*` viram endpoint + view.
- **Depende de:** 2 e 3.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`.

### 5. Web: ações, `reload` e tempo real pelo endpoint

- **Objetivo:** o `Dispatcher` e os transportes rodam a ação pela pilha do
  endpoint espelhado; o snapshot guarda os params do endpoint; o `refresh`
  de uma view vira `reload` (roda o endpoint de novo e o `mount` com o
  retorno); o `EventsEndpoint` usa os params do endpoint para o canal; o
  default `EMPTY_ENV` e o `attach_request` saem.
- **Arquivos:** `web/dispatcher.rb`, `web/snapshot.rb`,
  `web/snapshot/inputs.rb`, `web/transports/http.rb`,
  `web/transports/sse.rb`, `web/events_endpoint.rb`.
- **Testes:** `web/{dispatcher,snapshot,sse,app}_test.rb` e os de
  `test/support/dispatch/*`.
- **Depende de:** 4.
- **Comando:** o mesmo.

### 6. Web: componente com `source`

- **Objetivo:** `source Endpoint, param: :input` (as regras da seção
  "O que o `source` aceita" da proposta, conferidas no boot); o
  `render_child` e o kind `mount` recebem o env para chamar o `source`;
  o GET da página roda os `source` em paralelo (`concurrently`); o
  `refresh` de um componente com `source` roda o endpoint; um componente
  com `subscribe` ganha o tempo real (hoje só a página tem), no
  `runtime.js`/`live.js` e no SSE.
- **Arquivos:** `component.rb`, `component/definition.rb`,
  `web/renderer.rb`, `web/dispatcher.rb`, `web/registry.rb`,
  `web/compiler/module_writer.rb`, `assets/boto-web/runtime/runtime.js`,
  `runtime/live.js`, `web/events_endpoint.rb`.
- **Testes:** `component/source_test.rb` (cada recusa do boot, principal do
  request, 403 no aviso mantendo o estado), `web/renderer_test.rb`, os
  testes JS em `test/js/` do live e o orçamento de 16 KB
  (`scripts/size.js`).
- **Depende de:** 5.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test && npm test`.

### 7. Web: objetos do navegador

- **Objetivo:** a seção "Objetos do navegador" da proposta:
  - `state ..., store: :local | :session | :cookie` (DSL, snapshot,
    runtime JS que lê e grava o storage com a chave
    `boto:<classe>:<state>`, conversão pelo tipo com volta ao `default`,
    `:cookie` lido no GET);
  - `cookies[:nome]`, `set_cookie` e `delete_cookie` na view e no
    componente (o `PageCookies` passa a ser usado por eles; o env do
    request chega pelo `Dispatcher` e pelo GET, sem ser exposto);
  - `browser` (`location`, `language`, `time_zone`, `navigate`,
    `replace`, `back`, `copy`, `focus`, `scroll_to`): leitura no servidor
    e no subconjunto compilado; comandos enfileirados na resposta da ação
    e rodados no navegador depois dos estados; `navigate` recusa outro
    host.
  - `action def nome(event)`: `Boto::View::Event` (campos da proposta),
    o módulo compilado marca as ações que recebem o evento, o runtime o
    monta a partir do `Event` do DOM só nelas; o `event` do template
    ganha os mesmos campos.
- **Arquivos:** `component.rb`, `component/definition.rb`,
  `web/page_cookies.rb`, um novo `web/browser.rb`, `web/snapshot.rb`,
  `web/dispatcher.rb`, `web/compiler/*` (o `browser` no subconjunto),
  `assets/boto-web/runtime/*` (storage e comandos; orçamento de 16 KB).
- **Testes:** `component/store_test.rb`, `component/action_event_test.rb`,
  `web/browser_test.rb`, os testes
  JS do storage e dos comandos, e um spec e2e (`browser-objects.spec.js`).
- **Depende de:** 6.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test && npm test`.

### 8. Web: fixture ponta a ponta e benchmark

- **Objetivo:** as 11 páginas da fixture `test/e2e/fixture/apps/shop`
  viram endpoint + view, o negócio dos `mount` vai para os endpoints, os
  cookies de `preferences` vão para o endpoint (0057); os 14 specs passam.
  `benchmarks/apps/boto/web/` migra do mesmo jeito.
- **Arquivos:** `gems/boto-rb-web/test/e2e/fixture/apps/shop/src/**`,
  `test/e2e/*.spec.js` (só onde mudar), `benchmarks/apps/boto/web/**`.
- **Testes:** `cd gems/boto-rb-web && npx playwright test`.
- **Depende de:** 7.

### 9. CLI: gerador, template web e `boto check`

- **Objetivo:**
  - `boto g view <feature>/<action> [get <rota>]` gera o endpoint (se
    faltar, com `returns`), a view, o template e os testes dos dois;
    `boto g component` aceita `--source <Endpoint>`.
  - O template `web` do `boto add` nasce com endpoint + view.
  - Avisos: `view_source.rb`, `view_route.rb` (view sem endpoint
    espelhado), `orphan_template.rb`, `view_pub_sub.rb` e `web_project.rb`
    passam a ler `views/`; aviso novo `view_layer.rb` (falha) para view ou
    componente que referencia operation, repository ou model (Prism, como
    `isolation/scanner.rb`), com a mesma checagem levantando
    `Boto::View::LayerError` no boot em development e test.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/generators/{view_blueprint,blueprint,blueprint_builder,component_blueprint}.rb`,
  `templates/generate/{view,component}/*`, `templates/web/**`,
  `lib/boto/cli/warnings/*` citados, `commands/check.rb`.
- **Testes:** os 7 de `test/` que citam `PageEndpoint`,
  `commands/generate/{view,component}_test.rb`, `commands/add/web_test.rb`,
  `warnings/view_layer_test.rb`.
- **Depende de:** 4 (pode rodar em paralelo com 5 a 8).
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 10. Fechamento (sem subagente)

- Tutorial: `site/_tutorial/09-frontend/**` (endpoints, views, testes,
  `output.txt`) e `replay.sh`, rodado de verdade.
- Site nas duas línguas: `guide/views.md` (o ciclo em Mermaid, os quatro
  papéis de componente, o que o `source` aceita),
  `getting-started/09-frontend.md`, referência do CLI e do `boto check`.
- CHANGELOG: `BREAKING CHANGE` com o guia de migração.
- `CLAUDE.md` pela skill `sync-claude-context`.
- Suíte completa com e sem YJIT, prova do site e a release 2.0.0 pela
  skill `release`.
- **Depende de:** 1 a 9 e a 0057.

## Ordem

0057 inteira; depois 1 e 3 em paralelo; 2; 4; então 5 → 6 → 7 → 8 em
sequência e 9 em paralelo com elas; por fim 10.
