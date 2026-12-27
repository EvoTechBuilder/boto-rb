<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/assets/boto-logo-dark.svg">
  <img src="site/assets/boto-logo.svg" alt="Boto" height="72">
</picture>

**A Ruby framework for APIs and microservices, organized in solutions.**

[![Gem](https://img.shields.io/gem/v/boto-rb-cli?label=boto-rb-cli&color=cc342d)](https://rubygems.org/gems/boto-rb-cli)
[![CI](https://github.com/EvoTechBuilder/boto-rb/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/EvoTechBuilder/boto-rb/actions/workflows/ci.yml)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.4-cc342d)](https://www.ruby-lang.org/)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Documentation](https://evotechbuilder.github.io/boto-rb/) ·
[Documentação em português](https://evotechbuilder.github.io/boto-rb/pt-BR/) ·
[Changelog](CHANGELOG.md)

</div>

---

Boto organizes a Ruby system into **isolated projects** (APIs, libraries and
frontends) inside one **solution**, with explicit references between them. In
development the whole solution runs in one process. In production each service
runs on its own, with no code changes.

```bash
gem install boto-rb-cli
boto new store && cd store
bin/setup
bin/boto add webapi sales
bin/dev
```

Requires [Ruby](https://www.ruby-lang.org/) **3.4** or newer. The
[Getting started](https://evotechbuilder.github.io/boto-rb/getting-started/)
tutorial builds a full solution step by step.

## Why Boto

| | |
|---|---|
| **One solution, many projects** | The `Botofile` declares the projects and who references whom. |
| **Real isolation** | A project only sees the code of the projects it references; `boto check` reports any violation. |
| **One process in dev, services in production** | `boto run` starts the whole solution in one process; `boto deploy` runs each service alone. |
| **Contracts declared once** | The same schema validates input, serializes output and generates the OpenAPI document and a typed TypeScript client. |
| **Performance** | [Rack 3](https://github.com/rack/rack), [Falcon](https://github.com/socketry/falcon) (async, fibers), a radix router compiled at boot and few allocations per request. CI compares against Roda and Sinatra and fails on regressions ([benchmarks](benchmarks/README.md)). |

## Documentation

- [Getting started](https://evotechbuilder.github.io/boto-rb/getting-started/): build a store with a library, an API, a React frontend and a gateway.
- [Guide](https://evotechbuilder.github.io/boto-rb/guide/): endpoints, schemas, database, plugins, authentication, telemetry, deploy and more.
- [Reference](https://evotechbuilder.github.io/boto-rb/reference/): every CLI command, plugin option and environment variable.
- [Extending Boto](https://evotechbuilder.github.io/boto-rb/extending/): plugins and templates as gems.
- [Examples](examples/): complete solutions you can run, one folder each.

## Gems

| Gem | Contents |
|---|---|
| [`boto-rb`](https://rubygems.org/gems/boto-rb) | Core: endpoints, router, params, schemas, OpenAPI, Botofile, isolation, and the `:health`, `:openapi` and `:pubsub` plugins. |
| [`boto-rb-cli`](https://rubygems.org/gems/boto-rb-cli) | The `boto` command and the official templates. |
| [`boto-rb-security`](https://rubygems.org/gems/boto-rb-security) | `:hosts`, `:cors`, `:auth` and `:rate_limit`. |
| [`boto-rb-redis`](https://rubygems.org/gems/boto-rb-redis) | Redis stores for `:rate_limit` and pub/sub. |
| [`boto-rb-data`](gems/boto-rb-data) | `Boto::Repository`, the `:database` plugin and migrations, on Sequel. |
| [`boto-rb-swaggerui`](gems/boto-rb-swaggerui) | The `:swagger_ui` plugin. |
| [`boto-rb-scalar`](gems/boto-rb-scalar) | The `:scalar` plugin. |
| [`boto-rb-telemetry`](gems/boto-rb-telemetry) | The `:telemetry` plugin: metrics, errors, traces and a JSON log line per request. |
| [`boto-rb-gateway`](gems/boto-rb-gateway) | The `gateway` template and the `:gateway` plugin: one port for the solution's services in development. |
| [`boto-rb-management-ui`](gems/boto-rb-management-ui) | The panel of the services and the monitor: beside `boto run` in development, its own service in production. |
| [`boto-rb-web`](gems/boto-rb-web) | Views with state, rendered on the server and updated in the browser: the `web` template. |
| [`boto-rb-ui`](gems/boto-rb-ui) | The official UI kit: `ui-*` classes, the `ui-dialog` and `ui-select` components, and CSS tokens with a dark theme. |

The Ruby module is always `Boto` and the executable is `boto`. The gems are
named `boto-rb-*` because `boto` was already taken on RubyGems.

## Contributing

```bash
git clone https://github.com/EvoTechBuilder/boto-rb.git
cd boto-rb
bundle install
bundle exec rake test   # every gem's suite
```

Commits follow [Conventional Commits](https://www.conventionalcommits.org/),
larger changes start with a proposal in [docs/proposals/](docs/proposals), and
versions follow [Semantic Versioning](https://semver.org/). The documentation
site lives in [site/](site).

## License

Released under the [MIT](LICENSE) license. The Swagger UI bundled in
`boto-rb-swaggerui` keeps its own
[Apache-2.0](gems/boto-rb-swaggerui/vendor/swagger-ui/LICENSE) license.
