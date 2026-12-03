---
title: OpenAPI and API documentation
parent: Guide
lang: en
permalink: /guide/openapi/
nav_order: 14
---

# OpenAPI and API documentation

| Where | How |
|---|---|
| **Development** | `boto run` serves the document at `GET /openapi.json`, with no configuration. |
| **File** | `boto openapi pedidos -o openapi.json --api-version 1.4.0` |
| **Production, through the service** | `plugin.use :openapi` and, for the UI, `plugin.use :swagger_ui` |

For the UI, add the gem to the project's `Gemfile`:

```ruby
gem "boto-rb-swaggerui"
```
{: data-file="Gemfile" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :openapi, auth: false   # or protect it with plugin.use :auth, strategy: :basic
  plugin.use :swagger_ui             # GET /docs
  plugin.use :scalar                 # GET /scalar (gem boto-rb-scalar); both can coexist
end
```
{: data-file="config/plugins.rb" }

The browser does not send a bearer token or API key on its own. That is why
`:swagger_ui` only accepts a public document or one protected by `:basic`, and the
boot explains it when the configuration does not work.
{: .warning }

## Scalar

`:scalar` serves the [Scalar](https://github.com/scalar/scalar) API reference
pointing to the document of `:openapi`. The UI is embedded in the gem
[`boto-rb-scalar`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-scalar), so it works offline and
under a strict Content Security Policy: there is no CDN, nor inline script or style.

Add the gem to the solution's `Gemfile` (or the project's that uses it) and run
`boto bundle`:

```ruby
gem "boto-rb-scalar"
```

Declare the plugin after `:openapi`, because the plugins of a group run in the
order of the lines. The only option is `path:` (default `/scalar`), which must
start with `/` and not end with `/`:

```ruby
plugin.use :scalar, path: "/reference"
```

The boot fails with a message when:

- `:openapi` is not on (the page needs the document it serves);
- the document is protected by bearer or API key. The browser does not send these
  credentials, so use `plugin.use :openapi, auth: false` or
  `plugin.use :auth, strategy: :basic`;
- some endpoint uses `GET` on the same path.

The UI respects `SCRIPT_NAME`, so the links work behind the gateway (for
example, `/catalogo/scalar`).

`:scalar` and `:swagger_ui` are independent, each on its own path
(`/scalar` and `/docs`), and can both be on in the same project.

The embedded Scalar comes with external services turned off: telemetry, request
proxy, AI agent and MCP. The UI only calls the API it documents (the "Try it" client
runs in the user's browser, as in Swagger UI).

`vendor/scalar/` holds the `@scalar/api-reference` (MIT), with the version in
`vendor/scalar/VERSION`. The asset URLs carry that version and the gem's, so
their cache is immutable.
