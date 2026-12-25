---
title: Telemetry and monitor
parent: Guide
lang: en
permalink: /guide/telemetry/
nav_order: 15
---

# Telemetry and monitor

A monitoring agent of its own, without OpenTelemetry: metrics per route and per
operation (count, duration and status), grouped errors, traces of some
requests (with spans for plugins, operations, SQL queries and HTTP calls
to other services), N+1 detection (the same query repeated in the request),
runtime (CPU, memory, GC and the database pool) and one JSON log line per request
on `stdout`, with the masking of sensitive parameters. It comes in the gem
[`boto-rb-telemetry`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-telemetry):

```ruby
gem "boto-rb-telemetry"
```
{: data-file="apps/pedidos/Gemfile" }

The [clinic-api example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api) sends its requests, operations and N+1 queries to the management UI, which `boto run` serves on port 3900.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry              # monitor agent and JSON log
  # ... the other plugins
end
```
{: data-file="apps/pedidos/config/plugins.rb" }

The gem depends on `boto-rb` at the same version. Right after `:health`,
`/health` does not generate a log line or a trace.

The agent sends the batches to the management UI (the `boto-rb-management-ui` gem), which
stores the data and shows everything in the Monitor tab of the panel:

- **Development:** the agent hands the batches to the management UI in the same process,
  with no sending variable. The management UI runs beside `boto run`, on its own port
  (`BOTO_MANAGEMENT_PORT`, 3900 by default), and the data stays in memory, for the last hour.
- **Production:** the management UI is a service of its own. It receives the batches at
  `/ingest` and stores them in the database (SQLite by default, or Postgres), with
  configurable retention. The service sets `BOTO_MONITOR_URL` (the management UI's address)
  and `BOTO_MONITOR_TOKEN` (the token the management UI checks). Without `BOTO_MONITOR_URL`,
  the agent collects nothing in production.

The management UI's variables, its users and its retention are in
{{ '/guide/running/' | relative_url }}.

The log example below shows the line of a request with a trace; the `trace_id`
leads to the trace in the management UI:

```json
{"time":"2026-12-01T12:00:00.123Z","level":"info","project":"pedidos","method":"GET","route":"/users/:id","path":"/users/42","status":200,"duration_ms":12.4,"trace_id":"4bf92f3577b34da6a3ce929d0e0e4736","span_id":"00f067aa0ba902b7"}
```

The body and headers never go into the log or the traces, and the values of sensitive
query parameters come out as `[FILTERED]`.

Traces link the services: when a request to `pedidos` calls `catalogo` over
HTTP (`Net::HTTP`), the `traceparent` header carries the trace onward, and the management UI
shows the `catalogo` trace below the span of the call. The `propagate:` option chooses
which hosts get the header. The N+1 shows up in the service's N+1 tab and as a badge
on the routes.

The rest of this page details the options, the `BOTO_MONITOR_*` variables, the
batch format and the migration from 0.26. The monitor and the panel are described in the
[management UI README](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-management-ui).

## Options

- `filter:`: parameter names to mask in the query, in addition to the defaults (see
  [Masking](#masking)). Default: `[]`.
- `log:`: `false` turns off the JSON log line per request. Default: `true`.
- `sample:`: fraction of the requests that become traces, in addition to the ones with errors and the
  slow ones. Between `0` and `1`. Default: `0.05`.
- `slow:`: seconds. Requests that take this long or more always become traces.
  Default: `0.5`.
- `http:`: `true` records the outgoing HTTP calls as `http` spans and sends the
  `traceparent` header on them. `false` turns off both. Default: `true`.
- `propagate:`: where the `traceparent` header goes: `:all`, `:none` or an
  Array of hosts, such as `%w[catalogo]`. Only the host is compared, without the port.
  Default: `:all`.
- `n_plus_one:`: how many times the same instruction must repeat in a request
  to count as N+1. An Integer of 2 or more, or `false` to turn off the
  detection. Default: `5`.

```ruby
plugin.use :telemetry, filter: %w[cpf card_number], sample: 0.1, slow: 1,
                       n_plus_one: 10, propagate: %w[catalogo]
```

An unknown option makes the boot fail. The options from 0.26 (`instrument:`,
`metrics:`, `span_processor:` and `metric_reader:`) do too, with the migration
message (see [Migration from 0.26](#migration-from-026)).

## Environment variables

Read from the environment and from the project's `.env` files:

- `BOTO_MONITOR_URL`: the management UI's address in production, such as
  `http://management-ui:3000`. Without it, the agent sends nothing.
- `BOTO_MONITOR_TOKEN`: token for sending. Required when
  `BOTO_MONITOR_URL` is set (without it, the boot fails). The management UI refuses
  batches without the same token.
- `BOTO_MONITOR_INTERVAL`: seconds between batches. Default: `10`. Does not apply
  in development.

Where the batches go, per environment:

| Environment | Batch destination | What happens without a management UI |
|---|---|---|
| development | the management UI of the same process, without HTTP, without a token, every 2 s | the agent keeps collecting, but no batch is stored; `boto run` warns |
| production with `BOTO_MONITOR_URL` | HTTP to `<url>/ingest`, with `Authorization: Bearer` and gzip | not applicable |
| production without `BOTO_MONITOR_URL` | none | the agent does not collect; only the log, if on |

In production, without `BOTO_MONITOR_URL` and with `log: false`, the request goes straight through,
with no monitoring cost. `boto check` warns when a project uses
`:telemetry` and production does not set the URL.

## What is collected

| Data | How |
|---|---|
| Per route, verb and status: count, sum and duration histogram | counters pre-allocated at boot, one series per route |
| Requests in progress | a counter |
| Per operation and result (`success`, `failure` or `error`): count, sum and histogram | one series per class and result |
| Errors that became `500`, and the ones raised in the block of a stream or a WebSocket (without `trace_id`) | grouped by class and by the first line of the backtrace inside the project, with count, first and last time, message, route, backtrace and the `trace_id` of one occurrence |
| Traces | spans of request, operation and SQL query (see Traces below) |
| Runtime | process CPU, memory, container limits, GC count and database pool usage (see Runtime below) |

Requests without a route (404 and 405) go to a series with `route: null`. Unknown
verbs go to `_OTHER`, so no client creates new series by inventing verbs.

In a web project, each page has its own series (the verb and route of its `get`, with the `operationId`), and so does each action: `POST /_boto/web/<class>#<action>`, with the class without the project's namespace, in snake_case (`POST /_boto/web/components/buy_button#buy`). The `refresh`, `block` and `mount` of each view and component use the kind's name in place of the action. The labels are built at boot from the project's classes: a name the browser invents creates no series, and an invalid envelope counts under `POST /_boto/web`. See [Tests, security and checks]({{ '/gems/web/checks/' | relative_url }}).

The series are sums of integers and floats in a pre-allocated array. None of this
allocates a hash per request.

## Traces

A trace keeps the request and, inside it, spans of:

- **operation**: each `Boto::Operation.call`, with the class name;
- **sql**: each query of `boto-rb-data`, with the normalized SQL;
- **plugin**: each plugin that runs inside the request, with its own time (the
  time of the plugins it calls is subtracted). The endpoint plugins (`:auth`,
  `:rate_limit`) always generate one, because they run inside the request. The global ones
  only generate one when they are declared after `:telemetry`: the ones before run
  before the request has a trace;
- **http**: each outgoing call made with `Net::HTTP`, or with `Async::HTTP`
  when the `async-http` gem is loaded before the agent starts. The name is
  `GET host:port/path 200`. The query and the userinfo are left out, and numeric segments
  or UUIDs become `:id`.

Outgoing calls to a host allowed by `propagate:` send the `traceparent` header,
with the parent in the `http` span. When the called service is also a service in the
solution, its trace hangs under that span in the management UI. Its trace is also stored, with the
reason `parent`, when the caller sampled the request.

The SQL comes out without values: string and number literals become `?`, `IN (...)` becomes
`IN (?)`, and quoted identifiers stay as they are. The SQL is cut at 2000
characters.

A request becomes a trace when:

- it happens in development: reason `all`, always;
- it has an error (`500`): reason `error`;
- it takes longer than `slow:`: reason `slow`;
- the caller sent a `traceparent` with the sampling flag: reason `parent`;
- it wins the draw of `sample:`: reason `sample`;
- it has N+1: reason `n_plus_one`, unless the reason is one of the four above.
  An N+1 replaces only `sample` or no reason.

The agent reads the `traceparent` (W3C) header of the incoming request and continues the
caller's trace. An invalid `traceparent` is ignored. A trace keeps up to 200 spans;
the excess is discarded. A batch carries at most 100 traces; the excess is counted in
`runtime.dropped`.

A request that becomes a trace only because of an error, slowness or N+1, without having been
drawn by `sample:`, keeps only the request span, because the child spans were never
built.

## N+1

The agent counts each request's instructions by their format (the normalized SQL from
[Traces](#traces)). When the same format repeats `n_plus_one:` times or more in a request,
that is an N+1. The agent groups the N+1s by route and format and keeps, for each
group: how many requests had the case, the largest repetition seen in a request and the trace of
the last one.

The counted instructions are the `boto-rb-data` ones, so the project needs
`:database` for the detection to see any SQL. A request without SQL pays nothing:
the counter starts at the first instruction.

A batch carries at most 50 N+1 groups; the excess is discarded and counted in
`runtime.dropped`.

## Errors

The errors of a batch are grouped by class and by location (the first line of the
backtrace inside the project). Each group keeps the count, the first and the last
time, the message (up to 500 characters), up to 30 lines of backtrace, with paths
relative to the project, and the `trace_id` of one occurrence.

A batch carries at most 50 error groups; the excess is discarded and counted.

## Runtime

Read once per batch, never per request:

- `cpu`: seconds of process CPU since the previous batch;
- `memory` and `memory_source`: process memory. With cgroup, it comes from
  `memory.current` (`cgroup`); without it, from `/proc/self/statm` or `ps`
  (`process`). The cgroup takes priority because it counts the pages
  copied on fork only once;
- `memory_limit` and `cpu_limit`: container limits (`memory.max` and
  `cpu.max`), when they exist;
- `gc_count`: GC runs since the previous batch;
- `pool`: `size` and `in_use` of the database pool. `in_use` is `nil` with the fiber pool,
  which does not expose the count; without a registered database, `pool` is `nil`;
- `dropped`: traces, errors and N+1 groups that the batch discarded because of the
  limits.

## Sending

With `BOTO_MONITOR_URL`, one thread per process sends the batch every
`BOTO_MONITOR_INTERVAL`, with a 2 s timeout. It starts at the plugin's `start`,
after each worker's fork, and the request never waits for the network.

- A batch that fails (network error, timeout or a response outside 2xx, including 429
  and 503) is discarded, with no retry. The next batch carries new data.
- Each failure becomes a line on `stderr` with the reason, at most one per minute.
- The process's `stop` sends the last batch, waiting up to 5 s.

A sending failure does not reach the management UI in this version: the count stays in the process,
but it does not go into the batch nor is it sent to the management UI.

## Batch

The batch is JSON with gzip, sent by `POST` to `<url>/ingest`. The top-level keys are
`version`, `service` (the project folder's name), `instance`
(the process hostname), `process` (the pid), `boto`, `started_at`, `from`, `to`,
`routes`, `operations`, `in_flight`, `errors`, `n_plus_ones`, `traces` and
`runtime`. The durations come in seconds, as floats. The histograms have 15
buckets: from 5 ms to 10 s, plus one above 10 s. An `http` span carries an `id`, the
parent id sent in the `traceparent` header; the management UI uses this id to link the traces
of the services.

`routes` and `operations` only carry what changed since the previous batch. The full format
is in the
[monitor plan](https://github.com/EvoTechBuilder/boto-rb/blob/main/docs/plans/2026-11-30-boto-monitor.md).

With the `:jobs` plugin, the `jobs` key carries the queues, the running, waiting and
failed jobs and the batches, and the panel shows them in the Jobs tab of the service. With
`panel_actions` (on in development, off elsewhere), the reply of the ingest can ask the
project to retry or delete a failed job. See [Jobs]({{ '/guide/jobs/' | relative_url }}#the-jobs-tab).

## Log

One JSON line per request, on `stdout` (the example is at the top of this page):

- `time`: UTC, with milliseconds.
- `level`: `info`, and `error` when the status is `500` or more.
- `route` is `null` without a matched route. `query` appears only when there is a query string,
  already masked.
- `trace_id` and `span_id` appear only when the request has a trace.

## Masking

The values of query string parameters whose name contains one of these terms
become `[FILTERED]`, in the log and in the traces:

`password`, `passwd`, `secret`, `token`, `authorization`, `api_key`, `apikey`,
`cookie`, `session`.

The comparison ignores case and treats `-` as `_`, and the name is decoded before
comparing. That is why `user_password` and `X-Api-Key` are masked. The names from
`filter:` are added to these. The parameter name stays in the log; only the value goes.

## Migration from 0.26

0.27 replaces OpenTelemetry with the agent built into Boto. What changes in a project:

- `instrument:`, `metrics:`, `span_processor:` and `metric_reader:` no longer
  exist. With them, the boot fails and says what changed. Remove the options:

  ```ruby
  # 0.26
  plugin.use :telemetry, instrument: %i[pg], metrics: false, filter: %w[cpf]

  # 0.27
  plugin.use :telemetry, filter: %w[cpf]
  ```

- Metrics are always collected. `metrics: false` no longer exists.
- The `OTEL_*` variables are no longer read. For sending, use
  `BOTO_MONITOR_URL` and `BOTO_MONITOR_TOKEN`.
- The `opentelemetry-*` gems and `google-protobuf` left this gem. If a project's Gemfile
  declares them, remove those lines and run `boto bundle`.
- There is no export to external tools (Jaeger, Grafana, Datadog,
  Prometheus). The monitor belongs to Boto itself; an export can be proposed
  later, if requested.

## Out of scope

- Alerts: v2 (after 1.0).
