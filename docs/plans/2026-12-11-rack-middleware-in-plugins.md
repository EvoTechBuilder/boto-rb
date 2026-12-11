# Plano: middleware Rack no `config/plugins.rb` (`plugin.rack`)

Proposta: [0059](../proposals/0059-rack-middleware-in-plugins.md) (aprovada).

Status: em andamento

## Objetivo

`plugin.rack Classe, *args, **opts, &bloco` liga qualquer middleware Rack na
pilha de plugins globais, na ordem das linhas, com mescla por ambiente,
fronteira de erro e span de telemetria.

## Fora de escopo

- `app.middleware` e `middleware` do endpoint seguem só com
  `Boto::Middleware`.
- Nada de `skip` para middleware Rack (é sempre global).
- `Rack::Lint` em development.

## Fatos do código que o plano segue

- `Boto::Configuration` guarda `@declarations` (chave `Symbol` = nome do
  plugin, valor `Declaration(klass:, options:, phase:)`); `declare` mescla
  entre fases e recusa repetição na mesma fase; `remove(name)` usa
  `name.to_sym`; `build` faz `klass.new(env_name:, env:, project_dir:,
  project_credentials:, **defaults, **options)`.
- `Boto::Plugin::Stack.build(plugins, inner, on_error:, wrapper:)` só monta
  plugins com `handles_requests?`; cada um vira
  `ErrorBoundary.wrap(wrap(plugin, app, wrapper), on_error)`; o `wrap` usa
  `wrapper.wrap_plugin(plugin, app)` (o `:telemetry`) ou
  `->(env) { plugin.call(env, app) }`.
- O `:telemetry` delega a
  `Boto::Telemetry::Instrumentation::PluginSpans.wrap(plugin, app)`, que tira
  o tempo interno com um lambda criado por request; um middleware Rack é
  construído uma vez, então o tempo interno vai para estado da fiber
  (`Thread.current[...]` é local da fiber).

## Tasks

### 1. `Boto::Plugin::RackMiddleware` e a `Stack`

- **Objetivo:** plugin `scope :global` que guarda a classe Rack, os
  posicionais, as opções, o bloco e o local da declaração; `#build(app)`
  constrói o middleware (`klass.new(app, *args, **options, &block)`), confere
  `respond_to?(:call)` e, se o `new` falhar ou o objeto não responder a
  `call`, levanta `ArgumentError` com
  `"plugin.rack <Classe> (<arquivo>:<linha>): <motivo>"`;
  `#middleware_name` devolve o nome da classe; `handles_requests?` é `true`.
  A `Stack.wrap` usa `plugin.build(app)` para ele quando não há wrapper.
- **Arquivos:** `gems/boto-rb/lib/boto/plugin/rack_middleware.rb` (novo),
  `gems/boto-rb/lib/boto/plugin/stack.rb`,
  `gems/boto-rb/test/boto/plugin/rack_middleware_test.rb` (novo),
  `gems/boto-rb/test/boto/plugin/stack_test.rb`.
- **Testes:** `new` chamado uma vez com o próximo app e os argumentos;
  middleware entre dois plugins roda entre eles; middleware que responde sem
  chamar o app interrompe; erro levantado vira a resposta do `on_error`;
  classe que não aceita `new(app)` e objeto sem `call` levantam com a
  mensagem e o local.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec ruby -Itest -Ilib test/boto/plugin/rack_middleware_test.rb && bundle exec ruby -Itest -Ilib test/boto/plugin/stack_test.rb`

### 2. `Declarations#rack` e a `Configuration`

- **Objetivo:** `plugin.rack(klass, *args, **options, &block)` registra a
  declaração com a classe Rack como chave (`Declaration` com `klass:
  RackMiddleware` e as opções `middleware:, args:, options:, block:,
  location:`); mesma classe num arquivo de ambiente troca tudo e mantém a
  posição; classe só do ambiente entra no fim; repetida na mesma fase levanta
  com arquivo e linha; `remove` aceita a classe. `declared?`/`options_of`
  seguem por símbolo.
- **Arquivos:** `gems/boto-rb/lib/boto/plugin/declarations.rb`,
  `gems/boto-rb/lib/boto/configuration.rb`,
  `gems/boto-rb/test/boto/plugin/declarations_test.rb`,
  teste de configuração por ambiente existente.
- **Testes:** os de "Ambientes" e "Declarations#rack" da proposta.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`

### 3. Span de telemetria

- **Objetivo:** `PluginSpans.wrap` reconhece o `RackMiddleware`: monta uma vez
  o app interno que soma o tempo interno no estado da fiber e constrói o
  middleware com ele; o span `plugin` leva o nome da classe e só o tempo
  próprio; sem trace, chama o middleware direto.
- **Arquivos:**
  `gems/boto-rb-telemetry/lib/boto/telemetry/instrumentation/plugin_spans.rb`,
  `gems/boto-rb-telemetry/test/boto/telemetry/instrumentation/plugin_spans_test.rb`.
- **Testes:** span com o nome da classe e tempo próprio; duas fibers ao mesmo
  tempo não misturam o tempo; dois middlewares Rack aninhados.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`

### 4. Integração

- **Objetivo:** app real com `config/plugins.rb` e `plugin.rack`:
  `Rack::Deflater` comprime quando o cliente aceita e o `if:` pula o
  `text/event-stream`; vale para 404, 405 e preflight; spa com
  `config/plugins.rb` aceita `plugin.rack`.
- **Arquivos:** `gems/boto-rb/test/boto/http/app_rack_middleware_test.rb`
  (novo) e o teste de boot do spa no `boto-rb-cli`.
- **Depende de:** 2.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`

### 5. Site e CHANGELOG

- **Objetivo:** seção "Middlewares Rack" em `site/guide/plugins.md` e
  `site/pt-BR/guide/plugins.md` (ordem, ambientes, SSE com `if:`, BREACH,
  IO bloqueante, conexão no primeiro `call` por causa do fork);
  `plugin.rack` em `site/reference/configuration.md` e na versão pt-BR;
  linha em `Unreleased > Added` do `CHANGELOG.md`.
- **Depende de:** nada (roda em paralelo com 1).

## Depois

Suíte completa, `sync-claude-context` e plano marcado como concluído.
