---
title: Schemas
parent: Guide
lang: en
permalink: /guide/schemas/
nav_order: 2
---

# Schemas

A schema is a class that inherits from `Boto::Schema`. It declares the shape of a value once: it coerces the input, serializes the output and feeds the generated OpenAPI document.

## Declaring a schema

Each field is declared with `field`, a name and a type. Fields are required unless you pass `required: false`.

```ruby
class UserSchema < Boto::Schema
  field :id, Integer
  field :name, String
  field :alt, String, required: false
end
```

## Using a schema

Endpoints refer to a schema in `body` and `returns`, the same way they refer to the types of their params.
