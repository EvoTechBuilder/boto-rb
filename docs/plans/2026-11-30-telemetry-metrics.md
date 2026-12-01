# Plano: métricas no `:telemetry`

Status: concluído (2026-11-30)

Proposta aprovada: [0035](../proposals/0035-telemetry-metrics.md).

## Objetivo

O `:telemetry` exporta por OTLP `http.server.request.duration`,
`http.server.active_requests` e `boto.operation.duration`, com
`metrics: true` por padrão, uma configuração por processo e
`service.instance.id` por worker.

## Resultado

- E2E: OpenTelemetry Collector 0.111 em Docker (receiver OTLP, exporter
  Prometheus), `boto run --processes 2` em production com
  `OTEL_METRIC_EXPORT_INTERVAL=3000`: 20 requests aparecem divididos entre
  os dois workers (17 + 3), cada um com o seu `service_instance_id`; o 404
  sem `http_route`; `boto_operation_duration_seconds` por operation; os
  buckets da convenção.
- Os buckets entram por view (o SDK 0.22 ignora o `advice`).
- A falha intermitente dos testes de integração (span sem a rota) era o
  `rake test` sem `bundle exec` carregando a `boto-rb` 0.23 instalada no
  sistema. Todo `test_helper.rb` passou a fazer `require "bundler/setup"`.
  No caminho, um teste do Scalar que falhava conforme a ordem (faltava
  `require "json"`) foi corrigido.

## Fora de escopo

Exportador Prometheus próprio, views configuráveis pelo usuário, métricas de
banco ou de runtime (GC, memória).

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`):
`cd gems/boto-rb-telemetry && rtk bypass bundle exec rake test`

### 1. Dependências e meter provider

- **Arquivos:** `gems/boto-rb-telemetry/boto-rb-telemetry.gemspec`
  (`opentelemetry-metrics-api ~> 0.10`, `opentelemetry-metrics-sdk ~> 0.22`,
  `opentelemetry-exporter-otlp-metrics ~> 0.15`), `Gemfile.lock` da raiz e de
  `benchmarks/`, `lib/boto/telemetry.rb` (requires),
  `lib/boto/telemetry/sdk.rb` (configura e desliga o meter provider junto com
  o tracer provider, uma vez por pid), `lib/boto/telemetry/otlp.rb`
  (exportador de métricas com `/v1/metrics` e o `PeriodicMetricReader` com
  `OTEL_METRIC_EXPORT_INTERVAL`), o recurso com `service.instance.id`
  (`<host>-<pid>`), testes.
- **Primeiro passo:** `bundle install` e confirmar que as três gems carregam
  no Ruby 4.0; se não, parar e reportar.
- **Testes:** com endpoint e `metrics: true`, o meter provider global é o do
  SDK com o reader periódico; `metrics: false` ou sem endpoint, não; o
  último `stop` faz `shutdown` do meter provider; `service.instance.id`
  muda com o pid.
- **Depende de:** nada.

### 2. Instrumentos e registro

- **Arquivos:** `lib/boto/telemetry/request_metrics.rb` (cria os
  instrumentos uma vez; `start(env)`/`finish(env, status, duration)`),
  `lib/boto/plugins/telemetry.rb` (opção `metrics:`; soma e subtrai o
  `active_requests`, grava a duração), `lib/boto/telemetry/operation_tracing.rb`
  (`boto.operation.duration`), testes com o exportador em memória de
  métricas do SDK.
- **Testes:** atributos de `http.server.request.duration` (rota declarada,
  status, `boto.project`; 404 sem `http.route`; 500 com `error.type`);
  buckets da convenção; `active_requests` sobe e volta a zero (inclusive
  quando o app levanta); `boto.operation.duration` com o resultado;
  `metrics: false` não registra; sem query, path ou headers nos atributos.
- **Depende de:** 1.

### 3. Benchmark, docs e E2E

- **Arquivos:** `benchmarks/apps/boto/hello_telemetry.ru` (SDK configurado
  com exportadores que descartam, para medir span e métricas sem rede),
  `benchmarks/README.md`, `gems/boto-rb-telemetry/README.md`, `README.md`,
  `CHANGELOG.md`.
- **E2E:** OpenTelemetry Collector em Docker com receiver OTLP e exporter
  Prometheus; `boto run --processes 2` em production com
  `OTEL_METRIC_EXPORT_INTERVAL=5000`; requests; as séries
  `http_server_request_duration_seconds` por rota, com um
  `service_instance_id` por worker, no `/metrics` do Collector.
- **Depende de:** 2.

## Ordem

1 → 2 → 3, suíte completa, benchmark (antes e depois do custo do plugin),
`sync-claude-context`.
