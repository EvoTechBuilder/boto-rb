---
title: OpenAPI e documentação da API
parent: Guia
lang: pt-BR
permalink: /guide/openapi/
nav_order: 14
---

# OpenAPI e documentação da API

| Onde | Como |
|---|---|
| **Development** | O `boto run` serve o documento em `GET /openapi.json`, sem configuração. |
| **Arquivo** | `boto openapi pedidos -o openapi.json --api-version 1.4.0` |
| **Produção, pelo serviço** | `plugin.use :openapi` e, para a UI, `plugin.use :swagger_ui` |

Para a UI, adicione a gem no `Gemfile` do projeto:

```ruby
gem "boto-rb-swaggerui"
```
{: data-file="Gemfile" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :openapi, auth: false   # ou proteja com plugin.use :auth, strategy: :basic
  plugin.use :swagger_ui             # GET /docs
  plugin.use :scalar                 # GET /scalar (gem boto-rb-scalar); os dois podem conviver
end
```
{: data-file="config/plugins.rb" }

O navegador não envia bearer token nem API key sozinho. Por isso o
`:swagger_ui` só aceita um documento público ou protegido por `:basic`, e o
boot explica isso quando a configuração não serve.
{: .warning }

## Scalar

O `:scalar` serve a referência da API da [Scalar](https://github.com/scalar/scalar)
apontada para o documento do `:openapi`. A UI vem embutida na gem
[`boto-rb-scalar`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-scalar), então funciona offline e
sob uma Content Security Policy restrita: não há CDN, nem script ou estilo inline.

Adicione a gem no `Gemfile` da solution (ou do projeto que usa) e rode
`boto bundle`:

```ruby
gem "boto-rb-scalar"
```

Declare o plugin depois do `:openapi`, porque os plugins de um grupo rodam na
ordem das linhas. A única opção é `path:` (padrão `/scalar`), que precisa
começar com `/` e não terminar com `/`:

```ruby
plugin.use :scalar, path: "/reference"
```

O boot falha com uma mensagem quando:

- o `:openapi` não está ligado (a página precisa do documento que ele serve);
- o documento é protegido por bearer ou API key. O navegador não envia essas
  credenciais, então use `plugin.use :openapi, auth: false` ou
  `plugin.use :auth, strategy: :basic`;
- algum endpoint usa `GET` no mesmo caminho.

A UI respeita o `SCRIPT_NAME`, então os links funcionam atrás do gateway (por
exemplo, `/catalogo/scalar`).

O `:scalar` e o `:swagger_ui` são independentes, cada um no seu caminho
(`/scalar` e `/docs`), e podem ficar ligados no mesmo projeto.

O Scalar embutido vem com os serviços externos desligados: telemetria, proxy de
requests, agente de IA e MCP. A UI só chama a API que ela documenta (o cliente
"Try it" roda no navegador do usuário, como no Swagger UI).

`vendor/scalar/` guarda o `@scalar/api-reference` (MIT), com a versão em
`vendor/scalar/VERSION`. As URLs dos assets levam essa versão e a da gem, então
o cache delas é imutável.
