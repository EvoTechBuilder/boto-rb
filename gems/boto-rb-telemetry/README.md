# boto-rb-telemetry

Boto's monitoring agent. In each process it collects metrics per route and per
operation, grouped errors, traces of some requests and runtime data, and sends
batches to the gateway (`boto-rb-gateway`), which stores them and shows
everything in the Monitor tab of the `/_boto` panel. It does not use
OpenTelemetry or protobuf. Everything goes through the `:telemetry` plugin;
without it, nothing changes.

## Installation

Add the gem to the project's Gemfile and run `boto bundle`:

```ruby
# apps/pedidos/Gemfile
gem "boto-rb-telemetry"
```

The gem depends on `boto-rb` at the same version.

## Plugin

Enable the plugin in the project's `config/plugins.rb`:

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry
  # ... the other plugins
end
```

Recommended right after `:health`: `/health` then produces no log line and no
trace. Plugins run in the order of the lines.

## Options

- `filter:`: parameter names to mask in the query, in addition to the defaults
  (see [Masking](#masking)). Default: `[]`.
- `log:`: `false` turns off the JSON log line per request. Default: `true`.
- `sample:`: fraction of requests that become traces, in addition to the ones
  with errors and the slow ones. Between `0` and `1`. Default: `0.05`.
- `slow:`: seconds. Requests that take this long or more always become traces.
  Default: `0.5`.
- `http:`: `true` records the outgoing HTTP calls as `http` spans and sends the
  `traceparent` header on them. `false` turns both off. Default: `true`.
- `propagate:`: where the `traceparent` header goes: `:all`, `:none`, or an
  Array of hosts, such as `%w[catalogo]`. Only the host is compared, without
  the port. Default: `:all`.
- `n_plus_one:`: how many times the same statement must repeat in one request
  to count as N+1. An Integer of 2 or more, or `false` to turn the detection
  off. Default: `5`.

```ruby
plugin.use :telemetry, filter: %w[cpf card_number], sample: 0.1, slow: 1,
                       n_plus_one: 10, propagate: %w[catalogo]
```

An unknown option fails at boot. The 0.26 options (`instrument:`, `metrics:`,
`span_processor:` and `metric_reader:`) fail too, with the migration message
(see [Migrating from 0.26](#migrating-from-026)).

## Environment variables

Read from the environment and from the project's `.env` files:

- `BOTO_MONITOR_URL`: address of the gateway in production, such as
  `http://borda:3000`. Without it, the agent sends nothing.
- `BOTO_MONITOR_TOKEN`: token for sending. Required when `BOTO_MONITOR_URL` is
  set (without it, boot fails). The gateway refuses batches without the same
  token.
- `BOTO_MONITOR_INTERVAL`: seconds between batches. Default: `10`. It does not
  apply in development (see below).

Where batches go, by environment:

| Environment | Batch destination | What happens without a gateway |
|---|---|---|
| development | the gateway of the same process, no HTTP, no token, every 2 s | the agent keeps collecting, but no batch is stored; `boto run` warns |
| production with `BOTO_MONITOR_URL` | HTTP to `<url>/_boto/ingest`, with `Authorization: Bearer` and gzip | not applicable |
| production without `BOTO_MONITOR_URL` | none | the agent does not collect; only the log, if on |

In production without `BOTO_MONITOR_URL` and with `log: false`, the request
goes straight through, with no monitoring cost. `boto check` warns when a
project uses `:telemetry` and production does not set the URL.

## What is collected

| Data | How |
|---|---|
| Per route, verb and status: count, sum and duration histogram | counters preallocated at boot, one series per route |
| Requests in flight | one counter |
| Per operation and result (`success`, `failure` or `error`): count, sum and histogram | one series per class and result |
| Errors that became `500` | grouped by class and by the first backtrace line inside the project, with count, first and last time, message, route, backtrace and the `trace_id` of one occurrence |
| Traces | request, operation and SQL query spans (see [Traces](#traces)) |
| Runtime | process CPU, memory, container limits, GC count and database pool usage (see [Runtime](#runtime)) |

Requests with no matched route (404 and 405) go into a series with
`route: null`. Unknown verbs go into `_OTHER`, so no client can create new
series by inventing verbs.

The series are sums of integers and floats in a preallocated array. None of
this allocates a hash per request.

## Traces

A trace holds the request and, inside it, spans for:

- **operation**: each `Boto::Operation.call`, with the class name;
- **sql**: each query of `boto-rb-data`, with the normalized SQL;
- **plugin**: each plugin that runs inside the request, with its own time (the
  time of the plugins it calls is taken out). The endpoint plugins (`:auth`,
  `:rate_limit`) always get one, because they run inside the request. Global
  plugins get one only when they are declared after `:telemetry`: the ones
  before it run before the request has a trace;
- **http**: each outgoing call made with `Net::HTTP`, or with `Async::HTTP`
  when the `async-http` gem is loaded before the agent starts. The name is
  `GET host:port/path 200`. The query and the userinfo stay out of it, and
  numeric and UUID segments become `:id`.

Outgoing calls to a host allowed by `propagate:` send a `traceparent` header
whose parent is the `http` span. When the called service is also a solution
service, its trace hangs under that span in the panel. Its trace is kept too,
with reason `parent`, when the caller sampled its request.

SQL goes out without values: string and number literals become `?`, `IN (...)`
becomes `IN (?)`, and quoted identifiers stay as they are. SQL is cut at 2000
characters.

A request becomes a trace when:

- it happens in development: reason `all`, always;
- it has an error (`500`): reason `error`;
- it takes longer than `slow:`: reason `slow`;
- the caller sent a `traceparent` with the sampled flag: reason `parent`;
- it falls in the `sample:` draw: reason `sample`;
- it has an N+1 (see [N+1](#n1)): reason `n_plus_one`, unless the reason is
  one of the first four above. An N+1 replaces only `sample` or no reason.

The agent reads the `traceparent` header (W3C) of the incoming request and
continues the caller's trace. An invalid `traceparent` is ignored. A trace keeps
up to 200 spans; the excess is dropped. A batch carries at most 100 traces; the
excess is counted in `runtime.dropped`.

A request that becomes a trace only because of an error, slowness or an N+1,
without having been drawn by the sampler, keeps only the request span, because
the child spans were never built.

## N+1

The agent counts the statements of each request by their shape (the normalized
SQL of [Traces](#traces)). When one shape repeats `n_plus_one:` times or more in
a request, that is an N+1. The agent groups the N+1 by route and shape and
keeps, for each group: how many requests had it, the most repeats seen in one
request, and the trace of the last one.

The statements counted are the ones of `boto-rb-data`, so the project needs
`:database` for the detection to see any SQL. A request without SQL pays
nothing: the counter starts at the first statement.

A batch carries at most 50 N+1 groups; the excess is dropped and counted in
`runtime.dropped`.

## Errors

The errors of a batch are grouped by class and by location (the first backtrace
line inside the project). Each group keeps the count, the first and last time,
the message (up to 500 characters), up to 30 backtrace lines, with paths
relative to the project, and the `trace_id` of one occurrence.

A batch carries at most 50 error groups; the excess is dropped and counted.

## Runtime

Read once per batch, never per request:

- `cpu`: seconds of process CPU since the previous batch;
- `memory` and `memory_source`: process memory. With a cgroup, it comes from
  `memory.current` (`cgroup`); without one, from `/proc/self/statm` or `ps`
  (`process`). The cgroup takes priority because it counts the pages copied on
  fork only once;
- `memory_limit` and `cpu_limit`: container limits (`memory.max` and
  `cpu.max`), when they exist;
- `gc_count`: GC runs since the previous batch;
- `pool`: `size` and `in_use` of the database pool. `in_use` is `nil` with the
  fiber pool, which does not expose the count; with no registered database,
  `pool` is `nil`;
- `dropped`: traces, errors and N+1 groups the batch dropped because of the
  limits.

## Batch

A batch is JSON with gzip, sent by `POST` to `<url>/_boto/ingest`. Top-level
keys: `version`, `service` (the project folder name), `instance` (the process
hostname), `process` (the pid), `boto`, `started_at`, `from`, `to`, `routes`,
`operations`, `in_flight`, `errors`, `n_plus_ones`, `traces` and `runtime`.
Durations are in seconds, as floats. Histograms have 15 buckets: from 5 ms to
10 s, plus one above 10 s. An `http` span carries an `id`, the parent id sent in
the `traceparent` header; the gateway uses it to link the traces of the services.

`routes` and `operations` carry only what changed since the previous batch. The
full format is in the [monitor plan](../../docs/plans/2026-11-30-boto-monitor.md).

## Sending

With `BOTO_MONITOR_URL`, one thread per process sends the batch every
`BOTO_MONITOR_INTERVAL`, with a 2 s timeout. It starts in the plugin's `start`,
after the fork of each worker, and the request never waits for the network.

- A batch that fails (network error, timeout, a non-2xx response, including 429
  and 503) is dropped, without retry. The next batch carries fresh data.
- Each failure becomes one line on `stderr` with the reason, at most one per
  minute.
- The process `stop` sends the last batch, waiting up to 5 s.

A failed send does not reach the panel in this version: the failure count lives
in the process, but it is not included in the batch or sent to the gateway.

## Log

One JSON line per request, on `stdout`:

```json
{"time":"2026-12-01T12:00:00.123Z","level":"info","project":"pedidos","method":"GET","route":"/users/:id","path":"/users/42","status":200,"duration_ms":12.4,"trace_id":"4bf92f3577b34da6a3ce929d0e0e4736","span_id":"00f067aa0ba902b7"}
```

- `time`: UTC, with milliseconds.
- `level`: `info`, and `error` when the status is `500` or more.
- `route` is `null` with no matched route. `query` appears only when there is a
  query string, already masked.
- `trace_id` and `span_id` appear only when the request has a trace.

The request body and headers never enter the log or the traces.

## Masking

Query string parameters whose name contains one of these terms have their value
replaced by `[FILTERED]`, in the log and in the traces:

`password`, `passwd`, `secret`, `token`, `authorization`, `api_key`, `apikey`,
`cookie`, `session`.

The comparison ignores case and treats `-` as `_`, and the name is decoded before
comparing. So `user_password` and `X-Api-Key` are masked. Extra names from
`filter:` add to these. The parameter name stays in the log; only the value is
removed.

## Migrating from 0.26

0.27 replaces OpenTelemetry with the agent built into Boto. What changes in a
project:

- `instrument:`, `metrics:`, `span_processor:` and `metric_reader:` are gone.
  With them, boot fails and says what changed. Remove the options:

  ```ruby
  # 0.26
  plugin.use :telemetry, instrument: %i[pg], metrics: false, filter: %w[cpf]

  # 0.27
  plugin.use :telemetry, filter: %w[cpf]
  ```

- Metrics are always collected. `metrics: false` no longer exists.
- The `OTEL_*` variables are no longer read. For sending, use
  `BOTO_MONITOR_URL` and `BOTO_MONITOR_TOKEN`.
- The `opentelemetry-*` and `google-protobuf` gems are gone from this gem. If a
  project's Gemfile declares them, remove those lines and run `boto bundle`.
- There is no export to external tools (Jaeger, Grafana, Datadog, Prometheus).
  The monitor belongs to Boto itself; an export can be proposed later, if asked
  for.

## Out of scope

- Alerts: v2 (after 1.0).
