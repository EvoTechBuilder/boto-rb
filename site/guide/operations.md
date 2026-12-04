---
title: Operations
parent: Guide
lang: en
permalink: /guide/operations/
nav_order: 6
---

# Operations

How to write business rules in `src/operations/` and handle the success and failure of the result.

Business rules go in `src/operations/`, as subclasses of
`Boto::Operation`. The operation is called with `.call`, which always returns a
`Boto::Operation::Result`:

```ruby
class Catalogo::CreateProduct < Boto::Operation
  def initialize(input, repository: Catalogo::Products)
    super(input)
    @repository = repository
  end

  def call
    return failure(:conflict, "a product named #{input.name} already exists") if @repository.exists?(input.name)

    @repository.create(input)              # a plain return value becomes success(...)
  end
end
```
{: data-file="apps/catalogo/src/operations/create_product.rb" }

```ruby
result = Catalogo::CreateProduct.call(input)
result.success?          # true or false
result.value             # the value, on success
result.failure.code      # :conflict, on failure
result.value!            # the value, or raises Boto::Operation::FailedError
```

- **Implicit success, explicit failure:** any return value becomes a success, and only
  `failure(:code, "message", **details)` is a failure. Exceptions remain exceptions (a bug
  becomes a `500`).
- **`new` is private:** the only entry point is `.call`, with a new instance per call.
  Dependencies come in through `initialize`, which makes testing easier.
- **In the endpoint:** returning the `Result` is enough. Success follows `returns` and
  `status`, and a failure becomes problem+json with the status of its code, plus the
  `code` field in the response. The `details` never go to the client.

  ```ruby
  def call(body:) = Catalogo::CreateProduct.call(body)
  ```

  | `code` | Status |
  |---|---|
  | `:not_found` | 404 |
  | `:conflict` | 409 |
  | `:unauthorized` | 401 |
  | `:forbidden` | 403 |
  | `:invalid` and any other | 422 |
