---
title: Schemas
parent: Guia
lang: pt-BR
permalink: /guide/schemas/
nav_order: 2
---

# Schemas

Um schema é uma classe que herda de `Boto::Schema`. Ele declara a forma de um valor uma única vez: converte a entrada, serializa a saída e alimenta o documento OpenAPI gerado.

## Declarando um schema

Cada campo é declarado com `field`, um nome e um tipo. Os campos são obrigatórios, a menos que você passe `required: false`.

```ruby
class UserSchema < Boto::Schema
  field :id, Integer
  field :name, String
  field :alt, String, required: false
end
```

## Usando um schema

Os endpoints referem-se a um schema em `body` e em `returns`, da mesma forma que se referem aos tipos dos params.
