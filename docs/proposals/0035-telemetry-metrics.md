# 0035: métricas no `:telemetry`

Status: **implementada**

## Problema

O `:telemetry` (proposta 0033) entrega traces e log por request, mas não
métricas. Sem elas, não há painel nem alerta direto de latência, volume e
taxa de erro por rota; depender do backend calcular métricas a partir dos
spans não funciona com amostragem (`OTEL_TRACES_SAMPLER`) nem em backends que
não fazem isso.

## API pública

Nada novo para ligar: com `plugin.use :telemetry` e
`OTEL_EXPORTER_OTLP_ENDPOINT`, as métricas são exportadas junto com os
traces.

```ruby
# config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry                  # traces, log e métricas
  # plugin.use :telemetry, metrics: false   # só traces e log
end
```

Métricas, nos nomes da convenção semântica HTTP do OpenTelemetry:

| Métrica | Tipo | Atributos |
|---|---|---|
| `http.server.request.duration` (s) | histograma | `http.request.method`, `http.route`, `http.response.status_code`, `error.type` (no 5xx), `boto.project` |
| `http.server.active_requests` | up-down counter | `http.request.method`, `boto.project` |
| `boto.operation.duration` (s) | histograma | `boto.operation`, `boto.operation.result`, `boto.project` |

- `http.route` é a rota declarada (`/users/:id`), nunca o caminho; 404 sai
  sem `http.route`. Assim a cardinalidade fica limitada ao número de rotas.
- Os limites dos buckets do histograma de duração são os da convenção
  (0,005 s a 10 s). Ficam numa view do SDK, porque o SDK 0.22 ainda ignora
  o `advice` do instrumento (revisto na implementação).
- Exportação OTLP a cada 60 s (`OTEL_METRIC_EXPORT_INTERVAL`, em ms), para
  `OTEL_EXPORTER_OTLP_ENDPOINT` + `/v1/metrics`, com os mesmos
  `OTEL_EXPORTER_OTLP_HEADERS`. O `stop` (drain) exporta o que falta.
- Com `--processes N`, cada worker exporta as suas séries com
  `service.instance.id` próprio (host e pid), para o backend somar em vez de
  sobrescrever.
- Prometheus: pelo OpenTelemetry Collector (recebe OTLP, expõe para o
  scrape). Não há exportador Prometheus oficial para Ruby hoje.

Opção nova: `metrics:` (padrão `true`).

## Estrutura

`boto-rb-telemetry`:

- Dependências novas:
  - `opentelemetry-metrics-api ~> 0.10`: a interface dos instrumentos
    (`create_histogram`, `add`, `record`), no-op enquanto o SDK não é
    configurado. O código que registra as métricas (`request_metrics.rb`,
    `operation_tracing.rb`) usa só ela; fica explícita no gemspec, em vez de
    vir só como dependência do SDK.
  - `opentelemetry-metrics-sdk ~> 0.22`: a implementação (agregação em
    memória, `PeriodicMetricReader`, recurso), configurada só no `start` do
    plugin, com endpoint e `metrics: true`.
  - `opentelemetry-exporter-otlp-metrics ~> 0.15`: o envio por OTLP.
- `lib/boto/telemetry/sdk.rb`: além do tracer provider, configura o meter
  provider (com o `PeriodicMetricReader` e o exportador OTLP de métricas) na
  mesma regra de uma vez por processo, e faz o `shutdown` dele no último
  `stop`.
- `lib/boto/telemetry/request_metrics.rb`: cria os instrumentos uma vez (no
  `start`) e registra cada request (puro, testável com o exportador em
  memória do SDK).
- `lib/boto/telemetry/operation_tracing.rb`: registra também o
  `boto.operation.duration`.
- `lib/boto/plugins/telemetry.rb`: opção `metrics:`; no `call`, soma e
  subtrai o `active_requests` e grava a duração depois da resposta.

## Fase do roadmap

Fase 2 (completa a telemetria da 0033).

## Performance

- Sem endpoint (ou `metrics: false`): instrumentos no-op da API, custo
  mínimo.
- Com endpoint: por request, dois `add` no up-down counter e um `record` no
  histograma (o SDK agrega em memória, com lock); a exportação roda na
  thread do `PeriodicMetricReader`, fora do caminho do request.
- Benchmark: o cenário `hello_telemetry` passa a configurar o SDK com um
  exportador que descarta (mede o custo real de span + métricas sem rede).

## Segurança

- Nenhum valor do request vira atributo de métrica além de método, rota,
  status e o nome da classe do erro (`error.type`); nada de query, path com
  ids ou headers.

## Compatibilidade

- Minor (entra na 0.26.0, junto com a telemetria, que ainda não foi
  publicada). `metrics: false` desliga.
- **Risco:** a API (0.10) e o SDK (0.22) de métricas do OpenTelemetry em
  Ruby estão em 0.x e podem mudar entre versões menores; as dependências
  ficam travadas (`~> 0.10`, `~> 0.22`, `~> 0.15`) e cada atualização passa
  pelos testes da gem. As três precisam carregar no Ruby 4.0 (conferido no
  primeiro passo da implementação).
- CHANGELOG: Added (métricas do `:telemetry`, opção `metrics:`).

## Testes planejados

- Com o exportador em memória de métricas do SDK:
  - um request gera `http.server.request.duration` com os atributos certos
    (rota declarada, status, `boto.project`); 404 sem `http.route`; 500 com
    `error.type`;
  - `http.server.active_requests` sobe durante o request e volta a zero;
  - operation gera `boto.operation.duration` com o resultado;
  - `metrics: false` não registra nada; sem endpoint, nenhum meter provider
    do SDK é configurado.
- `Sdk`: configura e desliga o meter provider uma vez por pid.
- `service.instance.id` diferente em processos diferentes.
- E2E: OpenTelemetry Collector (ou Jaeger + Prometheus pelo Collector) em
  Docker, `boto run --processes 2`, requests, e as séries por rota visíveis
  no destino.

## Alternativas descartadas

- **Métricas só a partir dos spans, no backend:** quebra com amostragem e
  depende do backend.
- **Exportador Prometheus próprio (`/metrics` no app):** não há exportador
  oficial em Ruby, e um endpoint de scrape por worker de fork exigiria
  agregação entre processos; o Collector já resolve.
- **`metrics: false` por padrão:** o pedido é ter métricas junto com a
  telemetria; quem não quiser desliga.
- **Gem separada (`boto-rb-metrics`):** dividiria a configuração do mesmo
  SDK em dois plugins.
