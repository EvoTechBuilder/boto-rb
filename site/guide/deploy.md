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
- **Processes:** `--processes N` or `BOTO_PROCESSES=N` sets the number (`auto`, the default, uses the CPU count). In a container with a CPU limit, `auto` can count more cores than the quota: set `BOTO_PROCESSES` in Kubernetes. In-memory state stays per worker; the `:memory` store of `:rate_limit`, for example, counts separately in each one (use the Redis store).

The [store example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) uses this same Dockerfile for its `sales` API, as in chapter 11 of the tutorial.
