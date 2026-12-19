---
title: Running the solution
parent: Guide
lang: en
permalink: /guide/running/
nav_order: 18
---

# Running the solution

`boto run` starts the solution's HTTP services. With no argument, it starts all of them from port 3000; with a project, only that one. This page covers the process behavior, the ports, the gateway, which puts the solution behind a single port, and the management UI, which holds the panel and the monitor.

```bash
boto run                     # all HTTP services, starting at port 3000
boto run pedidos --port 4000 # only one project
```

- **Environment:** `boto run` starts with `BOTO_ENV=development`. Outside it, the default is `production`.
- **Automatic reload:** in development, the first request after saving a file in `src/endpoints/`, `src/schemas/`, `src/operations/`, `src/models/` or `config/` already uses the new code, without restarting the process. If the new code does not load, the response is a `500` with the error, and the server keeps running until the fix. `--no-reload` turns it off. Changes to the `Gemfile`, or to the `Botofile` that add or remove projects, require a restart.
- **Graceful shutdown:** on `SIGTERM` or `SIGINT`, readiness starts answering `503`. After `--drain-delay`, the server stops accepting connections and waits up to `--shutdown-timeout` seconds (25 by default) for the requests in progress.
- **Ports:** each project can fix its own port with `PORT` in the `.env` of its folder (`apps/catalogo/.env`). `PORT=0` asks for a free port. Without `PORT`, the port follows the sequence starting at `--port`, skipping the fixed ones. The process's `PORT` and the root `.env`'s `PORT` do not count here, because they would apply to all projects. In `app.env`, `PORT` always holds the port the project is listening on.
- **Host:** `boto run` listens on `127.0.0.1`; `--host` or `BOTO_HOST` change it (the dev container uses `BOTO_HOST=0.0.0.0`, so the forwarded ports reach the server).

## Gateway

With a gateway project (gem `boto-rb-gateway`, which `boto add gateway` writes into the project's Gemfile), the whole solution responds on a single port:

```bash
boto add gateway borda --refs catalogo,users
boto run
```

```
Gateway borda on http://127.0.0.1:3000
  catalogo  http://127.0.0.1:3000/catalogo   http://127.0.0.1:4101
  users     http://127.0.0.1:3000/users      http://127.0.0.1:53817 (random)
  management-ui  http://127.0.0.1:3900
```

The `management-ui` line appears when the gem is in the bundle (see [The management UI](#the-management-ui)).

- **One prefix per service:** `GET /catalogo/products/1` reaches `catalogo` as `GET /products/1`. The services run in the same process as the gateway, without a proxy, and the endpoints do not change at all.
- **Own port too:** each service keeps responding on its own port (the project's `PORT` or a free one), with the same app.
- **Plugins:** the gateway's `:cors` and `:hosts` apply to everything that passes through it; each service's plugins keep applying inside the service.
- **OpenAPI and Swagger:** the document of a mounted service gets `servers: [{ url: "/catalogo" }]`, and the Swagger at `/catalogo/docs` calls the routes with the prefix.
- **Status at `GET /`:** answers `{"status":"up"}`. When `boto run` also has the management UI, the answer adds `"panel"` with its address, so the link to the panel is one request away.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/contas" }
end
```
{: data-file="apps/borda/config/plugins.rb" }

### Options of the `:gateway` plugin

- `prefixes:` changes the default prefix `/<project>` of a service. Only applies in development.

The options for the monitor and the panel (`retention:`, `panel:` and `public_ingest:`) moved to the management UI. Passing them to `:gateway` fails at boot.

### Gateway in development

- The services mounted at `/<project>` run in the same process, as before.
- The gateway does not store telemetry: the agent of each service hands its batches to the management UI, which runs beside the solution.

### Gateway in production

In production, the gateway mounts no service at all. The traffic stays at the ingress, and each service runs separately, as its own deploy. The gateway needs no variables, no database and no `:auth`: its `GET /` answers the status, and the panel and the monitor are the management UI's.

`boto deploy prepare <gateway>` copies only the gateway: its refs only serve to route the services in development.

## The management UI

The management UI is the gem `boto-rb-management-ui`: the panel of the solution's services and the monitor, on its own port. It is a companion of `boto run` in development, and a service of its own in production.

### In development

Add the gem to the solution's root Gemfile and run `boto bundle`:

```ruby
gem "boto-rb-management-ui"
```

`boto run` (or `bin/dev`) then starts the management UI beside the services, on the port in `BOTO_MANAGEMENT_PORT` (`3900` by default), with the panel at `/`. Development does not ask for login, and the data stays in memory: the last hour of metrics and, per service, up to 500 traces and 200 errors. The data disappears when the process restarts.

Without the gem, `boto run` warns when a service uses `:telemetry`, because nothing is monitored then.

### Panel tabs

The tabs show only what the run has:

- **Services:** always. Each service is an accordion, closed unless its health fails, with its prefix, port, health (called in the same process), routes (in a web project, the pages too, with the `page` badge), links to the OpenAPI and Swagger, and the variables of the solution and of each project, with passwords, tokens and keys masked. A spa served by Vite shows up with the `spa` badge, its port and whether Vite answers, without routes or OpenAPI. Also in JSON, at `/services.json`.
- **Gateway:** only with a gateway project. It shows the gateway's mount table: the prefix, the kind (service or spa), the target, the port, the address and the health of each entry.
- **Monitor:** only when a service uses `:telemetry`. It shows the solution and each service for the chosen period. A service has the routes, errors, traces and runtime; a service with `:database` also has the N+1 tab, one with `streams` has the streams, and a spa has the pages, the JavaScript errors, the APIs, the traces and the runtime.

### In production

The management UI is a service of its own, with no project of its own. It needs the gem in the bundle, and it is prepared and served as any service:

```bash
boto deploy prepare management-ui --out DIR
```

Then, in `DIR`, `boto deploy` with `BOTO_PROJECT=management-ui` starts it: it listens on all interfaces, on the port in `PORT`, without reload.

Production refuses to boot without these variables:

- `BOTO_MONITOR_TOKEN`: the token the agents send in `Authorization: Bearer`. The ingest refuses batches without it.
- `DATABASE_URL`: the database where the monitor stores the data (SQLite or Postgres, see [Storage](#storage)).
- `BOTO_MANAGEMENT_USERS`: the panel's users, as `name:hash` pairs separated by commas. The hash comes from `Boto::Security::Password.hash(password)`, so the password itself never goes in the variable.

These are optional:

- `BOTO_MONITOR_RETENTION`: days kept for metrics and traces, as `metrics,traces`. Default: `7,3`. See [Retention](#retention).
- `BOTO_MONITOR_PUBLIC_INGEST=1`: accepts batches forwarded by a public proxy. Without it, the ingest refuses them (see the statuses below).

In production, everything sits behind Basic auth with the users of `BOTO_MANAGEMENT_USERS`, except `/ingest`, which uses the monitor token. After 10 wrong passwords in a minute, a client gets `429` with `Retry-After` until the minute ends, before the password check runs again. The client is the IP of the request, or the `X-Forwarded-For` hop when the request comes through a private network (the ingress). The count is kept per process.

Each service sends its batches to the management UI with `BOTO_MONITOR_URL` (the management UI's address) and the same `BOTO_MONITOR_TOKEN`. The recommendation is to keep the management UI on the internal network: the services reach the ingest, and only whoever uses the monitor reaches the panel. Do not publish `/ingest` on a public ingress. A spa's browser telemetry never goes there directly: the browser sends it to the spa's own server (`<base>_boto/rum`), which aggregates it and forwards it to the ingest with the token (see {{ '/guide/spa/' | relative_url }}).

The ingest answers each batch with:

- `202`: batch stored;
- `400`: invalid JSON or gzip, or a batch outside the format;
- `401`: token missing or wrong;
- `405`: method other than `POST`;
- `403`: the batch came through a proxy that forwarded a public address (`X-Forwarded-For` or `Forwarded`); see `BOTO_MONITOR_PUBLIC_INGEST` above;
- `413`: batch larger than 1 MiB after decompression;
- `429`: 64 batches are already being processed; the agent discards the batch.

### Storage

The monitor stores the data in the database of `DATABASE_URL`, through `boto-rb-data`. The tables are `boto_monitor_*` (instances, per-minute series, errors, N+1 groups, traces and runtime). They come with the gem and are applied on their own the first time the monitor is used (the first batch received or the first query of the panel), without `boto db migrate`. The control table is `boto_monitor_schema_migrations`.

- **SQLite** and **Postgres** are both accepted in `DATABASE_URL` (see the `boto-rb-data` gem). With several replicas starting together, only one applies the tables: the migration runs under a Postgres advisory lock.

### Retention

In production, the cleanup runs every hour, in a thread of the management UI, and deletes what is past the window:

- per-minute series and runtime: the metrics days of `BOTO_MONITOR_RETENTION`;
- traces and errors: the traces days of `BOTO_MONITOR_RETENTION`. An error counts from the last time it happened. The N+1 groups follow the traces' window, also by the last time.

### N+1 and distributed traces

- **N+1 tab:** the Monitor view of each service has an N+1 tab, next to Errors. It has one row per route and SQL query: how many requests had the repetition, the highest number of repetitions seen in a request, the last time and a link to the trace of the last request.
- **Badge on the route:** a route with N+1 in the chosen period shows the "N+1" badge.
- **Distributed trace:** when a span of a trace is an outgoing HTTP call to another service in the solution, that service's trace hangs below the span, and so on down the chain. The search stops at 5 levels, so a call loop (A calls B, B calls A) ends.

The data comes out as JSON at `GET /monitor/services/<servico>/n_plus_ones.json`, with the same `period` parameter as the other queries. The trace endpoint, `GET /monitor/services/<servico>/traces/<trace_id>.json`, returns the trace's `children`. In production, these paths sit behind Basic auth.

## Template

`boto add gateway` generates a project with:

- `config/app.rb`: the settings for every environment (none yet);
- `config/plugins.rb`: `:health` and `:gateway`;
- `Dockerfile`, built from the solution's root, as in the webapi.

The gateway generates no `:auth` and no `config/database.yml`: the management UI holds the panel's login and the database.
