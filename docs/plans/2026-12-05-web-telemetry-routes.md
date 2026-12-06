# Plano: rotas do template web no `:telemetry` e no painel

Proposta: [0053](../proposals/0053-web-telemetry-routes.md).

**Status: concluído.** Commits 8c430ab (core), 2243f92 (telemetry), 28d9b81
(management-ui) e 351ac95 (web). Desvios: `Builder#endpoint` lê o par
`[verb, path]` de `catalog.routes` (a entrada só guarda o caminho); os tipos
`refresh`, `block` e `mount` são chaves Symbol na tabela, para uma ação com o
mesmo nome não pegar o rótulo do tipo; o rótulo da ação é escrito antes da
coerção dos args, então um 422 de argumento conta na série da ação.

## Objetivo

Cada página e cada ação de um projeto web viram um rótulo de rota que o
`:telemetry` conta em série própria, e a aba Serviços do management-ui
lista as páginas.

## Fora de escopo

- Telemetria do navegador no runtime `boto-web` (proposta futura).
- Selos `page`/`action` no monitor.
- `:telemetry` por padrão no `boto add web`.

## Tasks

### 1. `App#route_labels` e os rótulos do `Builder` (`boto-rb`)

- **Objetivo:** o app expõe, no boot, a lista congelada de rótulos de rota:
  os endpoints (`kind: :endpoint`, com `Boto::OpenAPI.operation_id`), as
  páginas que as extensões registram (`kind: :page`, com o `operation_id`),
  as rotas cruas (`kind: :raw`) e os rótulos declarados (`kind: :action`).
- **Arquivos:**
  - criar `gems/boto-rb/lib/boto/http/app/route_label.rb`:
    `Boto::App::RouteLabel = Data.define(:verb, :route, :operation, :kind, :endpoint)`
    (`endpoint`: a classe, nil em `:raw` e `:action`);
  - `gems/boto-rb/lib/boto/http/app/builder.rb`: `labels` (lista),
    `endpoint(klass, kind: :page)` guarda o rótulo (verbo e rota do
    `klass.route`, a rota já resolvida da entrada), `raw` guarda `kind: :raw`,
    `label(verb, route, kind:)` novo;
  - `gems/boto-rb/lib/boto/http/app.rb`: guarda o builder e expõe
    `route_labels` (endpoints primeiro, depois os do builder), congelado.
- **Testes:** `gems/boto-rb/test/boto/http/app_builder_test.rb` (ou um
  `route_labels_test.rb` ao lado): endpoints com operation; página extra com
  `kind: :page` e operation; rota crua; `label`; lista congelada; app sem
  extensão só com os endpoints.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` (com e sem
  `RUBY_YJIT_ENABLE=1`).

### 2. `:telemetry` lê os rótulos (`boto-rb-telemetry`)

- **Objetivo:** `Boto::Plugins::Telemetry#attach` monta as rotas do agente a
  partir de `app.route_labels` (`[verb, route, operation]`).
- **Arquivos:** `gems/boto-rb-telemetry/lib/boto/plugins/telemetry.rb`.
- **Testes:** `gems/boto-rb-telemetry/test/boto/plugins/telemetry_test.rb`:
  um app com um rótulo `:raw` e um `:action` (declarado por uma extensão de
  teste) conta o request na série do rótulo, não na de rota `nil`.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`.

### 3. A aba Serviços lista as páginas (`boto-rb-management-ui`)

- **Objetivo:** `ServiceInfo.routes_of` lê `app.route_labels`, só `:endpoint`
  e `:page`; `Route` ganha `kind`.
- **Arquivos:**
  `gems/boto-rb-management-ui/lib/boto/management_ui/panel/service_info.rb`
  e quem monta o JSON/HTML da rota, se precisar do campo.
- **Testes:**
  `gems/boto-rb-management-ui/test/boto/management_ui/panel/service_info_test.rb`:
  a página entra com `kind: :page`; ações e rotas cruas não entram.
- **Depende de:** 1. Roda em paralelo com a 2.
- **Comando:** `cd gems/boto-rb-management-ui && bundle exec rake test`.

### 4. Rótulos das ações no runtime web (`boto-rb-web`)

- **Objetivo:** cada ação, `refresh`, `block` e `mount` de cada view e
  componente tem um rótulo `POST /_boto/web/<classe>#<nome>`, declarado no
  builder e escrito no `env["boto.route"]` pelo `Dispatcher`.
- **Arquivos:**
  - criar `gems/boto-rb-web/lib/boto/web/route_labels.rb`: a partir do
    `Registry` (`views` e `components`, `definition.actions`), uma tabela
    `{ classe => { "buy" => "/_boto/web/components/buy_button#buy", ... } }`
    de strings congeladas; a classe sem o namespace do projeto, em snake_case
    (`Boto::Model::Naming.underscore` ou o do `Boto::Plugin`), partes
    separadas por `/`;
  - `gems/boto-rb-web/lib/boto/web/app_extension.rb`: declara cada rótulo
    com `builder.label("POST", rota, kind: :action)`;
  - `gems/boto-rb-web/lib/boto/web/runtime.rb`: passa a tabela ao
    `Dispatcher`;
  - `gems/boto-rb-web/lib/boto/web/page_route.rb`: no `POST`, põe
    `env["boto.route"] = "/_boto/web"` antes do dispatcher;
  - `gems/boto-rb-web/lib/boto/web/dispatcher.rb`: depois de carregar a
    classe e achar a ação (ou o tipo), escreve o rótulo no env (só quando o
    env não é o `EMPTY_ENV` congelado).
- **Testes:**
  - `test/boto/web/route_labels_test.rb`: rótulos de página e componente;
  - `test/boto/web/dispatcher_test.rb`: ação, refresh de filho e `mount`
    escrevem o rótulo; snapshot inválido e ação desconhecida não escrevem;
  - um teste de pilha Rack com um plugin global de teste que lê o
    `boto.route` depois do `app.call`: `GET` da página dá a rota da página e
    o `POST` da ação dá o rótulo da ação.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`.

### 5. Fechar (eu, não subagente)

- Suítes das quatro gems com e sem YJIT; benchmark `web_action` e
  `web_page` contra o commit anterior.
- CHANGELOG (`Added`), site nas duas línguas (`guide/telemetry.md` e
  `guide/views.md`), plano concluído, `sync-claude-context`.

## Benchmark (contra d59c261, YJIT, 3 rodadas, mediana)

| Cenário | Métrica | Antes | Depois | Variação |
|---|---|---|---|---|
| web_page | allocs/req | 173,0 | 173,0 | 0 |
| web_action | allocs/req | 283,01 | 283,01 | 0 |
| web_page | req/s | 19.632 | 19.662 | +0,2% |
| web_action | req/s | 12.190 | 11.870 | -2,6% |

O req/s e o p99 variaram muito entre as duas rodadas, também no `hello`, cujo
caminho de request não mudou (rodada 1: `web_action` 6.074 -> 10.374;
rodada 2: 12.190 -> 11.870). A medida estável, as alocações, não mudou.
