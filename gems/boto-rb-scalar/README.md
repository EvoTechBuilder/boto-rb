# boto-rb-scalar

Scalar API reference for Boto apps. The `:scalar` plugin serves the Scalar UI
next to the API, pointed at the document of the `:openapi` plugin. The UI is
embedded in the gem, so it works offline and under a strict Content Security
Policy: there is no CDN and no inline script or style.

## Installation

Add it to the Gemfile of the solution (or of the project that uses it):

```ruby
gem "boto-rb-scalar"
```

Then run `bundle install`.

## Plugin

Enable it in the project's `config/plugins.rb`, declared after `:openapi`
(the plugins of a group run in the order of their lines):

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :openapi, auth: false
  plugin.use :scalar                   # GET /scalar
end
```

Options:

- `path:` changes where the UI is served (default `/scalar`). It must start
  with `/` and not end with `/`.

```ruby
plugin.use :scalar, path: "/reference"
```

## Rules

Boot fails with a message when:

- `:openapi` is not enabled (the page needs the document it names);
- the document is protected by bearer or API key. A browser cannot send those
  credentials, so use `plugin.use :openapi, auth: false` or `plugin.use :auth, strategy: :basic`;
- an endpoint uses `GET` on the same path.

The UI respects `SCRIPT_NAME`, so links work behind the gateway
(for example `/catalogo/scalar`).

## Coexistence with Swagger UI

`:scalar` and `:swagger_ui` are independent plugins, each on its own path
(`/scalar` and `/docs`), so both can be enabled in the same project.

## What stays off

The vendored Scalar is configured with its outside services disabled:
telemetry, the request proxy, the AI agent and MCP. The UI only calls the API
it documents (the "Try it" client runs in the user's browser, as in Swagger UI).

## Vendored files

`vendor/scalar/` holds `@scalar/api-reference` (MIT), with its version in
`vendor/scalar/VERSION`. The asset URLs include that version and the gem
version, so they are cached as immutable.
