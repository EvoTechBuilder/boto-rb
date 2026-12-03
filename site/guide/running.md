---
title: Running the solution
parent: Guide
lang: en
permalink: /guide/running/
nav_order: 17
---

# Running the solution

`boto run` starts the solution's HTTP services. With no argument, it starts all of them from port 3000; with a project, only that one. This page covers the process behavior, the ports and the gateway, which puts the solution behind a single port and shows the `/_boto` panel.

```bash
boto run                     # all HTTP services, starting at port 3000
boto run pedidos --port 4000 # only one project
```

- **Environment:** `boto run` starts with `BOTO_ENV=development`. Outside it, the default is `production`.
- **Automatic reload:** in development, the first request after saving a file in `endpoints/`, `schemas/`, `operations/`, `models/` or `config/` already uses the new code, without restarting the process. If the new code does not load, the response is a `500` with the error, and the server keeps running until the fix. `--no-reload` turns it off. Changes to the `Gemfile`, or to the `Botofile` that add or remove projects, require a restart.
- **Graceful shutdown:** on `SIGTERM` or `SIGINT`, readiness starts answering `503`. After `--drain-delay`, the server stops accepting connections and waits up to `--shutdown-timeout` seconds (25 by default) for the requests in progress.
- **Ports:** each project can fix its own port with `PORT` in the `.env` of its folder (`apps/catalogo/.env`). `PORT=0` asks for a free port. Without `PORT`, the port follows the sequence starting at `--port`, skipping the fixed ones. The process's `PORT` and the root `.env`'s `PORT` do not count here, because they would apply to all projects. In `app.env`, `PORT` always holds the port the project is listening on.
- **Host:** `boto run` listens on `127.0.0.1`; `--host` or `BOTO_HOST` change it (the dev container uses `BOTO_HOST=0.0.0.0`, so the forwarded ports reach the server).

## Gateway and the `/_boto` panel

With a gateway project (gem `boto-rb-gateway`, which `boto add gateway` writes into the project's Gemfile), the whole solution responds on a single port:

```bash
boto add gateway borda --refs catalogo,users
boto run
```

```
Gateway borda on http://localhost:3000
  catalogo  http://localhost:3000/catalogo   http://localhost:4101
  users     http://localhost:3000/users      http://localhost:53817 (random)
  panel     http://localhost:3000/_boto
```

- **One prefix per service:** `GET /catalogo/products/1` reaches `catalogo` as `GET /products/1`. The services run in the same process as the gateway, without a proxy, and the endpoints do not change at all.
- **Own port too:** each service keeps responding on its own port (the project's `PORT` or a free one), with the same app.
- **Plugins:** the gateway's `:cors` and `:hosts` apply to everything that passes through it; each service's plugins keep applying inside the service.
- **OpenAPI and Swagger:** the document of a mounted service gets `servers: [{ url: "/catalogo" }]`, and the Swagger at `/catalogo/docs` calls the routes with the prefix.
- **Panel `/_boto`:** lists the services with prefix, port, health (called in the same process), routes, links to the OpenAPI and Swagger, and the variables of the solution and of each project, with passwords, tokens and keys masked. Also in JSON, at `/_boto/services.json`. In development, the panel is open; in production, it sits behind the `:auth` of the gateway project (see {{ '/guide/authentication/' | relative_url }}).
- **Monitor:** the Monitor tab of the panel shows the solution and each service (routes, errors, N+1, traces and runtime) from the `:telemetry` data (see {{ '/guide/telemetry/' | relative_url }}). In development, the data stays in memory; in production, the gateway receives the batches at `/_boto/ingest` and stores them in the database, with retention.
- **Production:** the gateway does not mount any services in `production`: each service runs separately, behind the ingress, and the gateway only receives the monitor's batches and serves the panel.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/contas" }
end
```
{: data-file="apps/borda/config/plugins.rb" }

### Options of the `:gateway` plugin

- `prefixes:` changes the default prefix `/<project>` of a service. Only applies in development.
- `panel:` turns the `/_boto` on or off. Default: on in development and in production.
- `retention:` how many days to keep in production, as `{ metrics:, traces: }`. Default: 7 days for metrics and 3 for traces and errors. Only applies in production.
- `public_ingest:` `true` accepts batches forwarded through a public address. The default, `false`, keeps `/_boto/ingest` restricted to the internal network.

### Gateway in development

- The services mounted at `/<project>` run in the same process, as before.
- The `/_boto` panel stays open.
- The monitor stores the data in memory: the last hour of metrics and, per service, up to 500 traces and 200 errors. The data disappears when the process restarts.
- Each service's agent delivers directly to this monitor, in the same process. Without `:telemetry` in the services, the monitor stays empty.

### Gateway in production

In production, the gateway mounts no service at all. The traffic stays at the ingress, and the gateway does two things:

- `POST /_boto/ingest` receives the agent's batches. Each batch carries `Authorization: Bearer <BOTO_MONITOR_TOKEN>` and is sent compressed with gzip. The gateway responds:
  - `202`: batch stored;
  - `400`: invalid JSON or gzip, or a batch outside the format;
  - `401`: token missing or wrong;
  - `405`: method other than `POST`;
  - `403`: the batch came through a proxy that forwarded a public address (`X-Forwarded-For` or `Forwarded`); see `public_ingest:` above;
  - `413`: batch larger than 1 MiB after decompression;
  - `429`: 64 batches are already being processed; the agent discards the batch.
- `GET /_boto` shows the panel, and `GET /_boto/monitor/...` returns the data in JSON. Both sit behind the project's `:auth`.

`boto deploy prepare <gateway>` copies only the gateway: its refs only serve to route the services in development. It runs with `--processes` like any service; the workers share the database.

The boot fails in production if any of these is missing:

- the `:auth` plugin in `config/plugins.rb`, which protects the panel;
- the `BOTO_MONITOR_TOKEN` variable in the gateway's environment;
- the `:database`, which turns on by itself when `config/database.yml` exists.

### Storage

The monitor stores the data in the gateway project's database, through `boto-rb-data`. The tables are `boto_monitor_*` (instances, per-minute series, errors, N+1 groups, traces and runtime). They come with the gem and are applied on their own the first time the monitor is used (the first batch received or the first query of the panel), without `boto db migrate`. The control table is `boto_monitor_schema_migrations`, separate from the project's.

- **SQLite** is the template's default, in `config/database.yml`.
- **Postgres** uses the same `config/database.yml` as any project (see the `boto-rb-data` gem). With several replicas starting together, only one applies the tables: the migration runs under a Postgres advisory lock.

### Retention

The cleanup runs every hour, in a gateway thread, and deletes what is past the window:

- per-minute series and runtime: `retention: { metrics: }`;
- traces and errors: `retention: { traces: }`. An error counts from the last time it happened. The N+1 groups follow the traces' window, also by the last time.

### Panel

The panel has two tabs:

- **Services:** the list of services that the panel already showed.
- **Monitor:** the view of the solution and of each service (routes, errors, N+1, traces and runtime), for the chosen period.

### N+1 and distributed traces

- **N+1 tab:** the Monitor view of each service has an N+1 tab, next to Errors. It has one row per route and SQL query: how many requests had the repetition, the highest number of repetitions seen in a request, the last time and a link to the trace of the last request.
- **Badge on the route:** a route with N+1 in the chosen period shows the "N+1" badge.
- **Distributed trace:** when a span of a trace is an outgoing HTTP call to another service in the solution, that service's trace hangs below the span, and so on down the chain. The search stops at 5 levels, so a call loop (A calls B, B calls A) ends.

The data comes out as JSON at `GET /_boto/monitor/services/<servico>/n_plus_ones.json`, with the same `period` parameter as the other queries. The trace endpoint, `GET /_boto/monitor/services/<servico>/traces/<trace_id>.json`, now returns the trace's `children`.

### Template

`boto add gateway` generates a project with:

- `config/plugins.rb`: `:health` and `:gateway`;
- `config/environments/production/plugins.rb`: the panel's `:auth`, with the basic strategy, and the users coming from `PANEL_USERS` (`user:password` pairs separated by commas, like `PANEL_USERS=ana:secret1,bob:secret2`);
- `config/database.yml`, where the monitor stores the data;
- `Dockerfile`, built from the solution's root, as in the webapi.

In production, the gateway needs `PANEL_USERS` and `BOTO_MONITOR_TOKEN` in the environment. The recommendation is to keep the gateway on the internal network: the services reach the ingest, and only whoever uses the monitor needs to reach the panel. Do not publish `/_boto/ingest` on a public ingress: point `BOTO_MONITOR_URL` to the gateway's internal address. A spa's browser telemetry never goes there directly: the browser sends it to the spa's own server (`<base>_boto/rum`), which aggregates it and forwards it to the ingest with the token (see {{ '/guide/spa/' | relative_url }}).
