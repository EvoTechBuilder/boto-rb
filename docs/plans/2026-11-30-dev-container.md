# Plano: `boto new --dev-container`

Status: concluído (2026-11-30)

Proposta aprovada: [0032](../proposals/0032-dev-container.md).

## Objetivo

`boto new <nome> --dev-container` gera `.devcontainer/` com o Ruby da
solution e, com postgres ou mysql, um `compose.yaml` que sobe o banco.

## Desvios

- O usuário `boto` é criado no `Dockerfile` (com `chown` de `/usr/local/bundle`),
  sem a feature `common-utils`.
- E2E feito com `docker compose`/`docker run` (a CLI `devcontainer` não está
  instalada): postgres, mysql e sqlite rodaram `bin/setup`, `boto db migrate` e
  `boto run`, com `/health/ready` 200 e o banco `ok`.

## Fora de escopo

Gerar o dev container numa solution que já existe, Redis no compose,
`boto db create`.

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`):
`cd gems/boto-rb-cli && rtk bypass bundle exec rake test`

### 1. Templates e opção `--dev-container`

- **Arquivos:**
  - `gems/boto-rb-cli/templates/dev_container/base/devcontainer.json.erb` e
    `Dockerfile.erb` (todos os bancos);
  - `gems/boto-rb-cli/templates/dev_container/compose/compose.yaml.erb`
    (só postgres e mysql);
  - `gems/boto-rb-cli/lib/boto/cli/commands/new.rb` (opção `--dev-container`,
    sem argumento, gera `base` e, fora do sqlite, `compose`, ambos em
    `<solution>/.devcontainer/` com o `Generator` que já existe);
  - `gems/boto-rb-cli/test/boto/cli/commands/new_test.rb`.
- **Conteúdo:** como na proposta. O `devcontainer.json` usa `build` no
  sqlite e `dockerComposeFile: "compose.yaml"`, `service: "app"`,
  `workspaceFolder: "/workspaces/<nome>"` nos outros. O compose monta `..` em
  `/workspaces/<nome>`, roda o `app` com `sleep infinity` e
  `network_mode: service:db`. Postgres: `postgres:17`, trust, `PGUSER`.
  MySQL: `mysql:8.4`, senha vazia, volume `mysql-socket` em `/run/mysqld` nos
  dois serviços.
- **Testes:** os listados na proposta (sem opção, sqlite, postgres, mysql,
  help), com `JSON.parse` e `YAML.safe_load` dos arquivos gerados.
- **Depende de:** nada.

### 2. Docs e E2E

- **Arquivos:** `README.md` (seção do `boto new` e tabela do CLI),
  `CHANGELOG.md` (Unreleased, Added).
- **E2E:** `devcontainer up` com sqlite e postgres (se o Docker e a CLI
  `devcontainer` estiverem disponíveis), `bin/setup` e `boto run` dentro.
- **Depende de:** 1.

## Ordem

1, depois 2, suíte completa e `sync-claude-context`.
