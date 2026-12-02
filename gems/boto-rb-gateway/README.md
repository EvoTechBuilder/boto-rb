# boto-rb-gateway

Entry point and monitor of a Boto solution. In development, the `gateway`
template mounts the solution's HTTP services in one process, each under
`/<project>`. In production, the gateway does not route traffic: it receives
batches from the agent (`boto-rb-telemetry`), keeps the monitor data and serves
the `/_boto` panel.

## Installation

```bash
boto add gateway borda --refs catalogo,users
boto bundle
boto run
```

`boto add gateway` writes `gem "boto-rb-gateway"` in the project's Gemfile
(`apps/borda/Gemfile`), and `boto bundle` installs it. A gateway made before
0.29 needs that line added by hand; `boto check` points at it.

## Plugin

```ruby
# apps/borda/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/contas" }, panel: true,
                       retention: { metrics: 7, traces: 3 }
end
```

- `prefixes:` replaces the default `/<project>` prefix of a service. It only
  applies in development.
- `panel:` turns `/_boto` on or off. Default: on in development and in
  production.
- `retention:` how many days to keep in production, as `{ metrics:, traces: }`.
  Default: 7 days for metrics and 3 for traces and errors. It only applies in
  production.
- `public_ingest:` `true` accepts batches forwarded for a public address. The
  default, `false`, keeps `/_boto/ingest` to the internal network.

## Development

- The services mounted under `/<project>` run in the same process, as before.
- The `/_boto` panel is open.
- The monitor keeps the data in memory: the last hour of metrics and, per
  service, up to 500 traces and 200 errors. The data is gone when the process
  restarts.
- Each service's agent delivers straight to this monitor, in the same process.
  Without `:telemetry` in the services, the monitor stays empty.

## Production

In production, the gateway mounts no service. Traffic stays on the ingress, and
the gateway does two things:

- `POST /_boto/ingest` receives the agent's batches. Each batch carries
  `Authorization: Bearer <BOTO_MONITOR_TOKEN>` and is sent with gzip. The
  gateway answers:
  - `202`: batch stored;
  - `400`: invalid JSON or gzip, or a batch outside the format;
  - `401`: token missing or wrong;
  - `405`: a method other than `POST`;
  - `403`: the batch came through a proxy that forwarded a public address
    (`X-Forwarded-For` or `Forwarded`); see `public_ingest:` below;
  - `413`: batch larger than 1 MiB after decompression;
  - `429`: 64 batches already being processed; the agent drops the batch.
- `GET /_boto` shows the panel, and `GET /_boto/monitor/...` returns its data as
  JSON. Both sit behind the project's `:auth`.

`boto deploy prepare <gateway>` copies the gateway alone: its refs only route the
services in development. It runs with `--processes` like any service; its
workers share the database.

Boot fails in production if any of these is missing:

- the `:auth` plugin in `config/plugins.rb`, which protects the panel;
- the `BOTO_MONITOR_TOKEN` variable in the gateway's environment;
- `:database`, which turns on by itself when `config/database.yml` exists.

### Storage

The monitor stores data in the gateway project's database, through
`boto-rb-data`. The tables are `boto_monitor_*` (instances, series per minute,
errors, N+1 groups, traces and runtime). They ship with the gem and are applied
automatically on the monitor's first use (the first batch received or the first
panel query), with no `boto db migrate`. Their control table is
`boto_monitor_schema_migrations`, separate from the project's own.

- **SQLite** is the template default, in `config/database.yml`.
- **Postgres** uses the same `config/database.yml` as any project (see the
  `boto-rb-data` gem). With several replicas starting together, only one applies
  the tables: the migration runs under a Postgres advisory lock.

### Retention

The cleanup runs every hour, in a thread of the gateway, and deletes what is
past its window:

- per-minute series and runtime: `retention: { metrics: }`;
- traces and errors: `retention: { traces: }`. An error counts by the last time
  it happened. The N+1 groups follow the traces window, by their last time too.

### Panel

The panel has two tabs:

- **Services**: the list of services the panel already showed.
- **Monitor**: the view of the solution and of each service (routes, errors,
  N+1, traces and runtime), for the selected period.

### N+1 and distributed traces

- **N+1 tab**: each service's Monitor view has an N+1 tab, next to Errors. It
  has one row per route and statement: how many requests had the repetition,
  the most repeats seen in one request, the last time, and a link to the trace
  of the last request.
- **Route badge**: a route with an N+1 in the selected period shows an "N+1"
  badge.
- **Distributed trace**: when a span of a trace is an outgoing HTTP call to
  another service of the solution, the trace of that service hangs below the
  span, and so on down the chain. The walk stops after 5 levels, so a call loop
  (A calls B, B calls A) ends.

The data is served as JSON by `GET /_boto/monitor/services/<service>/n_plus_ones.json`,
with the same `period` parameter as the other queries. The trace endpoint,
`GET /_boto/monitor/services/<service>/traces/<trace_id>.json`, now returns the
`children` of the trace.

### Template

`boto add gateway` generates a project with:

- `config/plugins.rb`: `:health` and `:gateway`;
- `config/environments/production/plugins.rb`: the panel's `:auth`, basic
  strategy, with the users from `PANEL_USERS` (`user:password` pairs separated
  by commas, such as `PANEL_USERS=ana:secret1,bob:secret2`);
- `config/database.yml`, where the monitor stores its data;
- `Dockerfile`, built from the solution root, as in the webapi.

In production, the gateway needs `PANEL_USERS` and `BOTO_MONITOR_TOKEN` in its
environment. The recommendation is to keep the gateway on the internal network:
the services reach the ingest, and only people who use the monitor need to reach
the panel. Do not publish `/_boto/ingest` on a public ingress: point
`BOTO_MONITOR_URL` at the gateway's internal address. The browser telemetry of a
spa never goes there directly: the browser posts to the spa's own server
(`<base>_boto/rum`), which aggregates and ships to the ingest with the token.

## Panel

`GET /_boto` lists each service with its prefix, port, health (probed in the
same process), routes, OpenAPI and Swagger links, and the variables of the
solution and of each project, with passwords, tokens and keys masked.
`GET /_boto/services.json` has the same data.

## License

MIT.
