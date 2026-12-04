---
title: Development environment
parent: Guide
lang: en
permalink: /guide/development/
nav_order: 1
---

# Development environment

How to prepare a solution's environment: the dev container and the `bin/` scripts that `boto new` generates.

## Dev container

`boto new loja --dev-container` generates `.devcontainer/`, which VS Code, RubyMine,
Zed and GitHub Codespaces open as the development environment:

- `Dockerfile`: the official `ruby` image at the solution's version, user `boto`
  (not `root`), `BOTO_HOST=0.0.0.0` and, with postgres or mysql, the database client.
- `devcontainer.json`: runs `bin/setup` when the container is created, suggests the
  Ruby LSP extension and forwards ports 3000 to 3004 (`forwardPorts`), the ones
  `boto run` uses: the gateway or the first service on 3000, and the next ones in
  sequence. With more services, add the ports to the list.
- `compose.yaml` (only with `--database postgres` or `mysql`): starts the database
  alongside, on the same container network, so the `localhost` of the default URLs
  in `config/database.yml` already works. The database accepts connections without
  a password and does not publish a port: it is for development only.

`boto db migrate` does not create the database; with postgres or mysql, create each
project's database first (`createdb loja_pedidos_development` or
`mysql -uroot -e "create database loja_pedidos_development"`).

## `bin/` scripts

| Script | What it does |
|---|---|
| `bin/boto` | The solution's `boto`, at the version in `Gemfile.lock`, without `bundle exec`. |
| `bin/setup` | Prepares a new clone: `bundle install`, creates each `.env` from `.env.example` (without overwriting) and runs the migrations. Safe to run again. |
| `bin/dev` | `bin/boto run`, passing the arguments through. |
| `bin/console` | IRB with the whole solution loaded. |

`boto` also works from a project's folder, with that project filled in the
commands (see [`boto` from any folder]({{ '/guide/solutions/' | relative_url }})):

```bash
cd apps/pedidos
boto test                      # = boto test pedidos
boto db migrate                # = boto db migrate pedidos
boto generate model order "total:decimal{10,2}"
boto console                   # IRB with only pedidos and its refs
```

The `apps/`, `libs/` and `workers/` folders are not empty after `boto new`: each one
is created by the first `boto add` of a project of that type.
{: .note }
