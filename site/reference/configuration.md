---
title: config/app.rb
parent: Reference
lang: en
permalink: /reference/configuration/
nav_order: 3
---

# config/app.rb

`config/app.rb` declares the project configuration that applies in all environments, inside `Boto.configure`. The block receives the `app` object, with the methods on this page. Each method only exists inside that block.

```ruby
# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.api_version :v1, deprecated: true, sunset: "2027-06-30"
  app.api_version :v2
  app.middleware [Pedidos::Middlewares::RequestId, Pedidos::Middlewares::Timing]
  app.uploads max_size: 20 * 1024 * 1024
  app.streams heartbeat: 15, max_connections: 1_000
end
```

The `config/environments/<env>/app.rb` loads afterwards and can change the options for that environment. A method that only accepts one declaration (`api_version`, `file_type`, `file_types`) refuses a second one with the same name. `uploads`, `streams` and `sockets` replace or merge what was already declared.

## `app.api_version`

```ruby
app.api_version(name, deprecated: false, sunset: nil)
```

Declares an API version. The endpoints in `src/endpoints/vN/` answer on `/vN/...`, and each version gets its own `/openapi/vN.json`.

| Option | Default | Description |
|---|---|---|
| `name` | required | Name in the `vN` format, with N an integer greater than or equal to 1 (`v1`, `v2`). |
| `deprecated:` | `false` | Marks the version as deprecated, with the `Deprecation` and `Sunset` headers. |
| `sunset:` | `nil` | ISO 8601 date (`"YYYY-MM-DD"`) on which the version goes offline. Only applies with `deprecated: true`. |

Each version is declared once: repeating the name raises an error.

## `app.middleware`

```ruby
app.middleware(classes)
```

Registers the project's middlewares. `classes` is a non-empty Array of classes that inherit from `Boto::Middleware`, and the same class cannot appear twice. Runs in the order of the array (the first is the outermost), after the global plugins and before routing.

| Option | Default | Description |
|---|---|---|
| `classes` | none | Array of `Boto::Middleware` subclasses. |

A middleware that belongs to only one endpoint does not go here: it is `middleware A, **options` inside the endpoint.

## `app.uploads`

```ruby
app.uploads(max_size:)
```

Sets the largest body accepted, in bytes, for the endpoints with `Boto::FormFile`. Later declarations (the `environments/<env>/app.rb`) replace the previous one.

| Option | Default | Description |
|---|---|---|
| `max_size:` | `10 * 1024 * 1024` (10 MiB) | Maximum body size, in bytes. Positive integer, and it cannot exceed the Rack multipart limit. |

## `app.file_type`

```ruby
app.file_type(mime, signature: nil, offset: 0, check: nil, extensions: [])
```

Declares a MIME type that `marcel` does not know. Detection uses the bytes of the file, and the declaration needs exactly one of the two ways to check: `signature:` or `check:`.

| Option | Default | Description |
|---|---|---|
| `mime` | required | Type in the `type/subtype` format, for example `application/x-legacy`. |
| `signature:` | `nil` | Non-empty String that must be in the file's bytes, starting at `offset:`. |
| `offset:` | `0` | Position, in bytes, where the `signature:` starts. Integer greater than or equal to zero. |
| `check:` | `nil` | Callable that receives the file's IO and returns true or false. |
| `extensions:` | `[]` | Extensions accepted for the type, without the dot. |

Repeating the same `mime` raises an error.

```ruby
app.file_type "application/x-rh-export", signature: "RHX1", extensions: %w[rhx]
app.file_type "application/x-legacy", check: ->(io) { io.read(4) == "LGC1" }
```

## `app.file_types`

```ruby
app.file_types(name, types)
```

Declares a named set of types, used in the upload field. The types can be Strings or wildcards, such as `image/*`, and they are checked when the type registry is built: a set with an unknown type fails at boot.

| Option | Default | Description |
|---|---|---|
| `name` | required | Symbol with the set's name. Repeating the name raises an error. |
| `types` | required | Array of MIME types, with or without wildcards. |

```ruby
app.file_types :gallery, app.env.fetch("GALLERY_TYPES", "image/png,image/jpeg").split(",")
```

## `app.streams`

```ruby
app.streams(**options)
```

Adjusts the project's server-sent events and the limits its WebSockets share. With no options, returns the current settings. With options, changes only the ones you name; the others keep the value they already had. A refused call changes nothing.

| Option | Default | Description |
|---|---|---|
| `heartbeat:` | `15` | Seconds between the heartbeats of each stream. Positive number. |
| `max_duration:` | `3600` | Maximum duration of a stream, in seconds. Positive number. |
| `max_connections:` | `1000` | Streams open at the same time in the process. Positive integer. Above that, responds `503`. |
| `max_per_client:` | `20` | Streams open per principal or client IP. Positive integer, which cannot exceed `max_connections:`. Above that, responds `429` with `Retry-After`. |
| `queue_size:` | `100` | Events in each client's queue. Positive integer. A client that does not read fills the queue and is disconnected. |

```ruby
app.streams heartbeat: 15, max_duration: 3600, max_connections: 1_000, max_per_client: 20, queue_size: 100
```

## `app.sockets`

```ruby
app.sockets(**options)
```

Adjusts the project's WebSockets. With no options, returns the current settings. With options, changes only the ones you name. The heartbeat, the durations and the connection limits come from `app.streams`, and both kinds share the slots.

| Option | Default | Description |
|---|---|---|
| `origins:` | `[]` | Origins that may connect besides the API's own, as `scheme://host[:port]`. `"*"` is refused. |
| `max_message_size:` | `65536` | Largest message of a client, in bytes. Positive integer. Above that, closes with `1009`. |
| `messages_per_second:` | `50` | Messages a client may send per second. Positive integer. The message over the limit waits for the next second; more than 10 times that in frames closes with `1008`. |

```ruby
app.sockets origins: %w[https://painel.loja.com], max_message_size: 64 * 1024, messages_per_second: 50
```

## `app.trusted_proxies`

```ruby
app.trusted_proxies(list)
```

Declares the proxies whose `X-Forwarded-For` counts for the client IP of the whole project. The header is read only when the direct peer is in the list. The `:rate_limit`, the SSE streams, the `:telemetry` and the `Basic` throttle all use this rule, unless a plugin gives its own `trusted_proxies:`, which then wins.

| Option | Default | Description |
|---|---|---|
| `list` | the loopback, private and link-local networks (`Boto::ClientIp::PRIVATE_NETWORKS`) | Array of IP addresses or CIDR ranges, as Strings or `IPAddr`. Anything else is refused. An empty Array trusts no proxy. |

```ruby
# apps/painel/config/app.rb
Boto.configure do |app|
  app.trusted_proxies Boto::ClientIp::PRIVATE_NETWORKS + %w[100.64.0.0/10]
end
```
{: data-file="apps/painel/config/app.rb" }

Put the exact CIDR of the ingress here when you know it: a client on the private network could otherwise choose the IP that the rate limit counts.

## `app.web`

```ruby
app.web(**options)
```

Adjusts the settings of `boto-rb-web` for the project (the views and components). The `require "boto/web"` at the top of `config/app.rb`, which the web template writes, loads the gem before the views. With no options, returns the current settings. With options, changes only the ones you name; the others keep the value they already had. The options are checked at boot: an unknown option or an invalid value stops the project from starting.

| Option | Default | Description |
|---|---|---|
| `snapshot_ttl:` | `43200` (12 hours) | Seconds that a view's snapshot stays valid. Positive Integer. Each response brings a new snapshot, so a page in use does not expire; only one left idle does. |
| `transport:` | `:http` | How the browser talks to the views: actions by `POST` and live updates by SSE. `:http` is the only value for now; the option is reserved for a WebSocket transport. |

```ruby
app.web snapshot_ttl: 6 * 60 * 60
```

## `app.env` and `app.env_name`

- `app.env`: the project's boot variables (those of the process and those of the `.env*` files). Use `app.env.fetch("NAME", "default")` to read a variable with a default value.
- `app.env_name`: the name of the environment the project starts in (`development`, `production`, and so on).

## Outside `config/app.rb`

- Plugins (`plugin.use`) live in `config/plugins.rb`, not here. `app.use` was removed in 1.0.
- `app.plugin(:name)` returns a running plugin (for example, `app.plugin(:auth).issue_token`). It is not a configuration: it only works after boot.

## `plugin.use`, `plugin.rack` and `plugin.remove`

Inside `Boto::Plugin.configure`, in `config/plugins.rb` and in the environment files:

```ruby
plugin.use(name, **options)                              # => Declarations
plugin.rack(middleware_class, *args, **options, &block)  # => Declarations
plugin.remove(name_or_class)                             # a plugin name or a middleware class
```

- `plugin.rack` adds a Rack 3 middleware to the plugin stack, on its line. Boto calls `middleware_class.new(app, *args, **options, &block)` once, at boot. It is always global (before routing). See [Rack middleware]({{ '/guide/plugins/#rack-middleware' | relative_url }}).
- `plugin.remove` accepts the plugin's name or, for a `plugin.rack`, the middleware's class.
