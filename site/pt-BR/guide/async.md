---
title: Async e concorrência
parent: Guia
lang: pt-BR
permalink: /guide/async/
nav_order: 7
---

# Async e concorrência

Como o Boto atende requests de forma não bloqueante e como fazer IOs em paralelo com `concurrently`.

O Boto é async sem configuração: o Falcon atende cada request numa fiber, e
todo IO de código Ruby comum (banco com `pg`, Redis, `Net::HTTP`, `sleep`)
cede a vez para os outros requests enquanto espera. Não existe `async` nem
`await`: você escreve código sequencial e ele já é não bloqueante.

Para fazer vários IOs ao mesmo tempo dentro de um request, use o
`concurrently`, o equivalente ao `Promise.all`:

```ruby
class Pedidos::Users::Show < Boto::Endpoint
  get "/users/:id"
  param :id, Integer
  returns UserProfileSchema

  def call(id:)
    user, orders = concurrently(
      -> { Pedidos::UserRepository.find!(id) },
      -> { Pedidos::OrderRepository.where(user_id: id, limit: 10) }
    )
    { user:, orders: }
  end
end
```

- **Onde:** em endpoints, operations e middlewares, e como
  `Boto.concurrently` em qualquer lugar.
- **Resultado:** os valores voltam na ordem dos blocos. Se algum levantar, o
  `concurrently` espera os outros terminarem e levanta o primeiro erro pela
  ordem dos blocos.
- **`timeout:`** em segundos: estourado, levanta
  `Boto::Concurrency::Timeout`.
- **Nos testes:** sem o servidor (chamando `call` direto), os blocos rodam em
  sequência, com o mesmo resultado.
- **Dentro de `transaction`:** levanta `Boto::Concurrency::TransactionError`.
  Os blocos usariam outras conexões do pool e gravariam fora da transação.

Código que segura a CPU ou um driver bloqueante trava todos os requests do
processo. Em development, o `boto run` avisa quando o reactor fica bloqueado
por mais de 100 ms, e o `boto check` avisa sobre drivers bloqueantes
conhecidos (`mysql2`: use o `trilogy`).
