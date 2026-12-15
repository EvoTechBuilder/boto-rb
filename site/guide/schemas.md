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
  field :credit, BigDecimal, precision: 10, scale: 2
  field :tags, [String], required: false
  field :address, Pedidos::AddressSchema, required: false
end
```
{: data-file="apps/pedidos/src/schemas/user_schema.rb" }

| | |
|---|---|
| **Types** | `String`, `Integer`, `Float`, `BigDecimal`, `Boto::Boolean`, `Date`, `Time`, `Boto::LocalTime` (a time in the application's time zone, see [Dates and time zones]({{ '/guide/time-zones/' | relative_url }})), lists (`[Type]`) and other schemas. |
| **Constraints** | `min:` and `max:` (value, text length or number of items), `enum:`, `pattern:` (always anchored with `\A` and `\z`), `precision:` and `scale:` (only `BigDecimal`) and `required: false`. |
| **Uses** | Validate the input (`body`), serialize the output (`returns`) and generate the OpenAPI components. |

## Decimals

`BigDecimal` travels as a string, so clients never lose precision to a binary float.
`precision:` is the total number of digits and `scale:` how many of them come after the
decimal point, the same meaning as in SQL and in `Boto::Model`:

```ruby
field :price, BigDecimal, precision: 10, scale: 2
```

- **Validation:** after coercion, a value with more decimal places or more digits before the
  decimal point is a 422, never rounded: `"1.234"` answers
  `{"param": "price", "message": "must have at most 2 decimal places"}`. Trailing zeros do
  not count (`"10.50"` is `10.5`).
- **Options:** `scale:` without `precision:` is an error; `precision:` without `scale:` means
  `scale: 0`. They work in `param` too.
- **OpenAPI:** the field gains the matching `pattern` (`^-?\d{1,8}(\.\d{1,2})?$`) and the
  extensions `x-boto-precision` and `x-boto-scale`.
