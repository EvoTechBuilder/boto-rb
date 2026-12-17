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
| `distinct` | `SELECT DISTINCT`, para `all`, `values` e `count` |
| `includes(*names)` | os relacionamentos que o `all(includes:)` carrega, uma consulta cada |
| `group(*names)`, `having(expression)` | `GROUP BY` e `HAVING` (veja [Agrupamento](#agrupamento)) |
| `joins`, `left_joins`, `right_joins`, `full_joins`, `cross_joins` | `INNER`, `LEFT OUTER`, `RIGHT OUTER`, `FULL OUTER` e `CROSS JOIN` (veja [Joins](#joins)) |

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
| `values(*names)` | um Array dos valores de um nome, ou um Array de linhas com vários nomes (veja [Leitura de colunas](#leitura-de-colunas)) |
| `sum(name)`, `average(name)`, `minimum(name)`, `maximum(name)`, `count(name)` | o agregado de uma coluna (veja [Agregados](#agregados)) |
| `last(includes: nil)` | a última entidade, ou `nil` (veja [Leitura de colunas](#leitura-de-colunas)) |

O `includes:` carrega relacionamentos como no `find` e no `where`, uma
consulta por relacionamento.

## Leitura de colunas

O `values` não monta entidade, então é o jeito de ler muitas linhas. Cada coluna
sai com o tipo do campo da entidade. O `last` inverte cada `order` (`asc`
vira `desc`) e, sem `order`, usa `id desc`. Com `limit` ou `offset` ele levanta
`ArgumentError`, porque inverter a ordem mudaria quais linhas entram no recorte.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  def paid_ids = query.where(status: "paid").order(:id).values(:id)
  def paid_totals = query.where(status: "paid").order(:id).values(:id, :total)
  def statuses = query.distinct.order(:status).values(:status)
  def latest = query.order(:id).last
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

De uma execução real no SQLite, com quatro pedidos, dois deles pagos:

```ruby
paid_ids     # => [2, 3]
paid_totals  # => [[2, 0.12e4], [3, 0.4e3]]
statuses     # => ["new", "paid"]
latest.id    # => 4
```

## Agregados

Os agregados rodam sob `where` e `distinct`; `order`, `limit` e `offset` não os
mudam, como no SQL. Um conjunto sem linhas dá `0` no `sum` e `nil` nos outros.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  def revenue = query.where(status: "paid").sum(:total)
  def average_order = query.average(:total)
  def cheapest = query.minimum(:total)
  def biggest = query.maximum(:total)
  def priced = query.count(:total)
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

Na mesma execução: `revenue` é `0.16e4`, `average_order` é `0.41e3`,
`cheapest` é `0.1e2`, `biggest` é `0.12e4` e `priced` é `4`.

- `sum`, `minimum` e `maximum` saem com o tipo da coluna (`BigDecimal`, `Time`...).
- `count(name)` conta as linhas cuja coluna não é `NULL`; o `count` sozinho
  conta as linhas.
- `sum` e `average` pedem coluna numérica: qualquer outra levanta `ArgumentError`.

## Agrupamento

O `group` transforma os agregados e o `count` num Hash: a chave é o valor da
coluna, decodificado, e o valor é o agregado. Com dois ou mais nomes, a chave é
um Array.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  def per_status = query.group(:status).count
  def big_customers = query.group(:customer_id).having(query[:total].sum > 1000).sum(:total)
  def priced_per_status = query.group(:status).count(:total)
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

```ruby
per_status        # => {"new" => 2, "paid" => 2}
big_customers     # => {7 => 0.16e4}
priced_per_status # => {"new" => 2, "paid" => 2}
```

- O `having` recebe condições sobre os agregados de uma coluna: `query[:total].sum`,
  `.average`, `.minimum`, `.maximum` e `.count`, com os mesmos operadores de uma
  coluna. Sem `group`, o `having` levanta `ArgumentError`.
- O `order` aceita um agregado também: `order(query[:total].sum.desc)`.
- O `count(name)` pula os valores `NULL` dentro de cada grupo.
- Uma consulta agrupada não devolve entidades: o `all` levanta `ArgumentError`,
  porque uma linha agrupada não é uma entidade.

## Joins

Um join traz as linhas de outra tabela para a consulta: o `joins` é um
`INNER JOIN`, o `left_joins` um `LEFT OUTER JOIN`, o `right_joins` um `RIGHT OUTER
JOIN`, o `full_joins` um `FULL OUTER JOIN` e o `cross_joins` um `CROSS JOIN`. Um
nome de relação faz o join pela chave que o model declara; um repositório (ou
uma tabela, no pool) recebe uma condição `on:`.

```ruby
class Shop::OrderRepository < Boto::Repository
  entity Shop::Order
  table :orders

  # The key comes from the relation the model declares (belongs_to or has_many).
  def from_city(city) = query.joins(:customer).where(query[:customer, :city] == city).order(:id).all
  def without_items = query.left_joins(:items).where(query[:items, :id].null).order(:id).all
  def item_count = query.left_joins(:items).group(:id).count([:items, :id])

  # The general form: a repository (or a table, in the pool), with on: and as:.
  def replacements
    query.joins(Shop::OrderRepository, as: :original, on: query[:replaces_id] == query[:original, :id])
         .values(:id, [:original, :id])
  end

  def buyer_emails = query.left_joins(:customer).order(:id).values(:id, [:customer, :email])
end
```
{: data-file="apps/shop/src/repositories/order_repository.rb" }

De uma execução real no SQLite, com quatro pedidos: o pedido 2 substitui o 1,
os pedidos 3 e 4 não têm itens, e o pedido 4 aponta para um cliente que não tem
linha:

```ruby
from_city("Recife") # => [1, 3]
without_items       # => [3, 4]
item_count          # => {1 => 2, 2 => 1, 3 => 0, 4 => 0}
replacements        # => [[2, 1]]
buyer_emails        # => [[1, "ana@x.com"], [2, "bruno@x.com"], [3, "ana@x.com"], [4, nil]]
```

Os mesmos joins no pool, com o nome de uma tabela e um `on:`:

```ruby
pool = Boto::Database::Connections.for(Shop)
orders = pool.query(:orders)
orders.left_joins(:customers, on: orders[:customer_id] == orders[:customers, :id])
      .values(:id, [:customers, :email])
orders.cross_joins(:items).count # => 12
```

O SQL do `from_city` com `to_sql` no lugar do `all`, da mesma execução: com um
join, toda coluna sai qualificada.

```ruby
["SELECT \"orders\".\"id\", \"orders\".\"total\", \"orders\".\"replaces_id\", \"orders\".\"customer_id\" FROM \"orders\" INNER JOIN \"customers\" AS \"customer\" ON \"orders\".\"customer_id\" = \"customer\".\"id\" WHERE \"customer\".\"city\" = ?", ["Recife"]]
```

- **Duas formas.** Pela relação, `joins(:customer)` (um ou mais nomes): o `ON`
  vem da chave do `belongs_to` ou do `has_many`, e o apelido é o nome da
  relação. Geral, `joins(alvo, as:, on:)`: o `alvo` é um Repository (num
  repositório) ou um Symbol de tabela (no pool). O apelido padrão é o nome da
  tabela; o `as:` é obrigatório quando a tabela já está na consulta (um
  auto-join, ou a mesma tabela duas vezes). Relação desconhecida levanta
  `ArgumentError`, como o `includes`, e apelido repetido também.
- **`on:`** é uma condição do builder (`==`, `<`, `&`, `|`, `null`...) com
  colunas dos dois lados; os valores vão por bind. O pool exige `on:` para uma
  tabela, e o `cross_joins` recusa. Coluna de um apelido que ainda não está na
  consulta levanta `ArgumentError`.
- **Coluna ligada:** `query[:apelido, :membro]` é a forma nas condições (`where`,
  `on:`, `having`). Em `values`, `group` e nos agregados (o `count` também), um
  nome vai como `[:apelido, :membro]`; um `query[...]` ali levanta `ArgumentError`.
- **Colunas qualificadas:** com qualquer join, toda coluna sai qualificada
  (`"orders"."id"`, `"original"."id"`), então nomes iguais não colidem.
- **O que o repositório devolve:** `all`, `first` e `last` leem só as colunas da
  entidade principal; a relação não é carregada (para isso, `includes`). Com
  `joins`, `left_joins` e `cross_joins` eles sempre dão uma entidade. Com
  `right_joins` e `full_joins` a linha principal pode faltar, então `all`,
  `first` e `last` levantam `ArgumentError`; `values`, `count`, os agregados e
  `exists?` seguem valendo.
- **Linhas repetidas:** `has_many` e `cross_joins` repetem a linha principal.
  Combine com `distinct`; o Boto não põe um `DISTINCT` sozinho.
- **Ordem:** os joins entram no SQL na ordem dos passos, e um `on:` pode usar os
  apelidos dos joins anteriores.
- **Banco:** o PostgreSQL tem os cinco. O SQLite tem `RIGHT` e `FULL` a partir da
  versão 3.39; abaixo dela, `right_joins` e `full_joins` levantam
  `Boto::Orm::Unsupported` com a versão encontrada, antes de qualquer SQL.

`delete` e `update` recusam um builder com join: o comando não diria em qual
tabela unida ele mexe.
{: .note }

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
