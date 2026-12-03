---
title: Plugins
parent: Guide
lang: en
permalink: /guide/plugins/
nav_order: 11
---

# Plugins

Cross-cutting features are plugins turned on in the project, in `config/plugins.rb`, and
never inside the endpoints. The core is minimal, and `plugin.use :name` finds the
plugin in any gem of the Gemfile, without a manual `require`.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts, allow: %w[api.loja.com]
  plugin.use :cors, origins: %w[https://painel.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
  plugin.use :openapi, title: "Pedidos API", description: "Pedidos e pagamentos da Loja.", version: "1.4.0"
end
```
{: data-file="apps/pedidos/config/plugins.rb" }

Inside the block, `plugin.use` declares a plugin, `plugin.remove` takes one out (it only
makes sense in the environments), `plugin.env` is the project's `Boto::Env` and
`plugin.env_name` says the environment (`"development"`, `"production"`...).

The old format, `app.use :name` inside `Boto.configure`, still works in this version and
warns at boot. It goes away in 1.0: move each line to
`config/plugins.rb` as `plugin.use`.
{: .note }

An endpoint can opt out of an endpoint plugin (`skip :auth`,
`skip :rate_limit`) or swap the project's authentication for its own
(`authenticate`), as in a signed webhook:

```ruby
class Pedidos::Webhooks::Pagamento < Boto::Endpoint
  post "/webhooks/pagamento"
  authenticate :signature, secret: -> { ENV.fetch("WEBHOOK_SECRET") }, header: "X-Signature"

  def call = nil
end
```

Secrets come in as lambdas (`-> { plugin.env.fetch(...) }`), read once at
boot. Invalid options and missing secrets make the boot fail with a clear
message, not the first request.
{: .note }

The list of available plugins, with what each one does and its options,
is in the [plugin reference]({{ '/reference/plugins/' | relative_url }}).

## Configuration per environment

Plugins are declared in `config/plugins.rb`, which applies to all
environments. What changes per environment lives in the folder `config/environments/<env>/`
(`<env>` is the `BOTO_ENV`), with two optional files:

- `app.rb`: the settings of `config/app.rb` (`api_version`, `middleware`,
  `uploads`...), merged with the general ones;
- `plugins.rb`: the changes to the plugins.

The load order is: `config/app.rb`, `config/plugins.rb`,
`config/environments/<env>/app.rb` and `config/environments/<env>/plugins.rb`.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :hosts, allow: %w[api.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
end
```
{: data-file="config/plugins.rb" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.remove :hosts                         # in development, accepts any host
  plugin.use :auth, tokens: %w[dev-token]      # only swaps the tokens; strategy stays :bearer
end
```
{: data-file="config/environments/development/plugins.rb" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :rate_limit, limit: 100, period: 60   # only changes the option; the position does not change
end
```
{: data-file="config/environments/production/plugins.rb" }

- **Position:** redeclaring a plugin in the environment's `plugins.rb` merges the
  options and keeps its position. A plugin that only exists in the environment goes
  after the others. `plugin.remove :name` takes a plugin out.
- **Recommended pattern:** declare all plugins in `config/plugins.rb` and,
  in the environments, only change options or remove. This way the order lives in one place.
- **Lambdas:** plugins are created at the end of the boot, already with the final
  options. When the environment redeclares an option, the general lambda for it does not run in that
  environment.

The file `config/environments/<env>.rb` (no folder) still loads in this
version, with a warning at boot. It goes away in 1.0: move it to `config/environments/<env>/`.

## Variables and `.env` files

Boto reads the `.env` files on its own. The first one that has the key wins:

1. the variables already exported in the process (shell, CI, orchestrator);
2. `.env.<env>.local`;
3. `.env.local` (not read in `test`);
4. `.env.<env>`;
5. `.env`.

- **`.env` of the solution (root):** shared, also go into `ENV`, without overwriting.
- **`.env` of each project (`apps/<project>/`):** they stay only in that project's
  `app.env`. This way `catalogo` and `pedidos` can each have their own
  `DATABASE_URL`, even in the same `boto run`.
- **`app.env` anywhere in the project** (in the blocks of `config/plugins.rb`,
  `plugin.env`, which is the same `Boto::Env`):
  ```ruby
  Boto::Plugin.configure do |plugin|
    plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  end
  def call = { url: app.env.fetch("FRONTEND_URL") }              # endpoint or operation
  Catalogo.app.env.fetch("FRONTEND_URL")                         # any code in the project
  ```
- **Format:** `KEY=value`, `export`, comments, single quotes (literal)
  and double quotes (`\n`, `\t`). There is no interpolation or `$(command)`: reading a `.env`
  never runs anything.
- **Git:** the `.gitignore` of `boto new` ignores all the `.env*` files, except
  `.env.example`.

## Execution order

The plugins run in the order of the lines in `config/plugins.rb`. In an environment,
redeclaring a plugin keeps its position (see the configuration per environment).
The order applies within each group:

- **Global plugins** (`:health`, `:hosts`, `:cors`, `:secure_headers`,
  `:sessions`, `:csrf`, `:openapi`, `:swagger_ui`, `:scalar`, `:telemetry`, `:gateway`)
  run before routing and also apply to `404`, `405` and preflight.
- **Endpoint plugins** (`:auth` and `:rate_limit`) run after routing
  and accept `skip`. They always come after the global ones, even if the line is
  above.
- That is why CORS answers the preflight before `:auth`, in any order of
  lines, and the `:health` probes do not require credentials.
- An endpoint's `authenticate` takes the position of the project's `:auth`. If the
  project has no `:auth`, it goes before the other endpoint plugins.
- Recommendation: declare `:health` before `:hosts`. The Kubernetes probe
  calls by IP, and a `:hosts` before it could refuse it.

In the `webapi` template, the resulting order is `:health`, `:cors`, `:auth` and
`:rate_limit`.
