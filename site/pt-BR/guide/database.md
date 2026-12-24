---
title: Banco de dados
parent: Guia
lang: pt-BR
permalink: /guide/database/
nav_order: 9
---

# Banco de dados

A gem [`boto-rb-data`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data), que o `boto new` já coloca no
Gemfile, traz models tipados, repositórios, relacionamentos e migrations, sobre
a camada de banco própria do Boto, a [`Boto::Orm`](https://github.com/EvoTechBuilder/boto-rb/tree/main/gems/boto-rb-data/lib/boto/orm), que mora na mesma gem
(pool de conexões, drivers de SQLite e PostgreSQL, query builder). O Boto suporta SQLite e PostgreSQL.

## Configuração

```bash
boto new loja                      # SQLite por padrão; --database postgres
boto add webapi catalogo           # gera apps/catalogo/config/database.yml
```

```yaml
development:
  url: "<%= env.fetch("DATABASE_URL", "sqlite://db/development.sqlite3") %>"
  pool: 5
test:
  url: "<%= env.fetch("DATABASE_URL", "sqlite://db/test.sqlite3") %>"
production:
  url: "<%= env.fetch("DATABASE_URL") %>"
  pool: <%= env.fetch("DB_POOL", "10") %>
```
{: data-file="apps/catalogo/config/database.yml" }

- **O plugin `:database` liga sozinho** quando o projeto tem
  `config/database.yml`: conecta no boot, confere as tabelas e entra no
  `/health/ready`. Não há `plugin.use :database` no `config/plugins.rb`.
- **O ERB lê o `env` do projeto** (`.env` e processo) **e as `credentials`**
  (`credentials.fetch(:database, :password)`, veja [Credentials]({{ '/guide/credentials/' | relative_url }})). Senhas ficam fora do
  arquivo, e só o ambiente lido precisa das variáveis e das credentials dele.
- **SQLite relativo à pasta do projeto:** `sqlite://db/development.sqlite3` fica
  em `apps/catalogo/db/`. Coloque a URL entre aspas no YAML.

A conexão fica só neste arquivo. Além da `url`, cada ambiente aceita campos
separados, sozinhos ou junto com a `url` (os campos vencem a URL), e as opções
do PostgreSQL:

```yaml
production:
  url: "<%= env.fetch("DATABASE_URL") %>"
  password: "<%= env.fetch("DATABASE_PASSWORD") %>"
  pool: 10
  pool_timeout: 5
  sslmode: verify-full
  sslrootcert: /etc/ssl/rds.pem
  connect_timeout: 5
  search_path: [catalogo, public]
  application_name: catalogo
  driver_options:
    keepalives_idle: 30
```
{: data-file="apps/catalogo/config/database.yml" }

| Chave | Descrição |
|---|---|
| `url` | URL de conexão. Opcional quando há `adapter`. |
| `adapter`, `host`, `port`, `database`, `username`, `password` | Campos separados; o `adapter` é obrigatório sem `url`. |
| `pool` | Conexões do pool (padrão `5`). |
| `pool_timeout` | Segundos de espera por uma conexão livre. |
| `prepared_statements` | `true` (padrão) ou `false`. No PostgreSQL, o SQL que roda pela segunda vez numa conexão é preparado. |
| `sslmode`, `sslrootcert`, `connect_timeout`, `search_path`, `encoding`, `application_name` | Opções do PostgreSQL. |
| `driver_options` | Hash repassado como está ao driver, para as outras opções do libpq. |

Uma chave desconhecida para o boot (o `user` se chama `username`), e uma URL
ou um adapter de MySQL (`mysql://`, `mysql2://`, `trilogy://`) também. As
mensagens citam as chaves, nunca os valores.

### Prepared statements

No PostgreSQL, cada conexão prepara o SQL que roda pela segunda vez e guarda
até 256 deles, então o servidor deixa de planejar a mesma consulta a cada
chamada (um `find` leva uns 15% a menos). Nada muda no código: o SQL, os
binds e a instrumentação são os mesmos.

- **PgBouncer em modo transaction** antes da 1.21 não guarda prepared
  statements entre transações: desligue com `prepared_statements: false`.
  Da 1.21 em diante, configure `max_prepared_statements` no PgBouncer.
- **Dados muito desiguais:** depois de algumas execuções o PostgreSQL pode
  trocar para um plano genérico, igual para todo valor. Se uma consulta
  ficar mais lenta por isso, use `plan_cache_mode = force_custom_plan` no
  banco ou desligue a opção no projeto.
- **Migration que muda uma tabela** no mesmo processo: o prepared statement
  é descartado e a consulta roda de novo; dentro de uma transação ela
  levanta, e a chamada seguinte prepara de novo.

## Models

```ruby
class Catalogo::Category < Boto::Model
  field :name, String, min: 1, max: 80
  has_many :products
end
```
{: data-file="apps/catalogo/src/models/category.rb" }

```ruby
class Catalogo::Product < Boto::Model
  field :name,  String, max: 120
  field :price, BigDecimal, min: 0, precision: 10, scale: 2
  field :description, String, required: false, text: true
  belongs_to :category
end
```
{: data-file="apps/catalogo/src/models/product.rb" }

- **Tipados e estritos:** o mesmo `field` dos schemas (`String`, `Integer`,
  `Float`, `BigDecimal`, `Boto::Boolean`, `Date`, `Time`, `Boto::LocalTime`, `Boto::Uuid`,
  `Boto::Json`, com `required:`, `min:`, `max:`, `pattern:`, `enum:`, `precision:` e
  `scale:`). O `new` e o `with` validam tudo, sem converter, e levantam `Boto::Model::Invalid` com
  todos os erros.
- **Imutáveis e por valor**, como um `Data`: `with`, `==`, `to_h` e pattern
  matching.
- **`Boto::Attachment` também é um tipo de campo.** `field :image, Boto::Attachment, required: false`
  guarda um arquivo armazenado (o serviço, a chave, o nome, o tipo, o tamanho e o
  checksum que `storage.put` devolve). A coluna é `json` (`t.json :image`), e o
  repository a lê de volta como `Boto::Attachment`. `boto g model catalogo product image:attachment`
  gera os dois; veja [Upload de arquivos]({{ '/guide/uploads/' | relative_url }}).
- **`id`, `created_at` e `updated_at` implícitos.** O tipo do `id` vem do
  `ids` do Botofile (`:integer`, `:uuid_v7` ou `:uuid_v4`). `timestamps false`
  desliga os timestamps.
- **Relacionamentos pelo nome:** `belongs_to :category` cria `category_id`, e
  `has_many :products` acha `Catalogo::Product` pela convenção (`model:` e
  `key:` sobrescrevem). Ler um relacionamento não carregado levanta
  `Boto::Model::NotLoadedError`.

## Repositórios

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end
```

```ruby
Catalogo::ProductRepository.find(1, includes: :category)
Catalogo::ProductRepository.where(price: 10..50, order: :price)
Catalogo::ProductRepository.create(name: "Caneca", price: BigDecimal("39.9"), category: categoria)
```

Cada repositório liga uma entidade a uma tabela, e é o único lugar que chega
ao banco. Os métodos dele, os seus próprios métodos, o `repository` e o
`repositories` nas operations, as transações e os testes estão em
[Repositórios]({{ '/guide/repositories/' | relative_url }}); o query builder
está em [Consultas]({{ '/guide/queries/' | relative_url }}).

## Tabelas sem `id`

```ruby
class Catalogo::ProductTag < Boto::Model
  belongs_to :product
  belongs_to :tag
end
```

O model descobre o formato pela tabela: sem `id` na tabela, ele não tem `id`;
sem `created_at` e `updated_at`, não tem timestamps. `id false` e
`timestamps false` só são necessários num model sem banco (por exemplo, num
projeto `library`), ou para deixar a decisão explícita. Se a declaração
contrariar a tabela, o boot falha.

```ruby
Boto::Migration.define do
  create_table :product_tags, id: false, timestamps: false do |t|
    t.references :product
    t.references :tag
    t.primary_key [:product_id, :tag_id]
  end
end
```

- `boto g model catalogo product_tag product:references tag:references --no-id --no-timestamps`
  gera a migration com os dois; o model fica sem as declarações.
- O repositório aceita `where`, `all`, `create`, `exists?`, `count`,
  `includes:` e `delete_where(**filtros)`; `find`, `update` e `delete` levantam
  `Boto::Repository::MissingIdError`.

## Migrations

```ruby
Boto::Migration.define do
  create_table :products do |t|              # id e timestamps pelo ids do projeto
    t.string :name, null: false, size: 120
    t.decimal :price, null: false, precision: 10, scale: 2
    t.text :description
    t.references :category                   # category_id com o tipo da PK, e a FK
  end
end
```
{: data-file="apps/catalogo/db/migrations/20261128140000_create_products.rb" }

- **Tipos do Boto** (`string`, `text`, `integer`, `bigint`, `float`, `decimal`,
  `boolean`, `date`, `time`, `json`, `uuid`, `references`), traduzidos para
  SQLite e PostgreSQL.
- **Id de 64 bits:** `create_table :events, id: :bigint` dá um id `bigint`
  autoincrementado. No PostgreSQL, o id `integer` para em 2.147.483.647.
- **Validadas antes de rodar:** o `boto db migrate` confere todas as
  pendentes (tipos, opções, nomes, tabelas, colunas, tipos das FKs) e não
  executa nada se houver erro, com o arquivo e a linha.
- **Rollback automático** para `create_table`, `add`, `index` e `references`;
  `up`/`down` e `execute` para o resto. Todo arquivo devolve
  `Boto::Migration.define { }`; um `Sequel.migration` para o `boto db migrate`
  (veja [Migrando para a 3.0]({{ '/guide/upgrading-to-3/' | relative_url }})).

## Gerando

```bash
boto g model catalogo category 'name:string{80}'
boto g model catalogo product 'name:string{120}' 'price:decimal{10,2}' description:text? category:references
boto db migrate catalogo
```

- **Um comando, três arquivos:** o model (com um teste que confere a
  validação), o repositório e a migration, todos a partir da mesma lista de
  campos. `--skip-repository`, `--skip-migration`, `--skip-tests` e `--force`.
- **Aspas em `{n}` e `{p,s}`:** sem elas, o shell expande as chaves.
- **Sem a `boto-rb-data` no Gemfile,** só o model é gerado, com um aviso.
- **Só projetos HTTP têm banco:** numa library (worker ou spa), o
  `boto g model` gera só o model e o teste, e a nota indica o projeto que
  guarda os dados. Lá, `boto g repository sales product --model catalog/product`
  aponta o model da ref, e a migration vem de
  `boto g migration sales create_products 'name:string{120}' 'price:decimal{10,2}'`.
- **`references` nas refs:** `product:references` procura o model no projeto
  e depois nas refs (`catalog/product:references` quando o nome está em duas).
  A FK só entra quando uma migration do próprio projeto cria a tabela; senão
  a coluna ganha índice, e o gerador avisa.
- `boto g migration` e `boto g repository` continuam para casos avulsos;
  `boto db migrate | rollback [--steps N] | status [projeto]`; o `boto test`
  migra o banco de teste de cada projeto antes de rodar.
