---
title: Gems
lang: pt-BR
permalink: /gems/
nav_order: 3.5
has_children: true
has_toc: false
---

# Gems

O Boto é um conjunto de gems pequenas. O core é mínimo, e cada projeto acrescenta só o que usa, declarando a gem no próprio `Gemfile` e rodando `boto bundle`:

```ruby
gem "boto-rb-jobs"
```
{: data-file="apps/pedidos/Gemfile" }

```bash
boto bundle
```

Uma gem do Boto vai sem versão no `Gemfile` do projeto: todas seguem a versão da solution. Para escrever uma gem sua, veja [Estendendo o Boto]({{ '/extending/' | relative_url }}).

## Base

| Gem | O que faz | Documentação |
| --- | --- | --- |
| `boto-rb` | O core: endpoints, roteador, schemas, OpenAPI, SSE, WebSocket e os plugins `:health`, `:openapi` e `:pubsub`. | [Endpoints]({{ '/guide/endpoints/' | relative_url }}) |
| `boto-rb-cli` | O comando `boto`, os geradores e os templates oficiais. | [CLI]({{ '/reference/cli/' | relative_url }}) |

## Web

| Gem | O que faz | Documentação |
| --- | --- | --- |
| `boto-rb-web` | Views com estado, renderizadas no servidor e atualizadas no navegador. | [Web]({{ '/gems/web/' | relative_url }}) |
| `boto-rb-ui` | O kit de UI oficial: botões, campos, tabelas, um diálogo, um select e mais. | [Kit de UI oficial]({{ '/gems/web/ui/' | relative_url }}) |

## Dados e jobs

| Gem | O que faz | Documentação |
| --- | --- | --- |
| `boto-rb-data` | Repositórios, consultas e migrations, em SQLite e PostgreSQL. | [Banco de dados]({{ '/guide/database/' | relative_url }}) |
| `boto-rb-storage` | Armazenamento de arquivos em disco ou memória, com URLs assinadas. | [Upload de arquivos]({{ '/guide/uploads/' | relative_url }}) |
| `boto-rb-storage-s3` | Os serviços S3 e Cloudflare R2 do armazenamento. | [Upload de arquivos]({{ '/guide/uploads/' | relative_url }}) |
| `boto-rb-jobs` | Jobs em segundo plano, horários e lotes, com a fila no banco do projeto. | [Jobs]({{ '/guide/jobs/' | relative_url }}) |
| `boto-rb-redis` | Stores em Redis para o `:rate_limit` e o `:pubsub`. | [Plugins e opções]({{ '/reference/plugins/' | relative_url }}) |

## Segurança

| Gem | O que faz | Documentação |
| --- | --- | --- |
| `boto-rb-security` | `:auth`, `:cors`, `:hosts`, `:rate_limit`, `:sessions`, `:csrf` e `:secure_headers`. | [Autenticação]({{ '/guide/authentication/' | relative_url }}) |
| `boto-rb-oidc` | Login com um provedor OpenID Connect. | [OpenID Connect e OAuth 2.0]({{ '/guide/oidc/' | relative_url }}) |
| `boto-rb-oauth2` | O cliente OAuth 2.0 que a `boto-rb-oidc` usa, e o plugin `:oauth2_clients`. | [OpenID Connect e OAuth 2.0]({{ '/guide/oidc/' | relative_url }}) |

## Operação e documentação

| Gem | O que faz | Documentação |
| --- | --- | --- |
| `boto-rb-telemetry` | Métricas, erros, traces e uma linha de log em JSON por request. | [Telemetria e monitor]({{ '/guide/telemetry/' | relative_url }}) |
| `boto-rb-management-ui` | O painel dos serviços e o monitor. | [Rodando a solution]({{ '/guide/running/' | relative_url }}) |
| `boto-rb-gateway` | Uma porta para todos os serviços da solution, em development. | [Rodando a solution]({{ '/guide/running/' | relative_url }}) |
| `boto-rb-swaggerui` | Swagger UI, embutido na gem. | [OpenAPI e documentação da API]({{ '/guide/openapi/' | relative_url }}) |
| `boto-rb-scalar` | Scalar, uma alternativa ao Swagger UI. | [OpenAPI e documentação da API]({{ '/guide/openapi/' | relative_url }}) |
