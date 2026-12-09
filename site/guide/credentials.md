---
title: Credentials
parent: Guide
lang: en
permalink: /guide/credentials/
nav_order: 22
---

# Credentials

Each project can keep its secrets encrypted in `config/credentials.yml.enc`, which goes into git and into the image. The key stays in `config/master.key`, out of both: the `.gitignore` and the `.dockerignore` of the solution already ignore `*.key`. The encryption is AES-256-GCM, from OpenSSL.

## Editing

```bash
EDITOR="code --wait" boto credentials edit pedidos
```

The first time, the command creates the key and a commented template:

```
Created pedidos/config/master.key. Keep it out of git (it is in .gitignore) and give it to deploys as BOTO_MASTER_KEY.
Saved pedidos/config/credentials.yml.enc
```

- **Editor:** `$VISUAL`, then `$EDITOR`. The decrypted text goes to a temporary file with permission `0600`, outside the solution, removed when the command ends.
- **Invalid YAML:** nothing is saved; in a terminal, the command offers to open the editor again on the same text.
- **Reading:** `boto credentials show pedidos` prints the decrypted YAML.
- **Project:** without a name, the one of the current folder, then `BOTO_PROJECT`.

## Environments

Top-level keys named after an environment apply only there; the others apply everywhere. The environments are `development`, `test`, `production`, the current `BOTO_ENV` and each folder in `config/environments/` (such as `staging`).

```yaml
aws:
  access_key_id: AKIA123
production:
  secret_key: abc
```

At boot, the common keys are deep-merged with the block of the current environment, which wins, and the other blocks are dropped. With the file above, `development` sees only `aws`; `production` sees `aws` and `secret_key`.

## In the code

```ruby
# config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.credentials.fetch(:jwt, :secret) }
end

# config/app.rb
Boto.configure do |app|
  app.credentials.dig(:feature_flags, :beta)   # nil when missing
end

# endpoint or operation
app.credentials.fetch(:aws, :access_key_id)
```

- **`fetch(*path)`** returns the value or raises `KeyError` with the path (`credentials: missing pedidos aws.secret_access_key`), never with values.
- **`dig(*path)`** returns `nil` when missing.
- **`inspect`** shows only the keys: `#<Boto::Credentials pedidos keys=[:aws, :secret_key]>`.
- **Plugins** read the project's credentials in `project_credentials`.
- **`database.yml`:** the ERB has `credentials` next to `env`, and a missing key in another environment's block does not break the boot (see [Database]({{ '/guide/database/' | relative_url }})).

```yaml
production:
  url: <%= env.fetch("DATABASE_URL") %>
  password: <%= credentials.fetch(:database, :password) %>
```
{: data-file="apps/pedidos/config/database.yml" }

## `secret_key`

Without `BOTO_SECRET_KEY` in the project's environment, `secret_key` from the credentials (already merged for the environment) takes its place in `:sessions`, `:csrf` and the views of the `web` template. `BOTO_SECRET_KEY` in the environment still wins.

## The key

The key comes, in order, from `BOTO_MASTER_KEY` in the project's environment (the process and its `.env*` files) and from `config/master.key`. A deploy has no `master.key`: give the key to the container as `BOTO_MASTER_KEY`.

A project whose file exists but has no key still boots; the first read of a credential raises `Boto::Credentials::MissingKey`. A wrong key or a changed file stops the boot.

{: .warning }
Lose the key and the credentials are lost: keep `master.key` in a password manager or a vault.

`boto check` warns about a `config/master.key` that git does not ignore or that is in the index, and about credentials that do not open with the local key. `boto deploy prepare` never copies `*.key` files.
