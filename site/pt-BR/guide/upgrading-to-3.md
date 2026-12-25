---
title: Migrando para a 3.0
parent: Guia
lang: pt-BR
permalink: /guide/upgrading-to-3/
nav_order: 23
---

# Migrando para a 3.0

O Boto 3.0 troca o Sequel por uma camada de banco própria, a [`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), que
mora na gem `boto-rb-data` (proposta 0071). Models, repositórios, `database.yml` e Botofile continuam
iguais; muda o código que chegava direto ao Sequel.

Antes de atualizar, rode `boto check` na solution 2.x: ele avisa sobre cada
linha de um projeto que cita `Sequel` (em `src/` e `db/migrations/`) e sobre
uma URL ou um adapter de MySQL no `config/database.yml`.
{: .note }

## O `query` não recebe bloco

O `query { |dataset| ... }` levanta `ArgumentError`. O `query` agora devolve um
builder que termina em `all`, `first`, `count`, `exists?`, `delete` ou `update`
(veja [Consultas]({{ '/guide/queries/' | relative_url }})). Antes, no Sequel:

```ruby
def self.search(board_id:, text:, column_id: nil)
  pattern = "%#{text.gsub(/[\\%_]/) { "\\#{_1}" }}%"
  query do |dataset|
    scope = dataset.where(board_id:)
    scope = scope.where(column_id:) if column_id
    scope.where(Sequel.ilike(:title, pattern) | Sequel.ilike(:description, pattern)).order(:position, :id)
  end
end
```

Depois:

```ruby
def search(board_id:, text:, column_id: nil)
  scope = query.where(board_id:)
  scope = scope.where(column_id:) if column_id
  scope.where(query[:title].contains(text) | query[:description].contains(text)).order(:position, :id).all
end
```

| Sequel | `Boto::Orm` (em `boto-rb-data`) |
|---|---|
| `Sequel.ilike(:title, pattern)` | `query[:title].ilike(pattern)`, ou `.contains(text)` sem escapar à mão |
| `Sequel.desc(:due_at)` | `query[:due_at].desc` |
| `Sequel[:due_at] < now` | `query[:due_at] < now` |
| `Sequel.lit("lower(title) = ?", value)` | `query.sql("lower(title) = ?", value)` |
| `dataset.where(...).update(...)` | `query.where(...).update(...)`; recusa sem `where` |
| `Sequel[:version] + 1` num update | `versions[:version] + 1` |

O método privado `where_dataset` também saiu: o `query.where(...)` o substitui.

## Nomes do Sequel e do ActiveRecord

| Sequel ou ActiveRecord | `Boto::Orm` (em `boto-rb-data`) |
|---|---|
| `pluck(:id)` (ActiveRecord), `select_map(:id)` (Sequel) | `query.values(:id)`; com vários nomes, um Array por linha |
| `insert_all(rows)` (ActiveRecord), `multi_insert(rows)` (Sequel) | `insert_many(rows)`; uma duplicata levanta `Boto::Repository::UniqueViolation`, sem `DO NOTHING` |
| `upsert_all(rows, unique_by:)` (ActiveRecord) | `upsert_many(rows, unique_by:)`, com `update:` para limitar as colunas |
| `Model.where(...).update_all(...)` (ActiveRecord) | `query.where(...).update(...)`; recusa um builder sem `where` |
| `sum`, `average`, `minimum`, `maximum` | os mesmos nomes no builder: `query.where(...).sum(:total)` |
| `group(...)`, `having(...)` | os mesmos nomes; o `having` recebe `query[:total].sum > 1000` |
| `joins(:customer)`, `left_outer_joins(:items)` (ActiveRecord); `join(:customers, id: :customer_id)`, `left_join(...)` (Sequel) | `joins` e `left_joins`, pelo nome da relação ou com `on:`; `right_joins`, `full_joins` e `cross_joins` também (veja [Joins]({{ '/guide/queries/#joins' | relative_url }})) |
| `last` | `query.order(:id).last` |
| `after_commit`, `after_rollback` | os mesmos nomes no repositório e no pool |

## Métodos sem `self.`

Os métodos próprios de um repositório podem ser escritos sem `self.`
(`def search`); quem chama segue chamando pela classe. O `def self.` continua
funcionando, então essa mudança é opcional. O `boto g repository`, o site e
os exemplos usam a forma nova.

## Transações

O `transaction` aceita só `isolation:` (`:read_committed`, `:repeatable_read`,
`:serializable`) e `savepoint:`. Outra chave, como o `rollback:` ou o
`retry_on:` do Sequel, levanta `ArgumentError`.

## Migrations

Todo arquivo em `db/migrations/` tem de devolver `Boto::Migration.define { }`,
e um arquivo com `Sequel.migration` para o `boto db migrate`. Reescreva-o com
os mesmos `create_table`, `alter_table` e `drop_table`, ou ponha o SQL num
`execute` dentro de `up` e `down`.

## MySQL

O Boto 3.0 suporta SQLite e PostgreSQL. Uma URL `mysql://`, `mysql2://` ou
`trilogy://`, ou `adapter: mysql`, `mysql2` ou `trilogy`, para o boot com
`MySQL is not supported since Boto 3.0: use SQLite or PostgreSQL`.

## A opção `logger` do `:database`

O `plugin.use :database, logger:` para o boot. O SQL de cada request aparece
nos traces da [telemetria]({{ '/guide/telemetry/' | relative_url }}); para o
resto, `pool.instrument { |sql, seconds| ... }`.

## Código que guardava um `Sequel::Database`

O `Boto::Database::Connections.for(Namespace)` devolve um `Boto::Orm::Pool`:
`pool.query(:table)` (os finais devolvem hashes), `pool.select(sql, binds)`,
`pool.execute(sql, binds)`, `pool.transaction { }` e
`pool.schema.columns(:table)`. Tire o `sequel` do `Gemfile` do projeto quando
nada mais o citar, e rode `boto bundle`.

## Um model que redefine o `initialize`

**BREAKING.** Um model que define o próprio `initialize` levanta
`Boto::Model::Invalid` ao ser compilado, no boot. Os repositórios leem as linhas
com `Boto::Model.restore`, que pula esse código, então as conferências passam
para a DSL do model: as opções do `field`, como `max:`, `precision:`, `scale:` e
`required: false`, e o `belongs_to` e o `has_many`.

```ruby
class Bad::Order < Boto::Model
  field :total, BigDecimal, precision: 10, scale: 2

  def initialize(**attrs)
    super
  end
end
# Bad::Order.compile! raises Boto::Model::Invalid:
#   initialize is redefined: restore skips its code, so validate through the model DSL (field, belongs_to, has_many)
```

## Novo na 3.0, opcional

Operations, endpoints e middlewares podem declarar `repository :name` ou
`repositories :a, :b` e chamar o repositório pelo nome curto (veja
[Repositórios]({{ '/guide/repositories/' | relative_url }})). O nome completo
continua funcionando.

## Migrando do `Boto::PageEndpoint`

O `Boto::PageEndpoint`, a classe de página do template web antes da 2.0, saiu. Uma página que a usava vira um endpoint e uma view:

1. **Mantenha a rota no endpoint.** Reescreva o arquivo em `endpoints/` como um `Boto::Endpoint`, com o `get`, o `param` e um schema em `returns`, e mova a carga de dados do `mount` para o `call` dele.
2. **Crie a view em `views/`,** com o mesmo caminho: `endpoints/orders/index.rb` espelha `views/orders/index.rb`. Mova para ela os states, o `layout`, o `title` e as ações, e escreva o `mount(value)` com o retorno do endpoint. O template continua onde está, em `views/`.
3. **Troque as operations e os repositories das ações por `call_endpoint`.** Cada escrita ganha um endpoint com o verbo e o schema dela, que carrega o `:auth`, o `authorize` e o `rate_limit` do projeto.
4. **Leve as leituras do request para o endpoint:** os cookies que a página lia por `request` viram `cookie :nome` e `get_cookie` no endpoint; `principal` e o `authorize` são do endpoint. A view guarda os cookies que grava nas ações (`set_cookie`).
5. **Mantenha o `subscribe`.** A view e o componente mantêm o canal. O evento roda o endpoint de novo, não o `mount` com o código de negócio.
6. **Rode o `boto check`.** A checagem `view_layer` precisa passar, e cada aviso aponta um arquivo. Depois rode os testes: o endpoint é testado com `call`, e a view com `build`.
