---
title: Deploy
parent: Guide
lang: en
permalink: /guide/deploy/
nav_order: 19
---

# Deploy

This page explains how each service becomes a Docker image and what happens inside it when it starts.

Each service becomes a Docker image with only its own code, the libs it references and its gems. The `boto add` of a webapi, spa or gateway generates the project's Dockerfile, which is built from the solution's root:

```bash
docker build -f apps/pedidos/Dockerfile -t pedidos .
docker build -f apps/pedidos/Dockerfile -t pedidos \
  --secret id=bundle_config,src=$HOME/.bundle/config   # with private gems
```

The Dockerfile does not need to be regenerated: new refs and gems come in on the next build. It is yours to edit (system packages, base image). Inside it, two commands do the work:

- **`boto deploy prepare <project> --out DIR`**, in the build stage: copies the project and the closure of refs (without `test/` and without `.env*`), writes a Botofile with only them and installs the gems of those projects, in deployment mode.
- **`boto deploy`**, the image's command: starts the only service of the reduced solution with `BOTO_ENV=production`, on `0.0.0.0`, on the environment's `PORT`, without reload and with graceful shutdown. It uses one process per core: the main one loads the code, opens the port and forks the workers, which open their own connections and serve on the same port. A worker that dies is replaced.

The same applies outside Docker, for example to check what goes into the image:

```bash
boto deploy prepare pedidos --out ../build/pedidos
cd ../build/pedidos && bundle exec boto deploy
```

- Private gem credentials come in only at the build stage, as a secret; the final image does not carry them and runs as an unprivileged user.
- In production the variables come from the environment: no `.env` goes into the image.
- The encrypted credentials (`config/credentials.yml.enc`) go into the image; `config/master.key` does not. Give the key to the container as `BOTO_MASTER_KEY` (see [Credentials]({{ '/guide/credentials/' | relative_url }})).
- Migrations do not run in `boto deploy`: run `boto db migrate` as a step of your pipeline.
- **Stored files:** `boto deploy prepare` copies `config/storage.yml` (it is config) and never the `root` folder of a `Disk` service, as it never copies the `*.key` files. A `Disk` in production keeps the files in one container unless its `root` is an absolute path on a volume mounted on the server. For several containers, or for files that must survive a deploy, use `S3` or `R2` (they work from any container): declare `boto-rb-storage-s3` in the project's Gemfile, keep the keys in the credentials, and set `app.storage` for `production`. See [File uploads]({{ '/guide/uploads/' | relative_url }}).
- **Host:** `boto run` listens on `127.0.0.1`; `--host` or `BOTO_HOST` change it (the dev container uses `BOTO_HOST=0.0.0.0`, so the forwarded ports reach the server).
- **Processes:** `--processes N` or `BOTO_PROCESSES=N` sets the number. `auto`, the default, uses the CPU count, or the container's CPU quota when it is lower (`cpu.max` on cgroup v2, `cpu.cfs_quota_us` on cgroup v1). In-memory state stays per worker; the `:memory` store of `:rate_limit`, for example, counts separately in each one (use the Redis store).
- **Jobs:** with `:jobs`, `boto deploy` also starts a process for the jobs in the same container, and `SIGTERM` lets the running ones finish or go back to the queue. Each replica of the API runs jobs. See [Jobs]({{ '/guide/jobs/' | relative_url }}).

The [store example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) uses this same Dockerfile for its `sales` API, as in chapter 11 of the tutorial.

## Production checklist

Boto serves HTTP itself, but the ingress in front of it still has a job. This list is what the ingress must do, and the options Boto needs to match it.

- **TLS:** the ingress ends TLS and redirects `http` to `https`. Boto has no `force_ssl`: the redirect belongs to the ingress.
- **Forwarded headers:** the ingress sends `X-Forwarded-Proto` and `X-Forwarded-For`, and overwrites any value the client sent. Boto reads `X-Forwarded-For` only when the direct peer is in `app.trusted_proxies`, so list the ingress's network there:

```ruby
# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.trusted_proxies %w[10.42.0.0/16]
end
```
{: data-file="apps/pedidos/config/app.rb" }

  Without this declaration, the private networks are the trusted proxies. Each client IP that the project reads (`:rate_limit`, SSE, `:telemetry`, the `Basic` throttle) follows this rule, unless the plugin has its own `trusted_proxies:`.
- **Timeouts:** the Boto server cuts a connection that stays silent for longer than the IO timeout, 30 seconds by default. It covers the headers, the body and an idle keep-alive. Change it with `boto deploy --io-timeout 30` or `BOTO_IO_TIMEOUT=30`, and set the SSE `heartbeat` below it, or the boot refuses. The timeout does not limit the total time of the headers: a client that sends one byte every 29 seconds is not cut. Set the total limits (headers, body, response) in the ingress.
- **Limits:** the number of headers and the connections per IP belong to the ingress. Boto does not count them.
- **Rate limit store:** the `:memory` store counts per process and resets on restart. In production, share the count with Redis:

```ruby
# apps/pedidos/config/plugins.rb
plugin.use :rate_limit, limit: 300, period: 60,
           store: Boto::Redis::RateLimitStore.new(url: -> { plugin.env.fetch("REDIS_URL") })
```
{: data-file="apps/pedidos/config/plugins.rb" }

  `boto check` warns about the memory store in production.
- **Sessions:** give every session a lifetime. `expire_after:` is the idle time, and `max_age:` is the longest a session lives since its login, with or without visits:

```ruby
# apps/painel/config/plugins.rb
plugin.use :sessions, expire_after: 2 * 3600, max_age: 12 * 3600
```
{: data-file="apps/painel/config/plugins.rb" }

  `boto check` warns about a `:sessions` with neither option.
- **Processes:** `auto` respects the container's CPU quota, so the default is right in a container with a limit. Fix `BOTO_PROCESSES` only if you want another number.
- **Readiness:** `/health/ready` runs the checks, so it reveals which dependency failed. Let the orchestrator call it on the internal network, and do not publish it to the internet. `/health/live` needs no checks.
- **Secret key:** `BOTO_SECRET_KEY` is required outside `development`. Generate it with `openssl rand -hex 32` (64 hexadecimal characters, 32 bytes) and keep it in the platform's secret store. The sessions are encrypted with a key derived from it, so changing it signs everyone out.
