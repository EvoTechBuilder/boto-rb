---
title: Consultas
parent: Guia
lang: pt-BR
permalink: /guide/queries/
nav_order: 9.5
---

# Consultas

Dentro de um repositório, o `query` devolve um builder da tabela do
repositório (`Boto::Orm::Query`). Cada passo devolve um builder novo e deixa o
anterior como estava, então um builder parcial pode ser guardado e
reaproveitado sem um filtro vazar para o outro. Nada vai ao banco até um
método final.

```ruby
class Tasks::CardRepository < Boto::Repository
  entity Tasks::Card
  table :cards

  # ILIKE is case-insensitive on SQLite and Postgres. The builder escapes % and _ in the text, so they match themselves.
  def search(board_id:, text:, column_id: nil)
    scope = query.where(board_id:)
    scope = scope.where(column_id:) if column_id
    scope.where(query[:title].contains(text) | query[:description].contains(text)).order(:position, :id).all
  end
end
```
{: data-file="apps/tasks/src/repositories/card_repository.rb" }

- **As colunas são conferidas** contra a entidade, como no `where`: um nome que
  a entidade não tem levanta antes de qualquer SQL.
- **Os valores sempre vão como bind**, nunca dentro do SQL.
- **O `query` não recebe bloco:** `query { |dataset| ... }` levanta
  `ArgumentError` (veja [Migrando para a 3.0]({{ '/guide/upgrading-to-3/' | relative_url }})).

## Passos

| Método | SQL |
|---|---|
| `where(field: value)` | `=`; um Array vira `IN`, um Range `BETWEEN` ou `>=`, `nil` `IS NULL` |
| `where(expression)` | uma expressão montada com `query[:column]` |
| `query[:column] == / != / < / <= / > / >=` | comparação com bind |
| `query[:column].in(list)`, `.null`, `.not_null` | `IN`, `IS NULL`, `IS NOT NULL` |
| `query[:column].like(pattern)`, `.ilike(pattern)` | o padrão de quem chama (escape com `\`) |
| `query[:column].contains(text)`, `.starts_with(text)` | busca sem diferenciar maiúsculas, com `%` e `_` escapados pelo Boto |
| <code>a &#124; b</code>, `a & b`, `!a` | `OR`, `AND`, `NOT` |
| `order(:a, query[:b].desc)`, `limit(n)`, `offset(n)` | `ORDER BY`, `LIMIT`, `OFFSET` |
| `query.sql("lower(title) = ?", value)` | um fragmento cru, só com binds `?` |

Dois `where` se juntam com `AND`. O SQL de um builder do `pool.query(:cards)`,
de uma execução real no SQLite (num repositório, o `SELECT` lista as colunas da
entidade no lugar do `*`):

```ruby
cards = pool.query(:cards).where(board_id: 1)
cards.where(cards[:due_at] < "2026-12-14").where(done: false).order(cards[:due_at].desc).to_sql
# => ["SELECT * FROM \"cards\" WHERE \"board_id\" = ? AND \"due_at\" < ? AND \"done\" = ? ORDER BY \"due_at\" DESC",
#     [1, "2026-12-14", false]]
```

## Finais

Os únicos métodos que vão ao banco.

| Método | Devolve |
|---|---|
| `all(includes: nil)` | Array de entidades |
| `first(includes: nil)` | a primeira entidade ou `nil` (põe `LIMIT 1`) |
| `count` | Integer (`SELECT COUNT(*)`, ignora `order` e `limit`) |
| `exists?` | boolean |
| `delete` | linhas apagadas; recusa builder sem `where` |
| `update(field: value)` | linhas alteradas; recusa builder sem `where` |
| `to_sql` | `[sql, binds]`, sem executar (testes e depuração) |

O `includes:` carrega relacionamentos como no `find` e no `where`, uma
consulta por relacionamento.

## Atualização condicional e relativa

O `update` escreve um único `UPDATE ... SET ... WHERE ...`, com os valores
como bind. É o jeito de escrever uma atualização que só uma de duas
requisições concorrentes vence, e um incremento atômico (`+` e `-` só aceitam
número):

```ruby
class Tickets::RefreshTokenRepository < Boto::Repository
  entity Tickets::RefreshToken
  table :refresh_tokens

  # One conditional update: of two rotations racing for the same token, only one changes a row (returns 1, then 0).
  def consume(id, at) = query.where(id:, used_at: nil).update(used_at: at)
end
```
{: data-file="apps/tickets/src/repositories/refresh_token_repository.rb" }

```ruby
versions = query.where(name:)
versions.update(version: versions[:version] + 1)
```
{: data-file="apps/tickets/src/repositories/channel_version_repository.rb" }

As colunas passam pela mesma conferência do `update` por id (membros da
entidade, sem `id` e `created_at`), e o `updated_at` entra sozinho quando a
entidade o tem.

## Fora de um repositório

O `pool.query(:table)` devolve o mesmo builder para código sem repositório (o
management UI faz isso); ali os finais devolvem hashes no lugar de entidades.
Um projeto chega ao seu pool com `Boto::Database::Connections.for(Namespace)`.
