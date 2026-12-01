# Plano: telemetria (`boto-rb-telemetry`)

Status: concluído (2026-11-30)

Proposta aprovada: [0033](../proposals/0033-telemetry.md). Roda depois do
plano [plugins-file](2026-11-30-plugins-file.md).

## Objetivo

Gem `boto-rb-telemetry` com o plugin `:telemetry`: span por request e por
operation, linha de log JSON por request com `trace_id`, máscara de
parâmetros sensíveis e instrumentações oficiais por `instrument:`,
configurado pelas variáveis `OTEL_*`.

## Resultado

- E2E: Jaeger 1.62 em Docker, `boto run --processes 2` em production com
  `OTEL_EXPORTER_OTLP_ENDPOINT`: spans dos dois workers exportados no drain,
  pai vindo do `traceparent`, operation como filha, query mascarada, 404 sem
  rota, `/health` fora. O E2E achou o buffer do stdout (corrigido com
  `flush`).
- Sem `instrument: %i[pg]` no E2E: a gem da instrumentação não está no
  bundle do repositório; o caminho é coberto pelo teste do erro de gem
  ausente.
- A falha intermitente dos dois testes de integração (span sem a rota) foi
  explicada no plano das métricas: `rake test` sem `bundle exec` carregava a
  `boto-rb` instalada no sistema.

## Fora de escopo

Métricas, sinal de logs do OpenTelemetry, instrumentação própria do Sequel.

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`):
`cd gems/<gem> && rtk bypass bundle exec rake test`

### 1. Rota e erro no `env` (core)

- **Arquivos:** `gems/boto-rb/lib/boto/http/app.rb` (a rota casada em
  `env["boto.route"]`, a string já existente na rota compilada, sem
  alocar; a exceção do 500 em `env["boto.error"]`), testes.
- **Testes:** endpoint com parâmetro grava `/users/:id`; 404 não grava;
  500 grava a exceção; endpoint com plugin de endpoint também grava.
- **Benchmark:** skill `benchmark` antes e depois (cenário `hello`).
- **Depende de:** plano plugins-file concluído.

### 2. Gem nova, `Filter` e `RequestLog`

- **Arquivos:** `gems/boto-rb-telemetry/` (`boto-rb-telemetry.gemspec`,
  `Rakefile`, `LICENSE`, `lib/boto/telemetry.rb`,
  `lib/boto/telemetry/version.rb` na versão das outras gems,
  `lib/boto/telemetry/filter.rb`, `lib/boto/telemetry/request_log.rb`,
  `test/`), `Gemfile` da raiz (`gemspec path:`), `Rakefile` da raiz
  (`GEM_DIRS`), `.github/workflows/ci.yml` (listas de gems do teste e da
  publicação, depois da `boto-rb`).
- **Dependências:** `boto-rb` (= versão), `opentelemetry-sdk ~> 1.13`,
  `opentelemetry-exporter-otlp ~> 0.37`. Primeiro passo: `bundle install`
  e confirmar que as duas carregam no Ruby 4.0; se não, parar e reportar.
- **Testes:** `Filter` (padrões, variações como `user_password` e
  `X-Api-Key`, `filter:` extra, valores comuns intactos); `RequestLog`
  (campos, rota ausente, duração, query mascarada, JSON válido).
- **Depende de:** nada (pode rodar junto da 1).

### 3. Plugin `:telemetry`

- **Arquivos:** `gems/boto-rb-telemetry/lib/boto/plugins/telemetry.rb`,
  testes.
- **O quê:** plugin global. `configure(filter: [], instrument: [], log: true,
  output: $stdout)`; `start` configura o SDK uma vez por processo
  (`service.name` = `OTEL_SERVICE_NAME`, senão o projeto; exportador OTLP só
  com `OTEL_EXPORTER_OTLP_ENDPOINT`) e liga as instrumentações (gem ausente:
  erro com o nome da gem); `call` extrai o `traceparent`, abre o span
  `SERVER`, chama o app, renomeia com `boto.route`, grava status e a exceção
  de `boto.error`, escreve a linha de log; `stop` faz `shutdown` do
  provider.
- **Testes** (com `InMemorySpanExporter`): nome e atributos; 404 sem rota;
  500 com status de erro e exceção; `traceparent` vira o pai; `log: false`;
  `trace_id` do log igual ao do span; `instrument:` com gem ausente; sem
  endpoint, nenhum exportador OTLP.
- **Depende de:** 1 e 2.

### 4. Span das operations

- **Arquivos:**
  `gems/boto-rb-telemetry/lib/boto/telemetry/operation_tracing.rb`, ligado
  no `start` do plugin (`prepend` em `Boto::Operation.singleton_class`, uma
  vez), testes.
- **Testes:** span filho do request com o nome da classe e
  `boto.operation.result` `success`/`failure`; sem o plugin, nenhum span.
- **Depende de:** 3.

### 5. Benchmark, docs e E2E

- **Arquivos:** `benchmarks/` (cenário `hello_telemetry`, sem exportar),
  `README.md` (seção de telemetria, tabela de plugins e gems),
  `CHANGELOG.md`, `gems/boto-rb-telemetry/README.md`.
- **E2E:** Jaeger em Docker (`jaegertracing/all-in-one`), um projeto com
  `:telemetry` e `instrument: %i[pg]`, `boto run --processes 2` em
  production, alguns requests e o trace (request, operation e consulta)
  visível na API do Jaeger.
- **Depende de:** 4.

## Ordem

1 e 2 em paralelo → 3 → 4 → 5, suíte completa, `sync-claude-context`.
