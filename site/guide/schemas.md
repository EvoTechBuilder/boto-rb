---
title: Schemas
parent: Guide
lang: en
permalink: /guide/schemas/
nav_order: 4
---

# Schemas

The input and output contracts of an endpoint: types, constraints and how each schema becomes the OpenAPI.

```ruby
class Pedidos::UserSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 80
  field :email, String, pattern: /\A[^@\s]+@[^@\s]+\z/
  field :role, String, enum: %w[admin customer]
  field :tags, [String], required: false
  field :address, Pedidos::AddressSchema, required: false
end
```
{: data-file="apps/pedidos/src/schemas/user_schema.rb" }

| | |
|---|---|
| **Types** | `String`, `Integer`, `Float`, `Boto::Boolean`, `Date`, `Time`, lists (`[Type]`) and other schemas. |
| **Constraints** | `min:` and `max:` (value, text length or number of items), `enum:`, `pattern:` (always anchored with `\A` and `\z`) and `required: false`. |
| **Uses** | Validate the input (`body`), serialize the output (`returns`) and generate the OpenAPI components. |
