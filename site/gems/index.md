---
title: Gems
lang: en
permalink: /gems/
nav_order: 3.5
has_children: true
has_toc: false
---

# Gems

Boto is a set of small gems. The core is minimal, and each project adds only what it uses, by declaring the gem in its own `Gemfile` and running `boto bundle`:

```ruby
gem "boto-rb-jobs"
```
{: data-file="apps/pedidos/Gemfile" }

```bash
boto bundle
```

A Boto gem takes no version in the project's `Gemfile`: all of them follow the version of the solution. To write a gem of your own, see [Extending Boto]({{ '/extending/' | relative_url }}).

## Base

| Gem | What it does | Documentation |
| --- | --- | --- |
| `boto-rb` | The core: endpoints, router, schemas, OpenAPI, SSE, WebSocket and the `:health`, `:openapi` and `:pubsub` plugins. | [Endpoints]({{ '/guide/endpoints/' | relative_url }}) |
| `boto-rb-cli` | The `boto` command, the generators and the official templates. | [CLI]({{ '/reference/cli/' | relative_url }}) |

## Web

| Gem | What it does | Documentation |
| --- | --- | --- |
| `boto-rb-web` | Views with state, rendered on the server and updated in the browser. | [Web]({{ '/gems/web/' | relative_url }}) |
| `boto-rb-ui` | The official UI kit: buttons, fields, tables, a dialog, a select and more. | [Official UI kit]({{ '/gems/web/ui/' | relative_url }}) |

## Data and jobs

| Gem | What it does | Documentation |
| --- | --- | --- |
| `boto-rb-data` | Repositories, queries and migrations, on SQLite and PostgreSQL. | [Database]({{ '/guide/database/' | relative_url }}) |
| `boto-rb-storage` | File storage on the disk or in memory, with signed URLs. | [File uploads]({{ '/guide/uploads/' | relative_url }}) |
| `boto-rb-storage-s3` | The S3 and Cloudflare R2 services of the storage. | [File uploads]({{ '/guide/uploads/' | relative_url }}) |
| `boto-rb-jobs` | Background jobs, schedules and batches, with the queue in the project's database. | [Jobs]({{ '/guide/jobs/' | relative_url }}) |
| `boto-rb-redis` | Redis stores for the `:rate_limit` and the `:pubsub`. | [Plugins and options]({{ '/reference/plugins/' | relative_url }}) |

## Security

| Gem | What it does | Documentation |
| --- | --- | --- |
| `boto-rb-security` | `:auth`, `:cors`, `:hosts`, `:rate_limit`, `:sessions`, `:csrf` and `:secure_headers`. | [Authentication]({{ '/guide/authentication/' | relative_url }}) |
| `boto-rb-oidc` | Login with an OpenID Connect provider. | [OpenID Connect and OAuth 2.0]({{ '/guide/oidc/' | relative_url }}) |
| `boto-rb-oauth2` | The OAuth 2.0 client that `boto-rb-oidc` uses, and the `:oauth2_clients` plugin. | [OpenID Connect and OAuth 2.0]({{ '/guide/oidc/' | relative_url }}) |

## Operation and documentation

| Gem | What it does | Documentation |
| --- | --- | --- |
| `boto-rb-telemetry` | Metrics, errors, traces and a JSON log line per request. | [Telemetry and monitor]({{ '/guide/telemetry/' | relative_url }}) |
| `boto-rb-management-ui` | The panel of the services and the monitor. | [Running the solution]({{ '/guide/running/' | relative_url }}) |
| `boto-rb-gateway` | One port for every service of the solution, in development. | [Running the solution]({{ '/guide/running/' | relative_url }}) |
| `boto-rb-swaggerui` | Swagger UI, embedded in the gem. | [OpenAPI and API documentation]({{ '/guide/openapi/' | relative_url }}) |
| `boto-rb-scalar` | Scalar, an alternative to Swagger UI. | [OpenAPI and API documentation]({{ '/guide/openapi/' | relative_url }}) |
