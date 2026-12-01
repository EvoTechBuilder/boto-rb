# Plano: spans de plugin, chamadas HTTP entre serviços e N+1

Status: concluído

Proposta aprovada: [0037](../proposals/0037-monitor-plugins-http-n-plus-one.md).
Base: o monitor da [0036](../proposals/0036-boto-monitor.md) e o formato do
lote no [plano dela](2026-11-30-boto-monitor.md#formato-do-lote-contrato-entre-as-tasks).

## Objetivo

O trace ganha os spans dos plugins e das chamadas HTTP de saída, com o
`traceparent` ligando os traces dos serviços. O agente detecta N+1 em todo
request, e o painel mostra os três.

## Fora de escopo

- Alertas (v2).
- Clientes HTTP além de `Net::HTTP` e `Async::HTTP::Client`.
- Exportação para ferramentas externas.

## Acréscimos ao formato do lote (contrato entre as tasks)

O lote continua na `"version": 1`; tudo abaixo é opcional para o gateway, que
aceita um lote da 0.27 sem esses campos.

```json
{
  "traces": [
    { "trace_id": "4bf9...", "parent_id": "00f0...", "reason": "parent",
      "spans": [
        { "kind": "plugin", "name": ":auth", "start": 0.001, "duration": 0.004 },
        { "kind": "http", "name": "GET catalogo:3000/products/:id 200", "start": 0.02, "duration": 0.031,
          "id": "b7ad6b7169203331" }
      ] }
  ],
  "n_plus_ones": [
    { "fingerprint": "GET /orders|SELECT * FROM products WHERE id = ?", "verb": "GET", "route": "/orders",
      "sql": "SELECT * FROM products WHERE id = ?", "count": 12, "max_repeats": 40,
      "first_at": "...", "last_at": "...", "trace_id": "4bf9..." }
  ]
}
```

- **`reason`:** ganha `parent` (o `traceparent` de entrada veio com o flag
  `sampled`) e `n_plus_one`.
- **`id` do span:** 16 hex, só nos spans `http`. É o `parent_id` do trace do
  serviço chamado.
- **`n_plus_ones`:** um grupo por rota e consulta normalizada.
  - `count` é quantos requests do lote tiveram o N+1;
  - `max_repeats` é o maior número de repetições num request;
  - no máximo 50 grupos por lote, como os erros.

## Tasks

### 1. `wrap_plugin` no core

- **Arquivos:**
  - `gems/boto-rb/lib/boto/plugin/stack.rb`: `build(plugins, inner,
    on_error:, wrapper: nil)`. Com `wrapper`, cada plugin roda por
    `wrapper.wrap_plugin(plugin, app)`, que devolve um callable `(env)`.
  - `gems/boto-rb/lib/boto/http/app.rb`: no boot, acha o primeiro plugin que
    responde a `wrap_plugin` e passa nas duas chamadas de `Stack.build`
    (global e de endpoint).
  - Testes: `test/boto/plugin/stack_test.rb` e um teste de App.
- **Testes:**
  - com `wrapper`, cada plugin passa por ele, na ordem;
  - sem `wrapper`, a cadeia é a de hoje, sem alocação extra por request;
  - vale nas cadeias global e de endpoint (`skip` continua valendo);
  - o erro de um plugin embrulhado continua na `ErrorBoundary`.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 2. Spans HTTP, `traceparent` e o motivo `parent`

- **Arquivos** em `gems/boto-rb-telemetry/lib/boto/telemetry/`:
  - `span.rb`: campo `id` opcional (default nil; o `to_h` só o inclui
    quando há);
  - `trace.rb`: `add_span(kind, name, started, finished, id: nil)`;
  - `trace_context.rb`: `parse` devolve também o flag `sampled`, e
    `format(trace_id, span_id, sampled)` monta o header;
  - `sampler.rb`: `keep?` recebe `parent_sampled:` e devolve `parent`;
  - `agent.rb`: `new_trace` guarda o flag; `start_trace` passa a criar o trace
    quando o pai veio `sampled`;
  - `http_name.rb` (novo): `GET host:porta/caminho status`, sem query e sem
    credenciais, com segmento numérico ou UUID trocado por `:id`;
  - `http_spans.rb` (novo): `prepend` em `Net::HTTP#request` e, com
    `defined?(Async::HTTP::Client)`, em `Async::HTTP::Client#call`. Sem trace
    no request, chama o original. Com trace, grava o span `http` com `id` e,
    se o host passa no `propagate:`, põe o `traceparent` com esse `id`.
  - `options.rb` e `lib/boto/plugins/telemetry.rb`: as opções `http:` e
    `propagate:`. O `install` do `prepend` é idempotente, e o agente o
    liga no `start` quando `http: true`.
  - Testes: `http_name_test.rb`, `http_spans_test.rb`, `trace_context_test.rb`,
    `sampler_test.rb`, `agent_test.rb` e `telemetry_test.rb`.
- **Testes:**
  - nome normalizado (ids, UUID, query e `user:senha@` fora);
  - o header sai com o `id` do span;
  - sem trace, nada (nem header nem span);
  - `propagate: :none` e lista de hosts;
  - o `Sender` do agente não é rastreado;
  - `traceparent` de entrada com `-01` guarda o trace com motivo `parent`, e
    com `-00` segue a amostra;
  - `Net::HTTP` contra um servidor Falcon local dentro de `Sync`;
  - `Async::HTTP` só se a gem estiver no bundle (`skip` sem ela).
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`.

### 3. Spans de plugin

- **Arquivos:**
  - `gems/boto-rb-telemetry/lib/boto/telemetry/plugin_spans.rb` (novo):
    `wrap(plugin, app)` devolve um callable.
    - Sem `Current.trace`, chama `plugin.call(env, app)` direto.
    - Com trace, mede o tempo próprio: o total menos o tempo dentro do `app`
      repassado, medido por um callable que embrulha o `app`. Grava o span
      `plugin` com o nome `:<plugin_name>`, mesmo quando o plugin levanta
      erro.
  - `lib/boto/plugins/telemetry.rb`: `wrap_plugin(plugin, app)` delega ao
    `PluginSpans`. Ele não embrulha a si mesmo.
  - Testes: `plugin_spans_test.rb` e o teste de App real em `telemetry_test.rb`
    (`:auth` e um plugin global depois do `:telemetry` aparecem no trace; o
    `:health`, antes dele, não).
- **Testes:**
  - o tempo próprio desconta a cadeia interna;
  - sem trace, nenhuma alocação por request (`GC.stat` como no
    `collector_test`);
  - o plugin que levanta erro ganha o span e o erro sobe.
- **Depende de:** 1 e 2 (os dois mexem em `plugins/telemetry.rb`; rode depois
  da 2).
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`.

### 4. N+1 no agente

- **Arquivos** em `gems/boto-rb-telemetry/lib/boto/telemetry/`:
  - `query_counter.rb` (novo): conta a consulta normalizada por request.
    - O hash é criado na primeira consulta, guardado no storage da fiber do
      request (`Current`).
    - `Agent#request` marca o início, para o `SqlSpans` saber que há um
      request mesmo sem trace, e lê o contador no fim.
  - `sql_spans.rb`: além do span (com trace), incrementa o contador (sempre
    que há request).
  - `n_plus_ones.rb` (novo): agrupa por rota e consulta, com o limite de 50 e
    um Mutex, como o `Errors`.
  - `agent.rb`:
    - no `finish`, a consulta com contagem ≥ `n_plus_one:` registra o grupo;
    - o trace é guardado com o motivo `n_plus_one`;
    - sem trace amostrado, o trace de exemplo leva só o span do request;
    - o SQL do grupo traz a consulta.
  - `batch.rb`: o campo `n_plus_ones`.
  - `options.rb` e `plugins/telemetry.rb`: a opção `n_plus_one:` (Integer ≥ 2
    ou `false`).
  - Testes: `query_counter_test.rb`, `n_plus_ones_test.rb`, `agent_test.rb`,
    `batch_test.rb` e `telemetry_test.rb`.
- **Testes:**
  - acima do limite vira grupo e guarda o trace;
  - abaixo do limite, nada;
  - valores diferentes contam juntos;
  - `n_plus_one: false` não conta;
  - request sem SQL não aloca;
  - limite de 50 grupos.
- **Depende de:** 2 e 3 (mesmos arquivos: `agent.rb`, `options.rb`,
  `plugins/telemetry.rb`).
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`.

### 5. Gateway: lote, stores, consultas e API

- **Arquivos** em `gems/boto-rb-gateway/`:
  - `lib/boto/gateway/monitor/batch_schema.rb` (+ `batch_schema/`): `id` nos
    spans, os motivos novos, `n_plus_ones` (opcional, default `[]`), com os
    mesmos limites de tamanho dos erros.
  - `db/migrations/20261201000006_create_boto_monitor_n_plus_ones.rb`: tabela
    única por `(service, fingerprint)`.
  - `monitor/memory_store.rb`, `monitor/sql_store.rb` e
    `sql_store/n_plus_one_writer.rb` (novo): soma `count`, guarda o maior
    `max_repeats`, mantém o `first_at` e atualiza `last_at` e `trace_id`. No
    SQL, segue o padrão do `ErrorWriter` (`for_update` e `insert_conflict`).
  - `monitor/store.rb`: `n_plus_ones(service)` e
    `traces_by_id(trace_id)` (todos os serviços).
  - `monitor/retention.rb`: a tabela nova entra na limpeza.
  - `monitor/queries.rb`:
    - `n_plus_ones(service)`;
    - o campo `n_plus_one: true` nas rotas que tiveram N+1 no período;
    - `trace` com `children`: os traces de outros serviços com o mesmo
      `trace_id`, cujo `parent_id` é o `id` de um span `http`; recursivo,
      com no máximo 5 níveis.
  - `monitor/api.rb`: `GET /services/:s/n_plus_ones.json`.
  - Testes:
    - `store_examples.rb` e `queries_examples.rb` (rodam nos dois stores e no
      Postgres);
    - `batch_schema_test.rb`, `api_test.rb` e `retention_test.rb`;
    - lote da 0.27, sem os campos novos, continua aceito.
- **Depende de:** nada (só o contrato acima).
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test` e, com o
  Postgres em Docker, `BOTO_MONITOR_TEST_POSTGRES_URL=... bundle exec rake test`.

### 6. Painel

- **Arquivos:**
  - `gems/boto-rb-gateway/lib/boto/gateway/assets/monitor.js` e `panel.css`;
  - `panel.html.erb`, se precisar de casca nova;
  - os elementos do [design da 0036](../design/gateway-monitor.html): o selo
    "N+1" na tabela de rotas e a subaba N+1 ao lado de Erros (rota, consulta,
    vezes, máximo de repetições, última vez, link para o trace);
  - no waterfall do trace: os spans `plugin` e `http` com cores próprias, e
    os `children` aninhados sob o span `http`, com o nome do serviço;
  - tudo por `textContent`, nunca `innerHTML` com dados;
  - testes em `test/boto/gateway/panel_test.rb` (assets servidos, JSON novo
    pelo painel).
- **Testes:** os de rota e asset. A verificação visual fica com o
  coordenador, no navegador.
- **Depende de:** 5.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 7. Benchmark, docs, CHANGELOG e E2E

- **Arquivos:**
  - `benchmarks/apps/boto/hello_telemetry_plugins.ru` (novo), com dois plugins
    depois do `:telemetry`;
  - `README.md` e `gems/boto-rb-telemetry/README.md` (em inglês);
  - `gems/boto-rb-gateway/README.md` (em inglês) e `CHANGELOG.md` (Unreleased,
    em inglês).
- **Benchmark (skill `benchmark`):**
  - `hello_telemetry` continua a no máximo 10% do `hello`;
  - o cenário novo mede o custo dos spans de plugin sem trace.
- **E2E:**
  - `pedidos` chama `catalogo` por `Net::HTTP`, os dois com `--processes 2`,
    e um endpoint com N+1;
  - o painel mostra o trace ligado, os spans de plugin e o N+1 (aba e selo);
  - o gateway com SQLite e com Postgres.
- **Depende de:** 1 a 6.

## Ordem

- 1, 2 e 5 em paralelo (gems diferentes).
- Depois 3, depois 4 (mesmos arquivos do agente).
- 6 depois de 5.
- Por fim 7.

A 0038 ([plano](2026-12-01-project-folders.md)) mexe em `boto-rb` e
`boto-rb-cli`. A task 1 deste plano toca `boto-rb/lib/boto/plugin/stack.rb` e
`http/app.rb`, que a 0038 não toca. Os dois planos podem correr juntos.
