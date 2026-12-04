---
title: Middlewares
parent: Guia
lang: pt-BR
permalink: /guide/middlewares/
nav_order: 13
---

# Middlewares

Para código próprio que roda em volta do request (request id, timing,
auditoria), sem escrever um plugin, herde de `Boto::Middleware`. É um
middleware Rack comum: recebe o `env`, segue com `call_next(env)` e devolve a
tripla `[status, headers, body]`.

```ruby
class Pedidos::Middlewares::RequestId < Boto::Middleware
  def call(env)
    id = env["HTTP_X_REQUEST_ID"] ||= SecureRandom.uuid
    status, headers, body = call_next(env)
    [status, headers.merge("x-request-id" => id), body]
  end
end
```
{: data-file="apps/pedidos/src/middlewares/request_id.rb" }

```ruby
Boto.configure do |app|
  app.middleware [Pedidos::Middlewares::RequestId, Pedidos::Middlewares::Timing]
end
```
{: data-file="apps/pedidos/config/app.rb" }

```ruby
class Pedidos::Orders::Create < Boto::Endpoint
  post "/orders"
  middleware Pedidos::Middlewares::Audit, action: "create_order"
  # ...
end
```
{: data-file="apps/pedidos/src/endpoints/orders/create.rb" }

- `app.middleware` recebe um array e roda os middlewares na ordem dele: o
  primeiro vê o request primeiro e a resposta por último. Uma nova chamada em
  `config/environments/<env>/app.rb` acrescenta no fim.
- Os do projeto rodam depois dos plugins globais e antes do roteamento, então
  valem também para `404` e `405`. Os do endpoint rodam depois do `:auth` e do
  `:rate_limit`, e enxergam `env["boto.path_params"]` e `env["boto.principal"]`.
- Opções vão para o `configure` privado, validado no boot. `request(env)`
  devolve um `Rack::Request` sobre o `env`.
- `call_next(env)` sempre devolve a tripla, também quando algo mais para dentro
  falha: um `not_found`, um `422` do schema, um `Boto::Error` levantado por
  outro middleware ou plugin, ou um erro inesperado (`500`, logado uma vez)
  chegam já como resposta. O mesmo vale para o `app.call(env)` dos plugins,
  então o `:cors` põe os headers também nas respostas de erro.
- Sem `call_next`, o request para ali: devolva uma tripla própria ou levante
  um `Boto::Error`, que vira resposta JSON como em qualquer endpoint.
- A mesma instância atende todos os requests: não guarde estado do request
  em variáveis de instância.
- Os arquivos de `src/middlewares/` carregam sob `Pedidos::Middlewares` (0.29).
  Referências ao nome antigo (`Pedidos::RequestId`) funcionam com aviso até a
  1.0, mas a classe do arquivo precisa ter o nome novo; senão o boot falha e
  diz a correção. O `boto check` aponta os arquivos antes de atualizar.
