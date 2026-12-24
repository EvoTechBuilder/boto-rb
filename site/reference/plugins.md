---
title: Plugins and options
parent: Reference
lang: en
permalink: /reference/plugins/
nav_order: 2
---

# Plugins and options

The plugins enabled in the project, in `config/plugins.rb`, with the gem that provides them, their scope and all the options the code accepts. A **global** scope plugin runs before routing, so it also applies to `404`, `405` and preflight. An **endpoint** scope plugin runs after routing and can be skipped with `skip` in the endpoint. Options marked "internal use" exist for tests and do not need to be used in the project.

Invalid options fail at boot, with the plugin's message.

## `:health`

**Gem:** `boto-rb` (core). **Scope:** global.

Serves `GET /health/live` and `GET /health/ready` (and `HEAD`), without credentials. `ready` runs the project's checks and the plugins' checks, and responds `503` during shutdown.

```ruby
plugin.use :health
plugin.use :health, timeout: 2, checks: { cache: -> { Cache.ping } }
```

| Option | Default | Description |
|---|---|---|
| `checks:` | `{}` | Hash of name => object that responds to `call`, run on `/health/ready`. A project check with the same name as a plugin check wins. |
| `timeout:` | `1` | Limit, in seconds, for the `/health/ready` checks. Must be positive. A check still running at the limit is stopped and counts as `fail`. |
| `cache:` | `1` | Seconds that a `/health/ready` result is reused, so frequent probes do not run the checks each time. `0` turns the cache off. Zero or a positive number. |
| `error_output:` | `$stderr` | Where the messages of a failed or raising check go (internal use). |

## `:openapi`

**Gem:** `boto-rb` (core). **Scope:** global.

Serves the OpenAPI document in any environment. Without the plugin, `/openapi.json` only exists in `development`.

```ruby
plugin.use :openapi, title: "Pedidos API", description: "Pedidos e pagamentos da Loja.", version: "1.4.0"
plugin.use :openapi, auth: false
```

| Option | Default | Description |
|---|---|---|
| `path:` | `"/openapi.json"` | Path of the document. Starts with `/` and does not clash with a `GET` endpoint on the same path. |
| `version:` | `"0.0.0"` | Value of `info.version`. A String. |
| `auth:` | `true` | `true` protects the document with the project's `:auth`. `false` leaves it public. Must be a boolean. |
| `title:` | project namespace | Title of the document. Non-empty text, or `nil`. |
| `description:` | `nil` | Description of the document. Text, or `nil`. |

## `:swagger_ui`

**Gem:** `boto-rb-swaggerui`. **Scope:** global. Needs `:openapi` in the project, because the page loads the document that it serves.

Serves the [Swagger UI](https://swagger.io/tools/swagger-ui/) with the files embedded in the gem, no CDN. With `:auth` protecting the document, the strategy must be `:basic`, because the browser sends login and password.

```ruby
plugin.use :openapi
plugin.use :swagger_ui
plugin.use :swagger_ui, path: "/api-docs"
```

| Option | Default | Description |
|---|---|---|
| `path:` | `"/docs"` | Path of the page. Starts with `/` and does not end with `/`. |

## `:scalar`

**Gem:** `boto-rb-scalar`. **Scope:** global. Needs `:openapi`, and coexists with `:swagger_ui` on another path.

Serves [Scalar](https://github.com/scalar/scalar) with the files embedded in the gem, without Scalar's telemetry, proxy or AI. With `:auth` protecting the document, the strategy must be `:basic`, for the same reason as `:swagger_ui`.

```ruby
plugin.use :openapi
plugin.use :scalar
```

| Option | Default | Description |
|---|---|---|
| `path:` | `"/scalar"` | Path of the page. Starts with `/` and does not end with `/`. Cannot match another documentation plugin. |

## `:auth`

**Gem:** `boto-rb-security`. **Scope:** endpoint. Runs after routing and accepts `skip :auth` in the endpoint. An `authenticate` in the endpoint takes this plugin's position.

Authenticates each request with a strategy and stores the `principal` in the env. Without a principal, responds `401`. The strategy is chosen in `strategy:`: `:basic`, `:bearer`, `:api_key`, `:jwt`, `:oidc` and `:signature`, or a subclass of `Boto::Authentication` from the project itself, which overrides `authenticate`.

```ruby
plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
plugin.use :auth, strategy: :basic, credentials: -> { { "admin" => plugin.env.fetch("ADMIN_PASSWORD") } }
plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```

| Option | Default | Description |
|---|---|---|
| `strategy:` | required | `:basic`, `:bearer`, `:api_key`, `:jwt`, `:oidc`, `:signature`, or a subclass of `Boto::Authentication`. |
| `strategies:` | `{}` | Strategies by name, `{ admin: { strategy: :jwt, ... } }`, used by an endpoint with `authenticate :admin`. A built-in scheme name is refused. |

The other options are passed to the strategy. Secrets accept a value or a callable, read at boot.

### `:basic` strategy

| Option | Default | Description |
|---|---|---|
| `credentials:` | required, unless the subclass overrides `authenticate` | Hash `user => password`, or a callable that returns one, not empty. |
| `realm:` | `"Boto"` | Realm of the `WWW-Authenticate` header. |
| `max_failures:` | `10` | Wrong passwords a client may send in a minute. Past it, the client gets `429` with `Retry-After` until the minute ends, before `authenticate` runs (it protects a costly check, such as `Boto::Security::Password.verify`). The client is the IP, or the `X-Forwarded-For` hop behind a private network; the count is kept per process. `false` turns it off. |

A subclass that overrides `configure` keeps the limit by calling `@throttle = build_throttle(max_failures)`.

### `:bearer` strategy

| Option | Default | Description |
|---|---|---|
| `tokens:` | required, unless the subclass overrides `authenticate` | Non-empty array of Strings, or a callable that returns one. |
| `realm:` | `"Boto"` | Realm of the `WWW-Authenticate` header. |

### `:api_key` strategy

| Option | Default | Description |
|---|---|---|
| `keys:` | required, unless the subclass overrides `authenticate` | Hash `key_id => key`, not empty, or a callable that returns one. |
| `header:` | `"X-API-Key"` | Header that carries the key. Non-empty text. |

### `:jwt` strategy

Validates the signature, `exp`, and `iss` and `aud` when given. The `none` algorithm is refused. With `secret:`, the project also issues tokens with `app.plugin(:auth).issue_token` (`strategy: :name` signs with a named `:jwt`).

| Option | Default | Description |
|---|---|---|
| `algorithms:` | required | Non-empty array of Strings, for example `%w[HS256]`. |
| `secret:` | — | HMAC secret. Use `secret:` or `public_key:`, exactly one. At least 32 bytes for `HS256`, 48 for `HS384` and 64 for `HS512`: the strongest HMAC in `algorithms:` sets the size, and the boot refuses a shorter secret. |
| `public_key:` | — | Public key used for verification. Does not issue tokens. |
| `issuer:` | `nil` | If given, the token must have this `iss`. Recommended: without it, `boto check` warns and the `iss` claim is not checked. |
| `audience:` | `nil` | If given, the token must have this `aud`. Recommended: without it, `boto check` warns and the `aud` claim is not checked. |
| `leeway:` | `0` | Tolerance, in seconds, on the token's validity. Integer greater than or equal to zero. |
| `realm:` | `"Boto"` | Realm of the `WWW-Authenticate` header. |

### `:signature` strategy

For webhooks: checks the HMAC signature of the raw request body. Can respond `413` when the body read goes over the limit.

| Option | Default | Description |
|---|---|---|
| `secret:` | required | HMAC secret, non-empty String. |
| `header:` | `"X-Signature"` | Header with the signature. |
| `algorithm:` | `"sha256"` | `"sha256"` or `"sha512"`. |
| `prefix:` | `nil` | Prefix the header carries before the hash, for example `"sha256="`. It is removed before the comparison. |
| `timestamp_header:` | `"X-Timestamp"` | Header with the timestamp, used when `tolerance:` is set. |
| `tolerance:` | `nil` | Maximum difference, in seconds, between the timestamp and now. `nil` does not check the timestamp. Positive integer. |
| `clock:` | `-> { Time.now.to_i }` | Clock, in seconds (internal use). |

### `:oidc` strategy

**Gem:** `boto-rb-oidc`. It reads the login of a browser and the bearer access tokens of an OpenID Connect provider, from one source or both. `login_path:` reads the session that the [`:oidc` plugin]({{ '/reference/plugins/' | relative_url }}#oidc) signs in. `issuer:` or `issuer_template:` checks the signature of the bearer token with the keys of the provider, read at start from its JWKS. The strategy only verifies: `issue` raises, because the provider issues the tokens.

Without a session and without a bearer token, a browser (`Accept: text/html`) is redirected to `login_path:`, with the page in `return_to`; other clients get `401`, with `X-Boto-Login` carrying the login route. The challenge `Bearer` is sent only when bearer tokens are accepted too. The login itself is in the [OpenID Connect guide]({{ '/guide/oidc/' | relative_url }}).

```ruby
plugin.use :auth, strategy: :oidc, issuer: "https://login.corp.example", audience: "pedidos-api"
plugin.use :auth, strategy: :oidc, login_path: "/login/corp"
```

| Option | Default | Description |
|---|---|---|
| `issuer:` | `nil` | Issuer of the tokens. Enables bearer tokens. Cannot combine with `issuer_template:`. |
| `issuer_template:` | `nil` | Issuer with `{tenantid}` once, for multi-tenant providers. Needs `jwks_uri:` and a `discovery:` URL. |
| `tenants:` | `nil` | Only with `issuer_template:`: `:any` or a non-empty list of tenant ids. `nil` accepts any tenant. |
| `audience:` | required with `issuer:` or `issuer_template:` | String or list of Strings: the identifier of this API, checked against `aud`. |
| `login_path:` | `nil` | Path of this site with the login route (`"/login/corp"`), a GET route of an endpoint with `skip :auth`. Enables the session, and needs the `:oidc` plugin declared before `:auth`. |
| `discovery:` | `nil` | Discovery URL (https). `nil` uses `/.well-known/openid-configuration` of the issuer. `false` skips discovery and needs `jwks_uri:`. |
| `jwks_uri:` | `nil` | URL of the keys (https), used in place of the one discovery announces. |
| `algorithms:` | `%w[RS256]` | Non-empty list of asymmetric algorithms (RS, PS, ES or EdDSA). `none` and HS* are refused. |
| `leeway:` | `30` | Seconds of clock tolerance on the token. Integer greater than or equal to zero. |
| `require_claims:` | `{}` | Claims the token must carry: name => value, or a list of accepted values. |
| `scopes:` | `[]` | Scopes the token must grant, in `scope` or `scp`. |
| `realm:` | `"Boto"` | Realm of the `WWW-Authenticate` header. |
| `jwks_refresh_interval:` | `60` | Seconds between refreshes of the keys, for a token whose `kid` is unknown. |
| `timeout:` | `5` | Seconds per HTTP call to the provider. |
| `allow_http:` | `nil` | `true` accepts `http` URLs. `nil` accepts only `https`, in every environment (unlike the `:oidc` plugin). |
| `http:` | — | HTTP client used by the discovery and the keys (internal use). |

## `:cors`

**Gem:** `boto-rb-security`. **Scope:** global. Answers the preflight before `:auth`, in any line order.

```ruby
plugin.use :cors, origins: %w[https://painel.loja.com]
plugin.use :cors, origins: "*", max_age: 600
```

| Option | Default | Description |
|---|---|---|
| `origins:` | `[]` | Array of origins, or `"*"`. `"*"` cannot combine with `credentials: true`. |
| `methods:` | `GET HEAD POST PUT PATCH DELETE QUERY` | Methods allowed in the preflight. |
| `headers:` | `content-type authorization` | Headers allowed in the preflight. |
| `expose:` | `[]` | Headers the browser can read in the response. |
| `credentials:` | `false` | Allows sending cookies and credentials. |
| `max_age:` | `nil` | Seconds the browser keeps the preflight. Integer greater than or equal to zero. |

## `:hosts`

**Gem:** `boto-rb-security`. **Scope:** global. It is recommended to declare `:health` before `:hosts`, because the Kubernetes probe calls by IP.

Refuses, with `403`, every request whose `Host` header is not in the list. Protects against DNS rebinding.

```ruby
plugin.use :hosts, allow: %w[api.loja.com .loja.com]
```

| Option | Default | Description |
|---|---|---|
| `allow:` | `[]` | Array of Strings with the accepted hosts. An entry that starts with `.` accepts the domain and its subdomains. Required outside `development`. In `development`, `localhost`, `127.0.0.1` and `::1` are always included. |

## `:rate_limit`

**Gem:** `boto-rb-security`. **Scope:** endpoint. Responds `429` when the key goes over the limit, with the `ratelimit-*` headers.

Fixed window per key, in memory by default. Each period keeps its own windows: a `limit: 5, period: 3600` on a login counts apart from a global `period: 60`, even in the same process. With a shared `store:`, such as the one from `boto-rb-redis`, the count applies across processes.

```ruby
plugin.use :rate_limit, limit: 300, period: 60
plugin.use :rate_limit, limit: 100, period: 60, key: ->(env) { env["boto.principal"]&.id || "anon" }
```

| Option | Default | Description |
|---|---|---|
| `limit:` | required | Requests allowed in each window. Positive integer. |
| `period:` | required | Window size, in seconds. Positive integer. |
| `key:` | `nil` | Callable that receives the env and returns the key. `nil` uses the client's IP. |
| `trusted_proxies:` | `nil` | IPs or CIDR networks of trusted proxies, for this plugin alone. `X-Forwarded-For` only counts when the direct peer is one of them. `nil` uses the project's rule, `app.trusted_proxies`, which defaults to the private networks (see [config/app.rb]({{ '/reference/configuration/' | relative_url }})). |
| `store:` | `nil` | Object that responds to `increment(key, period)`. `nil` uses the in-memory store. |
| `max_keys:` | `100_000` | Maximum number of keys in the in-memory store, all periods together. Does not combine with `store:`. |
| `clock:` | monotonic | Clock of the in-memory store (internal use). |

## `:database`

**Gem:** `boto-rb-data`. Has no `call`: only a lifecycle (connects on start, closes on stop), so it does not join the request stack. In `/health/ready`, runs a connection test.

Reads the project's `config/database.yml`, with no options. Without that file, the plugin does not start; the connection (URL, host, credentials, SSL) lives only in the file, described in the [database guide]({{ '/guide/database/' | relative_url }}). With the `pool:` option, the value passed wins over the one in the file.

```ruby
plugin.use :database
plugin.use :database, pool: 10
```

| Option | Default | Description |
|---|---|---|
| `pool:` | `nil`: the one in `config/database.yml`, or `5` | Connections in the pool. Positive integer. |

## `:pubsub`

**Gem:** `boto-rb` (core). Has no `call`: it is the store for [server-sent events]({{ '/guide/real-time/' | relative_url }}). Appears in `/health/ready` as the `pubsub` check.

```ruby
plugin.use :pubsub
plugin.use :pubsub, on_publish_error: :log
```

| Option | Default | Description |
|---|---|---|
| `store:` | `Boto::PubSub::MemoryStore.new` | Channel store. In memory, it covers the whole solution in one process. With several processes, use a shared store, such as `Boto::Redis::PubSubStore` from `boto-rb-redis`. |
| `on_publish_error:` | `:raise` | What to do when `publish` fails: `:raise` raises the error, `:log` only logs it. Any other value is refused. |
| `error_output:` | `$stderr` | Where the `:log` output goes (internal use). |

## `:jobs`

**Gem:** `boto-rb-jobs`. Has no `call`: it runs the project's [jobs]({{ '/guide/jobs/' | relative_url }}) next to the API. Needs `config/database.yml`; without it, the boot stops.

```ruby
plugin.use :jobs, queues: { default: 5, batch: 1 }
```

| Option | Default | Description |
|---|---|---|
| `queues:` | `{ default: 5 }` | The queues of the project and how many jobs of each one run at the same time in each process. |
| `processes:` | `1` | Processes for jobs outside development. `0` runs them inside the web processes. |
| `schedule:` | `true` | `false` turns off the fixed times (`schedule`) of the jobs. |
| `panel_actions:` | on in development | Whether the panel may retry or delete a failed job. |

## `:storage`

**Gem:** `boto-rb-storage`. **Scope:** global. Turns on by itself when the project has `config/storage.yml`: there is no `plugin.use :storage` to write, and the file holds the options. It connects the project to its named services (files, mirrors, S3 and R2), builds them at start, and serves the signed URLs of the services that have no URL of their own. Its `storage` health check, in `/health/ready`, asks each service in use. The services, `app.storage` and the helpers are in the [file uploads guide]({{ '/guide/uploads/' | relative_url }}).

```yaml
# apps/catalogo/config/storage.yml
local:
  service: Disk
  root: storage
```
{: data-file="apps/catalogo/config/storage.yml" }

| Key | Services | Default | Description |
|---|---|---|---|
| `service` | all | required | `Disk`, `Memory`, `Mirror`, `S3`, `R2` (or a name that another gem registers). |
| `root` | `Disk` | required | Folder, relative to the project or absolute. |
| `path` | `Disk` | `/_boto/storage` | Where the project serves the signed URLs. |
| `bucket` | `S3`, `R2` | required | Bucket name. |
| `region` | `S3` | required | Region (`R2` is always `auto`). |
| `account_id` | `R2` | required | Builds the endpoint `https://<account_id>.r2.cloudflarestorage.com`. |
| `endpoint` | `S3` | none | URL of another S3-compatible service (MinIO, Spaces, B2). |
| `access_key_id`, `secret_access_key` | `S3`, `R2` | none | Required in `R2`; in `S3`, without them, the SDK's default chain is used. |
| `primary`, `mirrors` | `Mirror` | required | Names of other services in the file (a `Mirror` cannot contain another). |
| `prefix` | all but `Mirror` | none | Prefix of every key, so one bucket serves several projects. |
| `url_expires_in` | all but `Mirror` | `300` | Default validity of the signed URLs, in seconds. |

The file is read with ERB, as `database.yml` is: `env`, the project's `credentials` and `env_name`. Only the services that the environment uses need their variables and credentials. An unknown key or a missing one stops the boot with the file, the service and the key.

## `:telemetry`

**Gem:** `boto-rb-telemetry`. **Scope:** global. Preferably right after `:health`.

The monitoring agent: counts requests per route and status, operations, grouped errors, sampled traces, N+1 and runtime. Sends the batches to the management UI (`BOTO_MONITOR_URL`, with `BOTO_MONITOR_TOKEN`), or to the management UI in the same process in `development`. Without a destination and without `log:`, requests pass straight through.

```ruby
plugin.use :health
plugin.use :telemetry
plugin.use :telemetry, sample: 0.1, slow: 1, filter: %w[cpf], browser: { sample: 0.1 }
```

| Option | Default | Description |
|---|---|---|
| `filter:` | `[]` | Parameter names to mask in the query, in the log and in the trace. Added to the defaults (password, secret, token, authorization, api_key, cookie, session). Body and headers never go in. |
| `log:` | `true` | Writes one JSON line per request to the `output:` destination. Must be a boolean. |
| `sample:` | `0.05` | Fraction, between 0 and 1, of the traces drawn. Errors and slow requests are kept even without a draw. |
| `slow:` | `0.5` | Seconds from which a request is considered slow. Positive number. |
| `http:` | `true` | Creates spans for outgoing calls made by `Net::HTTP` and `Async::HTTP`. Must be a boolean. |
| `propagate:` | `:all` | Which destinations get the `traceparent`: `:all`, `:none` or an Array of hosts. |
| `n_plus_one:` | `5` | How many times the same normalized query, in one request, triggers the N+1 alert. Integer greater than or equal to 2, or `false` to turn it off. |
| `browser:` | `nil` | Enables the browser side (`POST <base>_boto/rum`). Hash with `sample:` (`1.0` in `development`, `0.1` outside it), `trace_sample:` (`0.01`) and `routes:` (`200`, positive integer). Nil or `false` turns it off. |
| `output:` | `$stdout` | Where the JSON log goes (internal use). |
| `transport:` | `nil` | Batch transport, used in tests (internal use). |

## `:gateway`

**Gem:** `boto-rb-gateway`. **Scope:** global. A `gateway` project mounts the services of its refs under their prefixes in `development`. In `production` it mounts nothing: the ingress does the routing, and each service is its own deploy. The panel and the monitor belong to the management UI (see {{ '/guide/running/' | relative_url }}).

```ruby
plugin.use :health
plugin.use :gateway, prefixes: { "users" => "/contas" }
```

| Option | Default | Description |
|---|---|---|
| `prefixes:` | `{}` | Hash `service => prefix`, with the prefix each service appears under in the gateway. Without an entry, the project name is used. Only applies in `development`. |

`GET /` answers `{"status":"up"}`, and adds `panel` with the management UI's address when the run sets `BOTO_MANAGEMENT_URL`. The `retention:`, `panel:` and `public_ingest:` options moved to the management UI (`BOTO_MONITOR_RETENTION`, `BOTO_MONITOR_PUBLIC_INGEST`); passing them to `:gateway` fails at boot.

## `:sessions`

**Gem:** `boto-rb-security`. **Scope:** global. Keeps a session Hash in a cookie signed and encrypted with AES-256-GCM. The app reads and writes it with `request.session`, in endpoints and in views. The key comes from `BOTO_SECRET_KEY` outside `development` (see [Environment variables]({{ '/reference/environment/' | relative_url }})).

```ruby
plugin.use :sessions
plugin.use :sessions, same_site: :strict, expire_after: 8 * 60 * 60
plugin.use :sessions, expire_after: 2 * 3600, max_age: 12 * 3600
```

The cookie is `HttpOnly` and `Path=/`, and it carries the `SameSite` and `Secure` attributes. A request with an empty session expires the cookie. Projects that share a host get different cookie names, because the default name comes from the project's folder (`apps/painel` gets `_painel_session`).

| Option | Default | Description |
|---|---|---|
| `key:` | `_<folder>_session`, or `_boto_session` without a project folder | Cookie name. Must be a valid cookie name. |
| `expire_after:` | `nil` | Idle lifetime, in seconds: a session without a visit for that long expires. The cookie is rewritten once half of it has passed, even without a change, so an active user stays signed in. `nil` sets no idle expiry. Positive Integer. |
| `max_age:` | `nil` | Maximum age, in seconds, counted from when the session was filled (the login), with or without visits. An older session reaches the app empty, and the response expires the cookie. Positive Integer. |
| `verify:` | `nil` | Callable `(session, issued_at)` that runs once per request with a non-empty session, before the app. Returning `false` clears the session. `issued_at` is the Unix time, in seconds, when the session was issued. |
| `same_site:` | `:lax` | `:lax`, `:strict` or `:none`. `:none` needs `secure: true`. |
| `secure:` | `true` outside `development`, `false` in `development` | `true` or `false`. |
| `clock:` | `Time` | Clock of the cookie's expiry. Internal use, for tests. |

### Lifetime and revocation

`max_age:` and `expire_after:` bound a session by time, but they cannot refuse a cookie copied before that time runs out. To refuse it after a logout, or after blocking a user, use `verify:` with a mark in the project's database. Each mark, `valid_after`, makes the sessions issued before it stop working:

```ruby
# apps/painel/config/plugins.rb
plugin.use :sessions,
           expire_after: 2 * 3600,
           max_age: 12 * 3600,
           verify: ->(session, issued_at) {
             subject = session.dig("boto.oidc", "subject")
             subject.nil? || Painel::Logins.valid_after(subject) <= issued_at
           }
```
{: data-file="apps/painel/config/plugins.rb" }

`Painel::Logins` is the project's own code: the Boto does not keep sessions on the server. In an endpoint that signs out everywhere, `Boto::Plugins::Sessions.issued_at(env)` returns the `issued_at` of the request's session (or `nil`), so the endpoint can write the `valid_after` without knowing the cookie's format.

A cookie written before this version has no `issued_at`. It is accepted, takes the time of its first read as `issued_at`, and is rewritten in the same response, so with `max_age:` it gets one full period from then.

## `:csrf`

**Gem:** `boto-rb-security`. **Scope:** endpoint. Runs after routing and accepts `skip :csrf` in the endpoint. Needs `:sessions` declared before it in `config/plugins.rb`; without it, the request raises an error.

Blocks the requests that change state (`POST`, `PUT`, `PATCH` and `DELETE`) without the session's token. The token is stored in the session, and each page shows a masked copy of it (`Boto::Plugins::Csrf.token(env)`). The request carries the token in the `X-CSRF-Token` header, or in the `authenticity_token` field of a form. Without a valid token, responds `403` with the detail `invalid CSRF token`; when the session has no token at all (new, expired or cleared), the `403` also carries `x-boto-csrf: session`, and the `boto-rb-web` runtime reloads the page. The form is read under the endpoint's own limits: a urlencoded body above 1 MiB or a multipart body above `app.uploads max_size:` gets `413`, and a malformed multipart body gets `400`, before the token is checked.

```ruby
plugin.use :csrf
plugin.use :csrf, origin_check: false
```

| Option | Default | Description |
|---|---|---|
| `origin_check:` | `true` | `true` also refuses, with `403` and the detail `cross-site request`, a request whose `Origin` (or `Referer`, when there is no `Origin`) is another site. `true` or `false`. |

Views with actions use the same stack: the `:csrf` of the view's project covers their actions. A webhook that cannot send the token skips the plugin in its endpoint: `skip :csrf`.

## `:secure_headers`

**Gem:** `boto-rb-security`. **Scope:** global. Adds security headers to every response, including `404` and errors. A header that the response already sets is kept.

| Header | Value by default |
|---|---|
| `Content-Security-Policy` | `default-src 'self'`, `script-src 'self'`, `style-src 'self'`, `img-src 'self' data:`, `font-src 'self'`, `connect-src 'self'`, `frame-ancestors 'none'`, `base-uri 'self'`, `form-action 'self'`, `object-src 'none'`. No `unsafe-eval` and no inline script, as the views runtime requires. |
| `X-Frame-Options` | `DENY` |
| `X-Content-Type-Options` | `nosniff` |
| `Referrer-Policy` | `strict-origin-when-cross-origin` |
| `Cross-Origin-Opener-Policy` | `same-origin` |
| `Strict-Transport-Security` | Only over HTTPS (`rack.url_scheme` or `X-Forwarded-Proto`), and not in `development`. |

```ruby
plugin.use :secure_headers
plugin.use :secure_headers, csp: { "img-src" => ["'self'", "https://cdn.loja.com"] }, frame_options: false
```

| Option | Default | Description |
|---|---|---|
| `csp:` | the policy above | Hash of directive => source or non-empty Array of sources. Keys are names as String or Symbol, with `_` read as `-`. `nil` as the value removes the directive. `false` leaves out the header. |
| `hsts:` | `{ max_age: 63_072_000, include_subdomains: true, preload: false }` | `false` leaves out the header. Otherwise a Hash with `max_age:` (non-negative Integer), `include_subdomains:` and `preload:` (`true` or `false`). Other keys fail at boot. |
| `frame_options:` | `"DENY"` | Value of `X-Frame-Options`. String, or `false` to leave it out. |
| `referrer_policy:` | `"strict-origin-when-cross-origin"` | Value of `Referrer-Policy`. String, or `false` to leave it out. |

## `:oidc`

**Gem:** `boto-rb-oidc`. **Scope:** none in the request stack. It has no `call`: it prepares each provider at start, and the endpoints reach it through the `oidc` helper. Needs `plugin.use :sessions` declared before it. In `/health/ready`, it appears as the `oidc` check, ready when every provider has loaded. A provider that fails at boot does not stop the boot: the next login or health check retries it, at most once every 30 seconds.

The login, the logout and the bearer tokens are in the [OpenID Connect guide]({{ '/guide/oidc/' | relative_url }}). With `keep_tokens: true`, `oidc.sign_out` also revokes the kept refresh token at the provider's `revocation_endpoint` (RFC 7009), when the discovery announces one, before it clears the session. A failed revocation is logged by its error class and the logout goes on.

```ruby
plugin.use :sessions
plugin.use :oidc, providers: {
  corp: {
    issuer: "https://login.corp.example", client_id: "pedidos",
    client_secret: -> { plugin.env.fetch("CORP_SECRET") },
    redirect_uri: "https://pedidos.loja.com/login/corp/callback"
  }
}
```

| Option | Default | Description |
|---|---|---|
| `providers:` | `{}` | Hash of name => provider options, below. The name is the `:provider` of the login routes and of the `oidc` helper. |
| `session_key:` | `"boto.oidc"` | Session key of the signed-in login. Non-empty String. The pending login of each provider waits under its own key below it. |
| `return_to_default:` | `"/"` | Where a login goes when it has no `return_to`. A path of this site. |
| `rotate_session:` | `true` | `true` renews the session when a login signs in, against session fixation. `false` is warned at boot. Must be a boolean. |
| `retry_interval:` | `30` | Seconds between the retries of a provider that failed to load (internal use). |
| `client_factory:`, `clock:`, `log:` | HTTP client, `Time`, `$stderr` | Factory of the HTTP clients, clock and output of the boot warnings (internal use). |

### Provider options (`issuer` or `issuer_template`)

The options of each OIDC provider. A `nil` means the default. A secret is a String or a lambda, read at start. The options marked "warned" are accepted, but the boot prints a line for each one, and `boto check` lists them with the reason.

| Option | Default | Description |
|---|---|---|
| `issuer:` | `nil` | Issuer; the `iss` of the id_token must be this value. Required unless `issuer_template:`, and it cannot combine with it. |
| `issuer_template:` | `nil` | Issuer with `{tenantid}` once, for multi-tenant providers. Needs a `discovery:` URL. |
| `tenants:` | `nil` | Only with `issuer_template:`: `:any` or a non-empty list of tenant ids. `nil` is the same as `:any` and is warned. |
| `discovery:` | `nil` | Discovery URL (https). `nil` uses the issuer's `/.well-known/openid-configuration`. `false` skips discovery, and then `authorization_endpoint`, `token_endpoint` and `jwks_uri` are required. |
| `discovery_ttl:` | `nil` | Seconds the discovery document is kept, a positive integer. `nil` uses the `max-age` of the response, within 5 minutes to 1 day; an integer is used as it is. |
| `authorization_endpoint:`, `token_endpoint:`, `userinfo_endpoint:`, `jwks_uri:`, `end_session_endpoint:`, `revocation_endpoint:` | `nil` | URL (https) used in place of the one discovery announces. |
| `client_id:` | required | Client id of the application at the provider. |
| `client_secret:` | `nil` | Client secret. |
| `private_key:` | `nil` | Key of the `private_key_jwt` client authentication: an `OpenSSL::PKey` or a lambda that returns one. |
| `private_key_id:` | `nil` | `kid` sent with the `private_key_jwt` assertion. |
| `token_auth:` | `nil` | `:client_secret_basic`, `:client_secret_post`, `:private_key_jwt` or `:none`. `nil` uses the one the discovery announces. `client_secret_*` need `client_secret:`; `private_key_jwt` needs `private_key:`. |
| `redirect_uri:` | required | Callback URL registered at the provider, for example `https://pedidos.loja.com/login/corp/callback`. |
| `post_logout_redirect_uri:` | `nil` | Where the provider sends the browser after the logout. |
| `scopes:` | `%w[openid email profile]` | Scopes requested. `openid` is always requested. |
| `response_mode:` | `:query` | `:query` or `:form_post`. `:form_post` is warned: the callback is a POST, and the state is the only check on it. |
| `pkce:` | `:s256` | `:s256`, `:plain` or `false`. Anything but `:s256` is warned. |
| `nonce:` | `true` | Sends and checks the nonce of the id_token. `false` is warned. |
| `state_ttl:` | `600` | Seconds the login state stays valid. Positive integer. Above 3600 is warned. |
| `params:` | `{}` | Extra parameters of the authorization request. The protocol's own names are refused. |
| `token_params:` | `{}` | Extra parameters of the token request. The protocol's own names are refused. |
| `algorithms:` | `nil` | Algorithms of the id_token: a non-empty list of asymmetric ones (RS, PS, ES or EdDSA). `nil` uses the one the discovery announces. `none` and HS* are refused. |
| `leeway:` | `30` | Seconds of clock tolerance on the id_token. Integer greater than or equal to zero. Above 300 is warned. |
| `max_age:` | `nil` | Non-negative integer, sent as `max_age`: the provider asks for a new login after that many seconds. |
| `check_azp:` | `true` | Checks `azp` when the id_token has more than one audience. `false` is warned. |
| `require_iss_param:` | `nil` | Requires the `iss` in the callback (RFC 9207). `nil` uses the one the discovery announces. `false` is warned. |
| `require_claims:` | `{}` | Claims the id_token must carry: name => value, or a list of accepted values. |
| `claims:` | `{}` | Identity fields (`subject`, `email`, `email_verified`, `name`, `roles`) mapped to a claim name, or to a path of names in nested objects, such as `%w[realm_access roles]`. |
| `userinfo:` | `false` | `true` also reads the userinfo endpoint. |
| `keep_tokens:` | `false` | Keeps the provider's tokens in the session, for `oidc.refresh` and the logout. `true` is warned. |
| `jwks_refresh_interval:` | `60` | Seconds between refreshes of the keys, for an id_token whose `kid` is unknown. |
| `timeout:` | `5` | Seconds per HTTP call to the provider. |
| `max_response_size:` | `1_048_576` | Bytes accepted in a response of the provider. |
| `allow_http:` | `nil` | `true` accepts `http` URLs, and is warned outside `development` and `test`. `nil` accepts `http` only to `localhost`, in `development` and `test`. |

`keep_tokens: true` puts the `access_token`, the `refresh_token` and the `id_token` in the session cookie, which is limited to 4096 bytes. The tokens of a large provider, such as a default Keycloak, overflow it. Turn it on only when you need the tokens, and check the size of the cookie.
{: .warning }

### OAuth 2.0 provider (`oauth2:`)

A provider with an `oauth2:` key is an OAuth 2.0 login without OIDC: no id_token, no discovery and no userinfo. Its options at the top are the same as the OIDC ones above, with these defaults: `scopes: []`, `pkce: :s256`, `response_mode: :query`, `token_auth: :client_secret_basic`, `params: {}`, `token_params: {}`, `state_ttl: 600`, `timeout: 5`, `max_response_size: 1_048_576`, `allow_http: nil`. Required: `client_id:`, `redirect_uri:`, and inside `oauth2:`, `authorize_url:`, `token_url:` and `profile:`.

| Option (inside `oauth2:`) | Default | Description |
|---|---|---|
| `authorize_url:` | required | Authorization URL (https). |
| `token_url:` | required | Token URL (https). |
| `profile:` | required | Subclass of `Boto::OAuth2::Profile` that reads who signed in, through the provider's API. |
| `revocation_url:` | `nil` | Revocation URL (https), used at the logout. |
| `scope_separator:` | `" "` | Separator of the scopes in the authorization request. |
| `token_response:` | `:json` | `:json` or `:form`, the format of the token response. |
| `token_headers:` | `{ "Accept" => "application/json" }` | Headers of the token request. |

## `:oauth2_clients`

**Gem:** `boto-rb-oauth2`. **Scope:** none in the request stack. It has no `call`: it builds each client at start, in each worker, so its secret is read there. `oauth2_token(name)` gives the token of a client, renewed before it expires. With `issuer:`, it needs the `boto-rb-oidc` gem, which reads the token endpoint from the discovery.

```ruby
plugin.use :oauth2_clients, clients: {
  billing: {
    token_url: "https://auth.billing.example/oauth/token", client_id: "pedidos",
    client_secret: -> { plugin.env.fetch("BILLING_SECRET") }, scopes: %w[invoices.read]
  },
  crm: { issuer: "https://login.crm.example", client_id: "pedidos", client_secret: -> { plugin.env.fetch("CRM_SECRET") } }
}
```

| Option | Default | Description |
|---|---|---|
| `clients:` | `{}` | Hash of name => client options, below. |

Each client takes one of `issuer:` (the token endpoint comes from its discovery) or `token_url:` (used as given, with no discovery), not both, and these options:

| Option | Default | Description |
|---|---|---|
| `client_id:` | required | Client id. |
| `client_secret:` | `nil` | Client secret: a String or a lambda, read at start. |
| `private_key:` | `nil` | Key of the `private_key_jwt` client authentication: an `OpenSSL::PKey` or a lambda that returns one. |
| `private_key_id:` | `nil` | `kid` sent with the assertion. |
| `token_auth:` | `:client_secret_basic` | `:client_secret_basic`, `:client_secret_post`, `:private_key_jwt` or `:none`. |
| `scopes:` | `[]` | Scopes requested. |
| `params:` | `{}` | Extra parameters of the token request. |
| `refresh_before:` | `60` | Seconds before the expiry at which the token is renewed. |
| `timeout:` | `5` | Seconds per HTTP call to the token endpoint. |
| `max_response_size:` | `1_048_576` | Bytes accepted in the token response. |
| `allow_http:` | `nil` | As in the `:oidc` provider. |
