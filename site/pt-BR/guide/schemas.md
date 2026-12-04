---
title: Schemas
parent: Guia
lang: pt-BR
permalink: /guide/schemas/
nav_order: 4
---

# Schemas

Os contratos de entrada e saída de um endpoint: tipos, restrições e como cada schema vira o OpenAPI.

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
| **Tipos** | `String`, `Integer`, `Float`, `Boto::Boolean`, `Date`, `Time`, listas (`[Tipo]`) e outros schemas. |
| **Restrições** | `min:` e `max:` (valor, tamanho do texto ou número de itens), `enum:`, `pattern:` (sempre ancorado com `\A` e `\z`) e `required: false`. |
| **Usos** | Validar a entrada (`body`), serializar a saída (`returns`) e gerar os componentes do OpenAPI. |
