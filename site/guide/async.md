---
title: Async and concurrency
parent: Guide
lang: en
permalink: /guide/async/
nav_order: 7
---

# Async and concurrency

How Boto serves requests without blocking, and how to run IO in parallel with `concurrently`.

Boto is async without configuration: Falcon serves each request in a fiber, and
all IO in ordinary Ruby code (a database with `pg`, Redis, `Net::HTTP`, `sleep`)
yields to the other requests while it waits. There is no `async` or `await`:
you write sequential code and it is already non-blocking.

To run several IOs at the same time within a request, use
`concurrently`, the equivalent of `Promise.all`:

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

- **Where:** in endpoints, operations and middlewares, and as
  `Boto.concurrently` anywhere.
- **Result:** the values come back in the order of the blocks. If any of them raises,
  `concurrently` waits for the others to finish and raises the first error by the
  order of the blocks.
- **`timeout:`** in seconds: when exceeded, it raises `Boto::Concurrency::Timeout`.
- **In tests:** without the server (calling `call` directly), the blocks run in
  sequence, with the same result.
- **Inside `transaction`:** raises `Boto::Concurrency::TransactionError`.
  The blocks would use other connections from the pool and write outside the transaction.

Code that holds the CPU or a blocking driver stalls every request in the
process. In development, `boto run` warns when the reactor is blocked
for more than 100 ms, and `boto check` warns about known blocking drivers
(`mysql2`: use `trilogy`).
