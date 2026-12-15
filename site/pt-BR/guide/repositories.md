---
title: Repositórios
parent: Guia
lang: pt-BR
permalink: /guide/repositories/
nav_order: 9.2
---

# Repositórios

Um repositório é a única porta entre um projeto e o banco dele. Cada um é uma
subclasse de `Boto::Repository` em `src/repositories/`, ligada a uma entidade
e a uma tabela; endpoints e operations nunca escrevem SQL, chamam o
repositório. Ele vem na gem `boto-rb-data` e roda sobre a camada de banco
[`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), que mora na mesma gem.

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end
```

- **`entity`** é um [`Boto::Model`]({{ '/guide/database/' | relative_url }}#models)
  ou uma classe `Data`. As linhas voltam como instâncias dela.
- **`table`** é o nome da tabela.
- **`boto g model`** escreve o repositório junto com o model e a migration; o
  `boto g repository` escreve só ele (veja
  [Gerando código]({{ '/guide/generators/' | relative_url }})).

## O que ele faz no boot

O plugin `:database` acha todos os repositórios do projeto, lê a tabela no
banco e para o boot quando eles não batem: uma coluna que a entidade tem e a
tabela não, um tipo que não cabe, um relacionamento sem repositório. O `id` e
os timestamps de um model vêm da tabela.

## Métodos prontos

```ruby
repo = Catalogo::ProductRepository
repo.find(1, includes: :category)          # model or nil (find! raises NotFound)
repo.all(order: :name, limit: 50, includes: [:category])
repo.where(price: 10..50, order: :price)   # equality, Range, Array (IN) and nil (IS NULL)
repo.find_by_name("Caneca")
repo.exists?(name: "Caneca")
repo.count
repo.create(name: "Caneca", price: BigDecimal("39.9"), category: categoria)
repo.update(1, price: BigDecimal("29.9"))
repo.delete(1)
repo.transaction { ... }
repo.test_transaction { ... }             # tests: always rolls back
```

| Método | Devolve |
|---|---|
| `find(id, includes: nil)` | a entidade ou `nil` |
| `find!(id, includes: nil)` | a entidade; levanta `Boto::Repository::NotFound` |
| `find_by(:field, value, includes: nil)`, `find_by_<field>(value)` | a primeira entidade com esse valor, ou `nil` |
| `all(order:, limit:, offset:, includes:)` | Array de entidades |
| `where(**filters, order:, limit:, offset:, includes:)` | Array de entidades |
| `count(**filters)`, `exists?(**filters)` | Integer, boolean |
| `create(**attributes)` | a entidade nova, com `id` e timestamps |
| `update(id, **attributes)` | a entidade depois da gravação, ou `nil` sem esse `id` |
| `delete(id)` | `true` quando uma linha foi apagada |
| `delete_where(**filters)` | linhas apagadas; recusa filtro vazio |
| `transaction(isolation:, savepoint:) { }` | o valor do bloco |
| `query` | um builder da tabela (veja [Consultas]({{ '/guide/queries/' | relative_url }})) |

- **Filtros e ordem são conferidos contra a entidade:** um nome que a entidade
  não declara levanta antes de qualquer SQL, então um valor vindo do request
  nunca escolhe uma coluna. `order`, `limit`, `offset` e `includes` são
  palavras da consulta; um campo com um desses nomes é filtrado com
  `find_by_<field>` ou `query`.
- **`includes:` sem N+1:** uma consulta por relacionamento, nunca uma por
  registro.
- **Validação antes do SQL:** `create` e `update` montam o model antes. O `id`
  (UUID v7, v4 ou autoincremento) e os timestamps são preenchidos pelo
  repositório; quem chama não consegue defini-los.
- **Erros do banco:** `Boto::Repository::UniqueViolation` e
  `Boto::Repository::ForeignKeyViolation`, sem os valores na mensagem.
- **Tabelas sem `id`:** `find`, `update` e `delete` levantam
  `Boto::Repository::MissingIdError` (veja [Banco de dados]({{ '/guide/database/' | relative_url }})).

## Seus próprios métodos

Os métodos próprios de um repositório são métodos comuns, sem `self.`. Dentro
deles, `query`, `find`, `where`, `create`, `transaction` e os outros métodos do
repositório estão à mão; quem chama segue chamando pela classe
(`Tasks::CardRepository.search(board_id: 1, text: "bug")`).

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

Um método privado segue privado: não dá para chamá-lo pela classe. Um
método `def self.` continua funcionando, como um método de classe comum.

## `repository` e `repositories`

Operations, endpoints e middlewares declaram no topo da classe os
repositórios que usam e ganham um método privado com o nome curto, no lugar
de escrever a constante completa:

```ruby
class Scheduling::BookAppointment < Boto::Operation
  repositories :doctor_repository, :appointment_repository

  def call
    input => {doctor_id:, patient_name:, starts_at:, now:}
    doctor = doctor_repository.find(doctor_id)
    # ...
  end
end
```
{: data-file="apps/scheduling/src/operations/book_appointment.rb" }

```ruby
class Scheduling::V2::Doctors::Index < Boto::Endpoint
  repository :doctor_repository
  # ...
end
```

- **Um ou vários:** `repository :doctor_repository` declara um;
  `repositories :a, :b` declara vários numa linha. Um nome repetido para o
  boot.
- **Achado pelo nome:** o nome vira a constante sob o namespace do projeto
  (`:doctor_repository` -> `Scheduling::DoctorRepository`), com o nome do
  arquivo. `repository :archived_cards, Tasks::Archive::CardRepository` dá
  qualquer nome a um repositório do projeto, em qualquer pasta.
- **Conferido no boot:** uma constante que não existe, que não é um
  repositório ou que é de outro projeto levanta
  `Boto::Repository::UnknownRepository`; um nome que colide com um método da
  classe ou um `param` do endpoint levanta `Boto::Repository::NameConflict`.
  Sem app (um teste que chama a operation direto), a conferência roda no
  primeiro uso.
- **Nunca em views nem componentes:** a view não chega a um repositório.

## Transações

```ruby
OrderRepository.transaction { ... }
OrderRepository.transaction(isolation: :serializable) { ... }  # :read_committed, :repeatable_read, :serializable
OrderRepository.transaction(savepoint: true) { ... }           # nested, with SAVEPOINT
```

Só `isolation:` e `savepoint:`; outra chave levanta `ArgumentError`. As
chamadas a qualquer repositório do projeto dentro do bloco usam a mesma
conexão. `concurrently` e `publish` são recusados dentro de uma transação: o
primeiro usaria outras conexões, o segundo anunciaria uma mudança que ainda
pode ser desfeita.

## Testes

O `test_transaction` envolve um teste e desfaz o que ele gravou. Um `publish`
depois do commit de uma operation funciona dentro dele, como em produção; um
`publish` dentro de `transaction` e o `concurrently` seguem recusados. Ele não
pode rodar dentro de outra transação. No `test/test_helper.rb`:

```ruby
module RollbackEachTest
  def run(...) = Pedidos::OrderRepository.test_transaction { super }
end
Minitest::Test.prepend(RollbackEachTest)
```
