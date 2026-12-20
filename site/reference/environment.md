---
title: Environment variables
parent: Reference
lang: en
permalink: /reference/environment/
nav_order: 4
---

# Environment variables

The variables Boto reads from the process environment, with the module that reads them, the default and the effect. They apply to the whole process; the project's own variables live in its `.env*` files.

| Variable | Read by | Default | Description |
|---|---|---|---|
| `BOTO_PROJECT` | commands that take a project: `run`, `test`, `check`, `openapi`, `db`, `generate`, `console`, `client`, `deploy prepare` | empty | Default project for these commands, outside a project folder. A project passed in the command or the folder you are in wins. |
| `BOTO_DISPATCHED` | the `boto` executable (`Boto::CLI::Dispatch`) and the solution's `bin/boto` | empty | Set when the command already runs through the solution's `bin/boto`: the `boto` installed as a gem hands the command over to that script only when it is empty. Do not set it by hand. |
| `BOTO_ENV` | `Boto::Boot`; `boto run`, `console` and `db` | `production` at boot; `development` in `run`, `console` and `db` | Project environment: selects `config/environments/<env>/`, the `.env.<env>` and the per-environment options. Only lowercase letters, digits and `_`. `boto deploy` sets `production` when it is not set. |
| `BOTO_HOST` | `boto run` | `127.0.0.1` | Address the `run` listens on. The `--host` option wins. The dev container uses `0.0.0.0`. |
| `BOTO_PROCESSES` | `boto run` and `boto deploy` (process count); `boto check` (warning for in-memory `:pubsub`) | `1` in `run`; `auto` in `deploy` | Number of processes, `auto` (the cores, or the container's CPU quota when it is lower) or a positive integer. The `--processes` option wins. With reload in `development`, stays at 1. |
| `BOTO_IO_TIMEOUT` | `boto run` and `boto deploy` (IO timeout of the server) | `30` | Seconds a client may stay silent on a connection (headers, body or an idle keep-alive) before it is cut. Positive number. The `--io-timeout` option wins. An SSE `heartbeat` at or above it is refused at boot. |
| `BOTO_MONITOR_URL` | `:telemetry` (sending the batches); `boto check` (warning) | nil | URL of the management UI that receives the agent's batches (`<url>/ingest`). Without it, the agent sends nothing. With it, `BOTO_MONITOR_TOKEN` is required. |
| `BOTO_MONITOR_TOKEN` | `:telemetry` (token sent in each batch); `boto-rb-management-ui` (required in `production`); `boto run` (generates one per run in `development` outside loopback) | nil | Authentication token for the management UI's ingest. Empty counts as missing. |
| `BOTO_MONITOR_INTERVAL` | `:telemetry` (`Delivery::Sender`) | `10` | Seconds between batch sends to the management UI. Number; any other value fails at boot. |
| `BOTO_MONITOR_RETENTION` | `boto-rb-management-ui` (`production`) | `7,3` | Days kept, as two positive integers `metrics,traces` (`7,3`). Any other value fails at boot. |
| `BOTO_MONITOR_PUBLIC_INGEST` | `boto-rb-management-ui` (`production`) | not set | `1` accepts batches forwarded by a public proxy. Without it, the ingest refuses them with `403`. |
| `BOTO_MANAGEMENT_USERS` | `boto-rb-management-ui` (`production`) | nil | Users of the Basic auth of the panel and the monitor, as `name:hash` pairs separated by commas. The hash comes from `Boto::Security::Password`. Required in `production`. |
| `DATABASE_URL` | `boto-rb-management-ui` (`production`, the monitor's store) | nil | Database where the management UI keeps the monitor's data. Required in `production`. |
| `BOTO_MANAGEMENT_PORT` | `boto run` (the management UI beside the solution) | `3900` | Port of the management UI in `development`. |
| `BOTO_MANAGEMENT_URL` | written by `boto run` for the gateway and the projects | not set | Address of the management UI in the run. The gateway's `GET /` shows it as `panel`. |
| `BOTO_MASTER_KEY` | `Boto::Boot` and `boto credentials` (`Boto::Credentials::KeySource`) | `config/master.key` | Key of the project's encrypted credentials, 64 hex characters. Wins over `config/master.key`; it is how a deploy, which has no `master.key`, opens `config/credentials.yml.enc`. See [Credentials]({{ '/guide/credentials/' | relative_url }}). |
| `BOTO_SECRET_KEY` | `:sessions` and the snapshot of the views (`Boto::Security::SecretKey`); `boto run` (writes it in `development`); `boto deploy` (refuses a web project without it) | not set | Secret of the project, at least 32 bytes: its subkeys sign the views' snapshots and encrypt the sessions. Required outside `development`, where the boot fails without it. In `development`, without it a secret is generated for each process, and `boto run` writes one to the `.env.development.local` of each web project, so restarts keep the pages valid. Without it, `secret_key` in the project's credentials takes its place. Generate one with `ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'`. |
| `BOTO_SKIP_ISOLATION` | `Boto::Boot` (isolation check) | not set | `1` skips the isolation check at boot, with a warning. Use only for debugging. |
| `PORT` | `boto run` (service port); `boto deploy` (production port); `Boto::Boot` | `3000` | Service port. The `--port` option of `run` wins. It can go in the project's `.env`, which `run` reads. `0` asks for a free port. |
| `BOTO_BASE_PATH` | written by `boto run` for Vite; read by the spa's `vite.config.ts` | `/` | Base path the spa is served under. Behind the gateway, it is `/<project>/`. |
| `BOTO_HMR_PORT` | written by `boto run` for Vite; read by the spa's `vite.config.ts` | Vite's default port | HMR port of the spa. Only set behind the gateway. |
| `BOTO_PROXY` | written by `boto run` for Vite; read by the spa's `vite.config.ts` | `{}` | JSON with the spa's dev proxy, such as `{"/pedidos": "http://127.0.0.1:4101"}`, for the referenced APIs. |
| `VITE_BOTO_API_<REF>` | generated TypeScript client in `src/api/<ref>/` (`import.meta.env`) | `"/<ref>"` | Base URL of the `<ref>` API in the frontend. `<REF>` is the project name in uppercase. You set it in the spa's `.env`. |

## Order of the project's `.env` files

The project's variables come from the `.env*` files in its folder. When a variable appears in more than one, the file with the higher priority wins, in this order:

1. `.env.<env>.local`
2. `.env.local`
3. `.env.<env>`
4. `.env`

In `development`, outside loopback, `boto run` only generates a `BOTO_MONITOR_TOKEN` when none of these files (nor the process environment) already sets the variable.

## Variables that are not environment variables

The names `BOTO_GEM_PREFIX`, `BOTO_LENGTH` and `BOTO_RUN_SOURCE` appear in the code, but they are internal constants, not variables you set. The `BOTO_ENV=production` in the gateway's `Dockerfile` is a common variable, set in the image.
