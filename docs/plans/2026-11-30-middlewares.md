# Plano: Boto::Middleware

Status: concluído (2026-11-30)

## Objetivo

Permitir middlewares próprios do projeto, sem o formato de plugin: uma classe
`Boto::Middleware` com `call(env)` que segue com `app.call(env)`, ligada no
projeto (`app.middleware [X, Y]` no `config/app.rb`, antes do roteamento) ou num
endpoint (`middleware X` na classe, só para ele).

```ruby
# apps/pedidos/middlewares/request_id.rb
class Pedidos::RequestId < Boto::Middleware
  HEADER = "x-request-id"

  def call(env)
    status, headers, body = app.call(env)
    [status, headers.merge(HEADER => env.fetch("HTTP_X_REQUEST_ID") { SecureRandom.uuid }), body]
  end
end

# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.middleware [Pedidos::RequestId, Pedidos::Timing]
end

# apps/pedidos/endpoints/orders/create.rb
class Pedidos::Orders::Create < Boto::Endpoint
  post "/orders"
  middleware Pedidos::Audit, action: "create_order"
end
```

## Decisões

- **Interface:** `initialize(app, **options)` guarda o `app` e chama o
  `configure(**options)` privado (vazio por padrão), onde as opções são
  validadas no boot, como nos plugins. `call(env)` padrão só repassa.
- **Ordem no request:** plugins globais -> middlewares do projeto -> roteador
  -> plugins de endpoint (auth, rate_limit) -> middlewares do endpoint ->
  params/body -> `call` do endpoint. Assim hosts, cors e auth sempre rodam
  antes do código do usuário.
- **`app.middleware` aceita só um Array de classes** (sem opções; qualquer
  outro argumento é `ArgumentError`). Os middlewares rodam na ordem do array:
  o primeiro é o mais externo. Uma segunda chamada (ex.: em
  `environments/*.rb`) acrescenta os novos depois dos já declarados.
- **No endpoint**, `middleware X, **options` declara um por vez, também na
  ordem de declaração.
- **Instâncias criadas no boot**, uma cadeia por app e uma por endpoint.
  Sem middleware declarado, o caminho do request fica igual ao de hoje.
- **Erros** levantados num middleware passam pelo tratamento central de
  sempre (`Boto::Error` -> JSON, resto -> 500).
- **Pasta:** `middlewares/` entra em `Project::CODE_DIRS`
  (`middlewares/request_id.rb` -> `Pedidos::RequestId`).
- Declarar duas vezes a mesma classe no mesmo nível é `ArgumentError`.
  Classe que não herda de `Boto::Middleware` também.

## Fora de escopo

- `skip` de middleware do projeto num endpoint.
- Lifecycle (`start`/`stop`/`drain`/health checks): continua só nos plugins.
- Gerador `boto g middleware`.
- Middleware Rack de terceiros (ex.: `Rack::Deflater`) sem herdar de
  `Boto::Middleware`.
- Herança de `middleware` entre classes de endpoint (segue o mesmo
  comportamento do `skip`, que não herda).

## Tasks

### 1. Classe base `Boto::Middleware`

- **Objetivo:** classe base e o montador da cadeia.
- **Arquivos:** `gems/boto-rb/lib/boto/middleware.rb`,
  `gems/boto-rb/test/boto/middleware_test.rb`.
- **API:** `attr_reader :app`; `initialize(app, **options)`; `call(env)`
  repassa; `configure` privado vazio; `call_next(env)` protegido, que chama o
  próximo da cadeia (`app.call(env)`) e devolve a tripla dele; `request(env)`
  protegido, que devolve `Rack::Request.new(env)` (sem memoizar: a instância
  é compartilhada entre requests); `Boto::Middleware.chain(declarations,
  inner)`, onde `declarations` é uma lista de `[klass, options]` e o
  primeiro fica por fora; lista vazia devolve `inner` sem embrulhar.
- **Testes:** repasse padrão; `call_next` devolve a tripla do próximo e
  propaga a mudança feita no env; `request(env)` lê o mesmo env; subclasse
  alterando request e resposta; opção
  inválida em `configure` levanta no `new`; ordem da cadeia; lista vazia
  devolve o mesmo objeto.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec ruby -Ilib -Itest test/boto/middleware_test.rb`

### 2. `app.middleware` no `Boto::Configuration`

- **Objetivo:** declarar middlewares do projeto.
- **Arquivos:** `gems/boto-rb/lib/boto/configuration.rb`,
  `gems/boto-rb/test/boto/configuration_middleware_test.rb`.
- **API:** `middleware(classes)` aceita só um `Array` de classes (usa
  `ensure_not_built!`, devolve `self`); `middlewares` devolve lista congelada
  de `[klass, {}]` na ordem do array, com as chamadas seguintes acrescentadas
  no fim.
- **Testes:** ordem do array preservada; segunda chamada acrescenta no fim;
  argumento que não é Array (classe solta, nil, Hash) levanta
  `ArgumentError`; array vazio levanta `ArgumentError`; item que não herda de
  `Boto::Middleware` levanta `ArgumentError`; mesma classe duas vezes (no
  mesmo array ou entre chamadas) levanta `ArgumentError`; declaração depois
  do build levanta.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec ruby -Ilib -Itest test/boto/configuration_middleware_test.rb`

### 3. `middleware` na DSL do `Boto::Endpoint`

- **Objetivo:** declarar middlewares de um endpoint.
- **Arquivos:** `gems/boto-rb/lib/boto/endpoint/endpoint.rb`,
  `gems/boto-rb/test/boto/endpoint/endpoint_middleware_test.rb`.
- **API:** `middleware(klass, **options)` e `middlewares` (lista congelada,
  vazia por padrão, no mesmo estilo de `skip`/`skipped_plugins`).
- **Testes:** ordem; validação da classe; duplicata; endpoint sem declaração
  devolve lista vazia.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec ruby -Ilib -Itest test/boto/endpoint/endpoint_middleware_test.rb`

### 4. Pasta `middlewares/` nos projetos

- **Objetivo:** carregar `middlewares/` pelo Zeitwerk sob o namespace do
  projeto, e incluí-la na checagem de isolamento e no reload do `boto run`.
- **Arquivos:** `gems/boto-rb/lib/boto/solution/project.rb` (`CODE_DIRS`),
  `gems/boto-rb/test/boto/solution/project_loader_test.rb`,
  `gems/boto-rb-cli/test/boto/cli/commands/run_test.rb`.
- **Testes:** `middlewares/request_id.rb` carrega como `<Namespace>::RequestId`;
  o glob de reload do `boto run` inclui `middlewares/`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` e
  `cd gems/boto-rb-cli && bundle exec rake test`

### 5. Ligar as cadeias no `Boto::App` e no boot

- **Objetivo:** executar os middlewares no request.
- **Arquivos:** `gems/boto-rb/lib/boto/http/app.rb`,
  `gems/boto-rb/lib/boto/solution/boot.rb`,
  `gems/boto-rb/test/boto/http/app_middleware_test.rb`.
- **Mudança:** `App.new(middlewares: [])`; `@handler =
  Plugin::Stack.build(@global_plugins, Middleware.chain(middlewares,
  method(:dispatch)))`; no `entry_for`, o handler do endpoint passa a ser
  `Plugin::Stack.build(plugins, Middleware.chain(endpoint.middlewares,
  endpoint_handler(base)))`, e o endpoint só fica sem handler quando não tem
  plugins nem middlewares. O boot passa `middlewares: config.middlewares`.
- **Testes (Rack::MockRequest):** middleware do projeto roda também em 404;
  roda depois de um plugin global; middleware de endpoint roda depois do
  `:auth` (request sem token não chega nele) e só no endpoint que o declarou;
  ordem de vários middlewares; `Boto::Error` levantado no middleware vira JSON;
  outro erro vira 500; app sem middlewares responde igual.
- **Dependências:** 1, 2 e 3.
- **Comando:** `cd gems/boto-rb && bundle exec ruby -Ilib -Itest test/boto/http/app_middleware_test.rb`

### 6. Documentação

- **Objetivo:** documentar a feature.
- **Arquivos:** `CLAUDE.md` (core e estrutura do projeto), `README.md`,
  `gems/boto-rb-cli/templates/solution/AGENTS.md.erb`, `CHANGELOG.md`
  (`Unreleased`, Added).
- **Dependências:** 5. Feita por mim, sem subagente.

## Fechamento

- Suíte completa das gems `boto-rb` e `boto-rb-cli`, com e sem YJIT.
- Skill `benchmark` no hello world: sem middleware declarado, req/s e
  alocações por request não podem mudar.
