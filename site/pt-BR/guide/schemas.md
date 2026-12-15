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
  field :credit, BigDecimal, precision: 10, scale: 2
  field :tags, [String], required: false
  field :address, Pedidos::AddressSchema, required: false
end
```
{: data-file="apps/pedidos/src/schemas/user_schema.rb" }

| | |
|---|---|
| **Tipos** | `String`, `Integer`, `Float`, `BigDecimal`, `Boto::Boolean`, `Date`, `Time`, `Boto::LocalTime` (uma hora no fuso da aplicação, veja [Datas e fusos]({{ '/guide/time-zones/' | relative_url }})), listas (`[Tipo]`) e outros schemas. |
| **Restrições** | `min:` e `max:` (valor, tamanho do texto ou número de itens), `enum:`, `pattern:` (sempre ancorado com `\A` e `\z`), `precision:` e `scale:` (só `BigDecimal`) e `required: false`. |
| **Usos** | Validar a entrada (`body`), serializar a saída (`returns`) e gerar os componentes do OpenAPI. |

## Decimais

O `BigDecimal` trafega como string, para o cliente não perder precisão num float.
`precision:` é o total de dígitos e `scale:`, quantos deles ficam depois da vírgula, no
mesmo sentido do SQL e do `Boto::Model`:

```ruby
field :price, BigDecimal, precision: 10, scale: 2
```

- **Validação:** depois da coerção, um valor com casas decimais a mais ou dígitos a mais
  antes da vírgula é um 422, nunca arredondado: `"1.234"` responde
  `{"param": "price", "message": "must have at most 2 decimal places"}`. Zeros à direita não
  contam (`"10.50"` é `10.5`).
- **Opções:** `scale:` sem `precision:` é erro; `precision:` sem `scale:` vale `scale: 0`.
  Valem também no `param`.
- **OpenAPI:** o campo ganha o `pattern` equivalente (`^-?\d{1,8}(\.\d{1,2})?$`) e as
  extensões `x-boto-precision` e `x-boto-scale`.
