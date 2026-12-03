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
| `timeout:` | `1` | Limit, in seconds, for the `/health/ready` checks. Must be positive. |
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

Authenticates each request with a strategy and stores the `principal` in the env. Without a principal, responds `401`. The strategy is chosen in `strategy:`: `:basic`, `:bearer`, `:api_key`, `:jwt` and `:signature`, or a subclass of `Boto::Authentication` from the project itself, which overrides `authenticate`.

```ruby
plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
plugin.use :auth, strategy: :basic, credentials: -> { { "admin" => plugin.env.fetch("ADMIN_PASSWORD") } }
plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```

| Option | Default | Description |
|---|---|---|
| `strategy:` | required | `:basic`, `:bearer`, `:api_key`, `:jwt`, `:signature`, or a subclass of `Boto::Authentication`. |

The other options are passed to the strategy. Secrets accept a value or a callable, read at boot.

### `:basic` strategy

| Option | Default | Description |
|---|---|---|
| `credentials:` | required, unless the subclass overrides `authenticate` | Hash `user => password`, or a callable that returns one, not empty. |
| `realm:` | `"Boto"` | Realm of the `WWW-Authenticate` header. |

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

Validates the signature, `exp`, and `iss` and `aud` when given. The `none` algorithm is refused. With `secret:`, the project also issues tokens with `app.plugin(:auth).issue_token`.

| Option | Default | Description |
|---|---|---|
| `algorithms:` | required | Non-empty array of Strings, for example `%w[HS256]`. |
| `secret:` | — | HMAC secret. Use `secret:` or `public_key:`, exactly one. |
| `public_key:` | — | Public key used for verification. Does not issue tokens. |
| `issuer:` | `nil` | If given, the token must have this `iss`. |
| `audience:` | `nil` | If given, the token must have this `aud`. |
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

Fixed window per key, in memory by default. With a shared `store:`, such as the one from `boto-rb-redis`, the count applies across processes.

```ruby
plugin.use :rate_limit, limit: 300, period: 60
plugin.use :rate_limit, limit: 100, period: 60, key: ->(env) { env["boto.principal"]&.id || "anon" }
```

| Option | Default | Description |
|---|---|---|
| `limit:` | required | Requests allowed in each window. Positive integer. |
| `period:` | required | Window size, in seconds. Positive integer. |
| `key:` | `nil` | Callable that receives the env and returns the key. `nil` uses the client's IP. |
| `trusted_proxies:` | `[]` | IPs or CIDR networks of trusted proxies. `X-Forwarded-For` only counts when the direct peer is one of them. Empty, no proxy is trusted. |
| `store:` | `nil` | Object that responds to `increment(key, period)`. `nil` uses the in-memory store. |
| `max_keys:` | `100_000` | Maximum number of keys in the in-memory store. Does not combine with `store:`. |
| `clock:` | monotonic | Clock of the in-memory store (internal use). |

## `:database`

**Gem:** `boto-rb-data`. Has no `call`: only a lifecycle (connects on start, closes on stop), so it does not join the request stack. In `/health/ready`, runs a connection test.

Reads the project's `config/database.yml`, with no options. Without that file (and without the deprecated `url:`), the plugin does not start. With the `pool:` option, the value passed wins over the one in the file.

```ruby
plugin.use :database
plugin.use :database, pool: 10
```

| Option | Default | Description |
|---|---|---|
| `pool:` | `nil`: the one in `config/database.yml`, or `5` | Connections in the pool. Positive integer. |
| `logger:` | `nil` | Sequel logger, for the executed SQL. |
| `url:` | — | **Deprecated.** Accepts a URL or a callable. Warns at boot and wins over `config/database.yml`. Move the URL to the file. |
| `warn_output:` | `$stderr` | Where the warning for the deprecated `url:` goes (internal use). |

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

## `:telemetry`

**Gem:** `boto-rb-telemetry`. **Scope:** global. Preferably right after `:health`.

The monitoring agent: counts requests per route and status, operations, grouped errors, sampled traces, N+1 and runtime. Sends the batches to the gateway (`BOTO_MONITOR_URL`, with `BOTO_MONITOR_TOKEN`), or to the gateway in the same process in `development`. Without a destination and without `log:`, requests pass straight through.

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

**Gem:** `boto-rb-gateway`. **Scope:** global. A `gateway` project mounts the services of its refs, and in `production` it only receives and stores the monitor. It does not route traffic in `production`: the ingress does the routing.

```ruby
plugin.use :health
plugin.use :gateway, retention: { metrics: 7, traces: 3 }
plugin.use :gateway, prefixes: { "users" => "/contas" }
```

| Option | Default | Description |
|---|---|---|
| `prefixes:` | `{}` | Hash `service => prefix`, with the prefix each service appears under in the gateway. Without an entry, the project name is used. |
| `panel:` | `nil` | Enables the `/_boto` panel. `nil` enables it in `development` and `production`, and leaves it off in the other environments. `true` or `false` force it. |
| `retention:` | `{ metrics: 7, traces: 3 }` | Days of retention for metrics and traces, in `production`. Only the keys `metrics:` and `traces:`, with positive integers. |
| `public_ingest:` | `false` | Allows `POST /_boto/ingest` for a batch forwarded by a public proxy. Without it, the gateway refuses with `403`. |

In `production`, the gateway requires the project's `:auth` to protect the panel, the `BOTO_MONITOR_TOKEN` variable in the gateway's environment, and a database in `config/database.yml`, where the monitor is stored. Without them, the boot fails.
