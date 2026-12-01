# Plano: monitoramento próprio do Boto

Status: concluído

Proposta aprovada: [0036](../proposals/0036-boto-monitor.md). Design:
[gateway-monitor.html](../design/gateway-monitor.html).

## Objetivo

O `:telemetry` vira um agente próprio (sem OpenTelemetry nem protobuf) que
coleta métricas, erros, runtime e traces e entrega ao gateway; o gateway
guarda (memória no dev, SQLite ou Postgres em produção) e mostra tudo na aba
Monitor do `/_boto`, em development e em produção.

## Fora de escopo

Spans de plugin, chamadas HTTP entre serviços (o `traceparent` na saída) e
detecção de N+1 (próxima proposta); alertas (v2, depois da 1.0); exportação
para ferramentas externas (sem data, só se for pedida).

## Formato do lote (contrato entre as tasks)

Um lote é um JSON (com gzip no HTTP). As durações vão em segundos (Float);
`buckets` são contagens por faixa, com as faixas
`[0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1, 2.5, 5, 7.5, 10]`
mais a última (acima de 10 s), ou seja, 15 posições.

```json
{
  "version": 1,
  "service": "pedidos",
  "instance": "pedidos-7c9f-1",
  "process": 4211,
  "boto": "0.27.0",
  "started_at": "2026-12-01T12:00:00Z",
  "from": "2026-12-01T14:00:00Z",
  "to": "2026-12-01T14:00:10Z",
  "routes": [
    { "verb": "GET", "route": "/orders/:id", "status": 200, "count": 120, "sum": 1.82, "buckets": [10, 40, 50, 15, 3, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0] }
  ],
  "operations": [
    { "name": "Pedidos::Orders::Create", "result": "success", "count": 30, "sum": 2.1, "buckets": [...] }
  ],
  "in_flight": 3,
  "errors": [
    { "fingerprint": "Sequel::DatabaseConnectionError@operations/orders/create.rb:18", "class": "Sequel::DatabaseConnectionError",
      "message": "...", "location": "operations/orders/create.rb:18", "verb": "POST", "route": "/orders",
      "count": 4, "first_at": "...", "last_at": "...", "backtrace": ["..."], "trace_id": "4bf9..." }
  ],
  "traces": [
    { "trace_id": "4bf9...", "parent_id": "00f0...", "verb": "POST", "route": "/orders", "path": "/orders", "status": 201,
      "started_at": "...", "duration": 0.612, "reason": "slow",
      "spans": [ { "kind": "plugin", "name": ":auth", "start": 0.001, "duration": 0.004 },
                 { "kind": "operation", "name": "Pedidos::Orders::Create", "start": 0.012, "duration": 0.59 },
                 { "kind": "sql", "name": "SELECT * FROM products WHERE id = ?", "start": 0.03, "duration": 0.014 } ] }
  ],
  "runtime": {
    "cpu": 6.8, "memory": 431000000, "memory_limit": 1073741824, "cpu_limit": 1.0,
    "memory_source": "cgroup", "gc_count": 41, "pool": { "size": 20, "in_use": 8 }, "dropped": 0
  }
}
```

`routes` e `operations` trazem só o que mudou desde o lote anterior (deltas).
`cpu` é o tempo de CPU do processo no intervalo, em segundos. Sem rota casada,
`route` é `null` (404 e 405). O `reason` do trace é `sample`, `error`, `slow`
ou `all` (development).

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`):
`cd gems/<gem> && rtk bypass bundle exec rake test`

### Agente (`boto-rb-telemetry`)

#### 1. Séries e histograma

- **Arquivos:** `lib/boto/telemetry/histogram.rb` (faixas fixas, `record`,
  `count`, `sum`, `buckets`, `reset`), `lib/boto/telemetry/collector.rb`
  (séries pré-alocadas por verbo, rota e status, uma série para "sem rota",
  séries por operation e resultado, `in_flight`, e `drain` que devolve os
  deltas e zera), testes.
- **Regras:** nada de hash novo por request: as séries são criadas no boot (a
  partir das rotas) e, para status ou operation novos, na primeira vez;
  métodos fora da lista viram `_OTHER`.
- **Testes:** somas e faixas, limites das faixas, `drain` devolve só o que
  mudou, série de "sem rota", operation nova, alocação por `record` igual a
  zero (`GC.stat(:total_allocated_objects)` em mil chamadas).
- **Depende de:** nada.

#### 2. Traces, contexto e erros

- **Arquivos:** `lib/boto/telemetry/trace.rb` e `span.rb` (objetos simples),
  `lib/boto/telemetry/sampler.rb` (`sample:`, `slow:`, erro, development),
  `lib/boto/telemetry/trace_context.rb` (lê e valida o `traceparent` W3C,
  gera ids), `lib/boto/telemetry/sql.rb` (normaliza SQL: strings, números,
  listas e `IN (...)` viram `?`), `lib/boto/telemetry/errors.rb` (agrupa por
  classe e primeira linha do backtrace dentro da pasta do projeto, com teto
  de grupos por lote), testes.
- **Testes:** cada regra do sampler; `traceparent` válido, inválido e
  ausente; SQL com aspas escapadas, números negativos, `IN` com vários
  valores; agrupamento e teto de erros.
- **Depende de:** nada.

#### 3. Runtime

- **Arquivos:** `lib/boto/telemetry/runtime.rb` (CPU por
  `Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)` entre leituras;
  memória do cgroup v2 `memory.current` e limites `memory.max` e `cpu.max`
  com a raiz injetável; sem cgroup, `/proc/self/statm` e, sem `/proc`, o
  `ps` por um executor injetável; GC; pool do banco por um bloco
  injetável), testes com diretórios falsos.
- **Testes:** cgroup com e sem limite (`max`), sem cgroup, sem `/proc`, CPU
  entre duas leituras, `memory_source`.
- **Depende de:** nada.

#### 4. Lote, envio e entrega no processo

- **Arquivos:** `lib/boto/telemetry/batch.rb` (monta o JSON do formato acima
  a partir do collector, traces, erros e runtime; tetos de traces e erros;
  conta o que descartou), `lib/boto/telemetry/sender.rb` (thread por worker,
  intervalo, gzip, `Authorization: Bearer`, timeout curto, descarta em falha
  ou 429/503, último envio no `stop`; cliente HTTP injetável),
  `lib/boto/telemetry/in_process.rb` (registro global do monitor em
  development: o gateway se registra, o agente entrega o lote sem
  serializar), testes.
- **Testes:** formato do lote (chaves e tipos), tetos, gzip e header,
  descarte e contagem em falha, último envio no `stop`, entrega no processo.
- **Depende de:** 1, 2 e 3.

#### 5. Gancho de SQL na `boto-rb-data`

- **Arquivos:** `gems/boto-rb-data/lib/boto/database/query_hook.rb`
  (`subscribe`/`unsubscribe`, e uma extensão do Sequel que avisa cada consulta
  com SQL e duração; sem inscrito, retorna antes de medir), ligada no `start`
  do `:database`, testes com SQLite em memória.
- **Testes:** inscrito recebe SQL e duração; sem inscrito, nada; erro no
  inscrito não quebra a consulta.
- **Depende de:** nada.

#### 6. Plugin reescrito

- **Arquivos:** `lib/boto/plugins/telemetry.rb` (opções `filter:`, `log:`,
  `sample:`, `slow:`; `attach(app)` lê as rotas de `app.endpoints` e
  `app.route_for`; `start` monta o collector e escolhe a entrega: no
  processo em development com gateway, HTTP com `BOTO_MONITOR_URL`, ou nada;
  `call` registra a série, monta o trace quando o sampler pede, com spans de
  plugin e SQL pelo gancho da task 5), `operation_tracing.rb` adaptado,
  `request_log.rb` e `filter.rb` mantidos; saem `sdk.rb`, `otlp.rb`,
  `aggregations.rb`, `instrumentation.rb`, `instance.rb`, `request_span.rb`,
  `request_metrics.rb` e as dependências `opentelemetry-*` do gemspec;
  `Gemfile.lock` da raiz e de `benchmarks/` (mantendo a plataforma `ruby`);
  `benchmarks/apps/boto/hello_telemetry.ru` (o agente coletando, sem
  enviar); testes.
- **Regras:** `instrument:` e `metrics:` falham no boot com a mensagem de
  migração; sem entrega configurada e sem log, o request passa direto.
- **Testes:** série certa por request (inclusive 404 e 500), trace com spans
  de operation e SQL, `traceparent` de entrada, erro agrupado, opções
  antigas falhando, caminho direto, integração com um `Boto::App` real.
- **Benchmark:** `hello_telemetry` no máximo 10% abaixo do `hello`.
- **Depende de:** 4 e 5.

### Monitor (`boto-rb-gateway`)

#### 7. Store em memória e ingest

- **Arquivos:** `lib/boto/gateway/monitor/batch_schema.rb` (valida o lote do
  formato acima), `store.rb` (interface: `ingest(batch)`, consultas da task
  9), `memory_store.rb` (última hora de séries por minuto, últimos traces e
  erros, com tetos), `ingest.rb` (app Rack de `POST /_boto/ingest`: token por
  `Rack::Utils.secure_compare`, tamanho máximo com 413, gzip, JSON inválido
  com 400, 429 quando a fila do store está cheia), testes.
- **Testes:** cada resposta do ingest; o store em memória agrega por minuto,
  instância e serviço, e respeita os tetos.
- **Depende de:** nada (usa o formato deste plano).

#### 8. Store SQL, tabelas e retenção

- **Arquivos:** `db/migrations/` da gem (tabelas `boto_monitor_instances`,
  `boto_monitor_series` (por minuto), `boto_monitor_errors`,
  `boto_monitor_traces`, `boto_monitor_runtime`), `monitor/schema.rb` (aplica
  as migrations da gem pelo `Boto::Database` migrator, sob advisory lock no
  Postgres), `monitor/sql_store.rb` (mesma interface da memória),
  `monitor/retention.rb` (apaga o que passou do prazo, de hora em hora numa
  thread), testes com SQLite (e Postgres quando `DATABASE_URL` de teste
  existir).
- **Testes:** os mesmos testes do store em memória rodando contra o SQL
  (teste compartilhado), tabelas aplicadas sozinhas e idempotentes,
  retenção.
- **Depende de:** 7.

#### 9. Consultas do painel

- **Arquivos:** `monitor/queries.rb` (resumo da solution, tabela de
  serviços, rotas de um serviço, séries para os gráficos, erros, traces,
  runtime por instância; percentis a partir das faixas; soma entre
  instâncias; instância sem lote há 2 minutos sai), `monitor/api.rb`
  (`GET /_boto/monitor/...json`), testes nos dois stores.
- **Testes:** percentis conhecidos a partir de faixas, soma de instâncias,
  período (15 min a 7 dias), instância expirada.
- **Depende de:** 8.

#### 10. Gateway em produção, template e CLI

- **Arquivos:** `lib/boto/plugins/gateway.rb` (produção sem montar
  serviços; `retention:`; boot falha sem `:auth` no projeto e sem
  `BOTO_MONITOR_TOKEN`; em development registra o store em memória no
  `InProcess`; escolhe o store pelo ambiente e pelo `:database`), template
  `gateway` (`config/database.yml` com `db/monitor.sqlite3`, `Dockerfile` e o
  `:auth` do painel comentado no `production/plugins.rb`),
  `gems/boto-rb-cli`: aviso de "sem gateway" no `boto run` em development e
  aviso no `boto check` de `:telemetry` sem `BOTO_MONITOR_URL` em produção;
  testes.
- **Testes:** boot em produção com e sem `:auth` e token, nada montado em
  produção, store escolhido, template gerado sobe nos três ambientes.
- **Depende de:** 7.

#### 11. Painel

- **Arquivos:** `panel.html.erb` (abas Serviços e Monitor, "gateway" sem o
  nome, a faixa de origem dos dados), `assets/panel.css` (estilos do
  design), `assets/monitor.js` (busca os JSON da task 9, desenha tabelas e
  gráficos com o uso atual, eixos, linha do minuto e tooltip, como no
  design), `panel.rb` (serve o JS), testes do HTML e das rotas de assets.
- **Testes:** abas renderizadas, assets servidos com cache, a página sem
  dados (estado vazio), painel protegido em produção.
- **Depende de:** 9.

#### 12. Docs, CHANGELOG e E2E

- **Arquivos:** `README.md` (telemetria e gateway), `gems/boto-rb-telemetry/README.md`
  (o agente, o formato do lote, a migração da 0.26),
  `gems/boto-rb-gateway/README.md` (o monitor em produção), `CHANGELOG.md`.
- **E2E:** solution com gateway e dois serviços; `boto deploy` de cada um com
  `--processes 2`; o gateway em produção com SQLite e depois com Postgres em
  Docker; requests, um erro e uma consulta lenta; o painel mostrando os
  serviços, as instâncias, o erro e o trace com SQL; development com o painel
  no mesmo processo.
- **Depende de:** 6, 10 e 11.

## Ordem

- Em paralelo: 1, 2, 3, 5 e 7.
- Depois: 4 (de 1 a 3) e 8 (de 7); 6 (de 4 e 5); 9 (de 8) e 10 (de 7);
  11 (de 9).
- Por último: 12, suíte completa, benchmark e `sync-claude-context`.
