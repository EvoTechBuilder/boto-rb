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
| `BOTO_PROJECT` | commands that take a project: `run`, `test`, `check`, `openapi`, `db`, `generate`, `console`, `client`, `deploy prepare` | empty | Default project for these commands. A project passed in the command wins. |
| `BOTO_ENV` | `Boto::Boot`; `boto run`, `console` and `db` | `production` at boot; `development` in `run`, `console` and `db` | Project environment: selects `config/environments/<env>/`, the `.env.<env>` and the per-environment options. Only lowercase letters, digits and `_`. `boto deploy` sets `production` when it is not set. |
| `BOTO_HOST` | `boto run` | `127.0.0.1` | Address the `run` listens on. The `--host` option wins. The dev container uses `0.0.0.0`. |
| `BOTO_PROCESSES` | `boto run` and `boto deploy` (process count); `boto check` (warning for in-memory `:pubsub`) | `1` in `run`; `auto` in `deploy` | Number of processes, `auto` or a positive integer. The `--processes` option wins. With reload in `development`, stays at 1. |
| `BOTO_MONITOR_URL` | `:telemetry` (sending the batches); `boto check` (warning) | nil | URL of the gateway that receives the agent's batches. Without it, the agent sends nothing. With it, `BOTO_MONITOR_TOKEN` is required. |
| `BOTO_MONITOR_TOKEN` | `:telemetry` (token sent in each batch); `:gateway` (required in `production`); `boto run` (generates one per run in `development` outside loopback) | nil | Authentication token for the gateway's ingest. Empty counts as missing. |
| `BOTO_MONITOR_INTERVAL` | `:telemetry` (`Delivery::Sender`) | `10` | Seconds between batch sends to the gateway. Number; any other value fails at boot. |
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
