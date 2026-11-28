# 0025 — Camada de dados: tipos, migrations, `Boto::Model`, relacionamentos e uuid

Status: **implementada**

Depende da 0018 (`boto-rb-data`) e da 0024 (convenções do gerador). Substitui
a decisão da 0018 de não ter um `config/database.yml`.

## Problema

- **Dois idiomas:** as migrations são escritas em Sequel, e o resto da camada
  de dados em API do Boto. Trocar o Sequel quebraria as migrations de todos os
  projetos.
- **Model sem tipo e sem validação:** o model é um `Data.define(:a, :b)`. Ele
  aceita qualquer valor, e a regra do dado depende de quem o cria.
- **Campos escritos duas vezes:** a migration nasce vazia, e os campos vão à
  mão na migration e no model.
- **Sem relacionamentos:** não há `belongs_to` nem `has_many`. As entidades
  relacionadas são juntadas à mão nas operations, e o N+1 fica fácil.
- **Sem `uuid`:** não existe tipo para params, schemas, OpenAPI, migrations nem
  geradores.
- **Banco configurado no `config/app.rb`:** `app.use :database, url:` mistura
  conexão com plugins, e cada projeto repete a mesma linha.

## API pública

### Botofile

```ruby
solution "loja"

database :postgres               # driver da solution (sqlite é o padrão; postgres, mysql)
ids :uuid_v7                     # chave primária padrão (integer, uuid_v7, uuid_v4)
generators tests: true

project "dominio",  template: :library
project "catalogo", template: :webapi, refs: %w[dominio]
project "legado",   template: :webapi do
  ids :integer                   # o bloco sobrescreve a solution
  database :mysql
  generators tests: false
end
```

- **`ids`:** `:integer` (padrão, autoincremento), `:uuid_v7` ou `:uuid_v4`.
  Hierarquia: o padrão do Boto, depois a solution, depois o projeto, depois a
  tabela.
- **`database`:** `:sqlite` (padrão), `:postgres` ou `:mysql`. Diz qual driver o
  `boto new` e o `boto add` usam e qual `config/database.yml` o `boto add` gera.
- **Bloco do projeto:** `project "x", ... do ... end` aceita `ids`, `database` e
  `generators`. A forma `generators: { tests: }` na linha continua valendo.

### `boto new` e `boto add`

```bash
boto new loja                        # --database sqlite (padrão) | postgres | mysql
boto add webapi catalogo
```

- **`boto new`:** o Gemfile nasce com `boto-rb-data` e o driver (`pg`,
  `sqlite3` ou `mysql2`), e o Botofile com `database :<driver>`. Sem
  `--database`, o driver é o SQLite: `boto new loja` grava `gem "sqlite3"` e
  `database :sqlite`, para o projeto novo subir sem servidor de banco.
  Postgres e MySQL vêm por `--database` ou pelo bloco do projeto.
- **`boto add`:** um template HTTP nasce com `config/database.yml`. Se a gem
  ou o driver faltarem no Gemfile, o comando acrescenta a linha e manda rodar o
  `bundle install`, como o `boto templates install`.

### `config/database.yml`

```yaml
# apps/catalogo/config/database.yml (gerado pelo boto add)
development:
  url: <%= env.fetch("DATABASE_URL", "postgres://localhost/loja_catalogo_development") %>
  pool: 5
test:
  url: <%= env.fetch("DATABASE_URL", "postgres://localhost/loja_catalogo_test") %>
production:
  url: <%= env.fetch("DATABASE_URL") %>
  pool: <%= env.fetch("DB_POOL", "10") %>
```

- **Um bloco por ambiente:** `url` e `pool`, ou os campos separados (`host`,
  `port`, `database`, `user`, `password`).
- **ERB com o `env` do projeto:** o mesmo do `app.env`, com `.env` e
  precedência, e não o `ENV` global. Senhas ficam no `.env` ou no ambiente.
- **Validação no boot:** ambiente faltando, chave desconhecida ou `url` com
  outro driver são erros, com o arquivo e a chave.

### `:database` automático

- **Ligado:** se o projeto tem `config/database.yml` e a `boto-rb-data` está no
  bundle, o Boto liga o `:database` sozinho. No `start`, ele abre a conexão e
  confere as tabelas contra as entidades, e o check `database` entra no
  `/health/ready`.
- **Desligado:** sem o arquivo, o projeto não tem banco.
- **`app.use :database, url:`:** aviso de obsoleto nesta versão, com a dica de
  mover a configuração para o `database.yml`. Vira erro na próxima minor.
- **`boto db migrate | rollback | status`:** leem o mesmo arquivo.

### `Boto::Model`

```ruby
# apps/catalogo/models/category.rb
class Catalogo::Category < Boto::Model
  field :name, String, min: 1, max: 80
  has_many :products
end

# apps/catalogo/models/product.rb
class Catalogo::Product < Boto::Model
  field :name,  String, min: 1, max: 120
  field :price, BigDecimal, min: 0, precision: 10, scale: 2
  field :description, String, required: false, text: true
  belongs_to :category

  def with_discount(pct) = with(price: (price * (1 - pct)).round(2))
end
# campos: id, name, price, description, category_id, created_at, updated_at
```

```ruby
produto = Catalogo::Product.new(name: "Café", price: BigDecimal("12.5"), category_id: id)
produto.with(price: BigDecimal("13"))   # cópia validada
produto == outro                        # igualdade por valor
case produto in { price: } then ...     # pattern matching
produto.category                        # Boto::Model::NotLoadedError (pass includes: :category)

Catalogo::Product.new(name: "", price: BigDecimal("-1"))
# Boto::Model::Invalid: name must have at least 1 character; price must be >= 0; category_id is required
```

- **`field`:** a mesma assinatura do `Boto::Schema` (tipo, `required:`, `min:`,
  `max:`, `pattern:`, `enum:`), com o código de tipos compartilhado em
  `Boto::Types`. Opções só de banco: `precision:` e `scale:` (`BigDecimal`) e
  `text: true` (`String` sem limite).
- **Campos implícitos:**
  - `id`, com o tipo do `ids` resolvido (`Integer` ou `Boto::Uuid`);
  - `created_at` e `updated_at` (`Time`, UTC);
  - `timestamps false` desliga os dois, para tabela legada.
- **Validação estrita, sem conversão:** o `new` e o `with` conferem tipo,
  obrigatoriedade e restrições, e levantam `Boto::Model::Invalid` com todos os
  erros. Quem converte texto em número é o schema, na borda; no model,
  `price: "12.5"` é erro.
- **Imutável e por valor:** a semântica do `Data` (`freeze`, `with`, `==`,
  `eql?`, `hash`, `to_h`, `deconstruct_keys`, `inspect`), gerada no boot por um
  compilador, como no `Boto::Schema`. Não herda de `Data`.
- **Relacionamentos, pelo nome:**
  - `belongs_to :category` gera `category_id` (obrigatório, com o tipo da PK
    alvo) e `category`. `required: false` deixa opcional.
  - `has_many :products` gera `products`.
  - Convenção: `:category` vira `Catalogo::Category`, e `:products` vira
    `Catalogo::Product` com a FK `category_id`. Fora da convenção:
    `belongs_to :autor, model: "Catalogo::User", key: :user_id`.
  - As classes são resolvidas no boot, depois do eager load, então os dois
    lados podem se citar sem ciclo de carregamento.
  - Um relacionamento não carregado levanta `NotLoadedError`.
- **Regras:** herança entre models é proibida (use módulos), `field` depois do
  boot é erro, e os nomes reservados (`with`, `to_h`, `hash`...) são recusados.

### `Boto::Repository`

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end

ProductRepository.find(1, includes: :category).category.name
CategoryRepository.all(includes: :products)            # 2 consultas no total
ProductRepository.where(category_id: id, includes: [:category])
ProductRepository.create(name: "Café", price: BigDecimal("12.5"), category: categoria)
```

- **`includes:`** em `find`, `find!`, `all`, `where` e `find_by_<campo>`: uma
  consulta por associação, com `IN (...)`, nunca uma por registro.
- **`create`:** valida o model antes do SQL, gera o `id` (UUID v7 ou v4 com
  `SecureRandom`, ou autoincremento) e preenche os timestamps.
  `category: categoria` é aceito e vira `category_id`.
- **`update`:** valida e atualiza o `updated_at`.
- **Leitura:** cada linha lida vira um model validado. Um registro corrompido
  no banco é erro, não um objeto inválido.
- **Conferência no boot:** colunas e tipos (pelo catálogo), FKs dos
  `belongs_to`, a correspondência entre `has_many` e `belongs_to` e o
  repository de cada model relacionado.
- **Compatibilidade:** um `entity` em `Data` continua aceito, sem tipos,
  validação nem relacionamentos.

### `Boto::Uuid`

```ruby
class Catalogo::Products::Show < Boto::Endpoint
  get "/products/:id"
  param :id, Boto::Uuid
end
```

- **Formato:** o canônico `8-4-4-4-12`, sem diferenciar maiúsculas, normalizado
  para minúsculo. Fora do formato, a resposta é `422`.
- **Onde vale:** params, schemas e models. No OpenAPI, sai
  `type: string, format: uuid`.
- **Geradores:** `:id` e `:<algo>_id` seguem o tipo da PK do model, quando ele
  existe (ajuste na regra da 0024).

### Catálogo de tipos e `Boto::Migration`

```ruby
# apps/catalogo/db/migrations/20261128140000_create_products.rb
Boto::Migration.define do
  create_table :products do |t|                 # id e timestamps pelo ids do projeto
    t.string :name, null: false, size: 120
    t.decimal :price, null: false, precision: 10, scale: 2
    t.text :description
    t.references :category                      # tipo da PK de categories, com FK
  end
end

Boto::Migration.define do
  alter_table :products do |t|
    t.add :stock, :integer, default: 0
    t.index :name
  end
end

Boto::Migration.define do
  up   { execute "CREATE EXTENSION IF NOT EXISTS pg_trgm" }
  down { execute "DROP EXTENSION IF EXISTS pg_trgm" }
end
```

| Tipo | Model | Postgres | SQLite | MySQL | Opções |
|---|---|---|---|---|---|
| `string` | `String` | `varchar(n)` | `varchar(n)` | `varchar(n)` | `size:` (255) |
| `text` | `String`, `text: true` | `text` | `text` | `text` | |
| `integer` | `Integer` | `integer` | `integer` | `int` | |
| `bigint` | `Integer` | `bigint` | `integer` | `bigint` | |
| `float` | `Float` | `double precision` | `double precision` | `double` | |
| `decimal` | `BigDecimal` | `numeric(p,s)` | `numeric(p,s)` | `decimal(p,s)` | `precision:` e `scale:` obrigatórios |
| `boolean` | `Boto::Boolean` | `boolean` | `boolean` | `tinyint(1)` | |
| `date` | `Date` | `date` | `date` | `date` | |
| `time` | `Time` | `timestamp` | `timestamp` | `datetime` | |
| `json` | `Hash` ou `Array` | `jsonb` | `text` | `json` | |
| `uuid` | `Boto::Uuid` | `uuid` | `varchar(36)` | `char(36)` | |
| `references` | `belongs_to` | FK | FK | FK | `to:`, `on_delete:` (`:restrict`, `:cascade`, `:set_null`), `null:` |

- **Opções comuns:** `null:`, `default:`, `unique:` e `index:`.
- **`create_table`:** cria o `id` pelo `ids` resolvido (`id: :integer | :uuid`
  sobrescreve) e os timestamps (`timestamps: false` desliga).
- **Rollback:** `create_table`, `add`, `index` e `references` sabem se
  desfazer. O resto exige `up` e `down`.
- **Saídas de emergência:** `execute "SQL"` e `t.native :search, "tsvector"`,
  com aviso de que não é portável.
- **Validação antes de rodar:** o `boto db migrate` e o `boto test` montam um
  plano com as migrations pendentes e conferem tudo antes de executar
  qualquer SQL:
  - tipos e opções (com sugestão para erro de digitação);
  - nomes com o formato `[a-z_][a-z0-9_]*`;
  - tabelas e colunas existentes;
  - tipos das FKs contra as PKs;
  - reversibilidade.
  Cada erro aponta o arquivo e a linha.
- **Compatibilidade:** migrations em `Sequel.migration` continuam rodando, na
  mesma ordem e com o mesmo controle de versão.

### Tabelas sem `id`

```ruby
class Catalogo::ProductTag < Boto::Model
  id false
  timestamps false
  belongs_to :product
  belongs_to :tag
end
```

```ruby
Boto::Migration.define do
  create_table :product_tags, id: false, timestamps: false do |t|
    t.references :product
    t.references :tag
    t.primary_key [:product_id, :tag_id]      # chave composta, opcional
  end
end
```

- **Model:** `id false` tira o `id` implícito (`Boto::Model.id?` é falso).
- **Migration:** `create_table ..., id: false` não cria a coluna `id`;
  `t.primary_key [:a, :b]` declara uma chave composta (as colunas precisam
  existir na tabela).
- **Repository:** `where`, `all`, `find_by_<campo>`, `create`, `exists?`,
  `count` e `includes:` funcionam. `find`, `find!`, `update` e `delete`
  levantam um erro claro, com a dica de `where` e do novo
  `delete_where(**filtros)`, que existe em todo repository e exige ao menos
  um filtro. A conferência no boot exige que a tabela não tenha `id`.
- **Gerador:** `boto g model ... --no-id --no-timestamps`.

### `PORT` do processo num serviço sozinho

```bash
PORT=8080 BOTO_ENV=production bundle exec boto run catalogo   # escuta na 8080
```

- **Quando vale:** se o `boto run` sobe um único projeto (um serviço nomeado
  que não é gateway), a `PORT` do processo passa a valer. É assim que PaaS e
  Kubernetes entregam a porta.
- **Precedência nesse caso:** `--port` explícito, depois a `PORT` do processo,
  depois a `PORT` do `.env` do projeto, depois 3000.
- **Com vários projetos ou gateway:** nada muda. A `PORT` do processo continua
  ignorada, porque valeria para todos e daria conflito.
- **`app.env`:** a `PORT` continua trazendo a porta real.

### `boto g model`

```bash
boto g model catalogo product name:string{120} price:decimal{10,2} description:text? category:references
```

```
create apps/catalogo/models/product.rb
create apps/catalogo/test/models/product_test.rb
create apps/catalogo/repositories/product_repository.rb
create apps/catalogo/test/repositories/product_repository_test.rb
create apps/catalogo/db/migrations/20261128140000_create_products.rb
model Catalogo::Product  table products  id: uuid_v7  belongs_to: category
note: add has_many :products to Catalogo::Category if you need it
```

- **Uma lista de campos:** model, migration e repository saem da mesma lista.
  `{120}` é o tamanho, `{10,2}` a precisão, e `?` deixa o campo opcional.
- **`references`:** exige que o model alvo exista, porque ele diz o tipo da FK
  e a tabela. Sem ele, o erro sugere `generate category first`.
- **O outro lado da relação:** o comando não edita o model alvo; só avisa.
- **Sem a `boto-rb-data`:** gera só o model e o teste, e avisa:
  `skip repository and migration: boto-rb-data is not in the Gemfile (add gem "boto-rb-data" and run bundle install)`.
- **Opções:** `--skip-repository`, `--skip-migration`, `--skip-tests` e
  `--force` (model e repository; a migration é sempre nova).
- **Teste gerado do model:** testa de verdade a validação de cada campo. O do
  repository vem com `flunk`.
- **Comandos avulsos:** `boto g repository` e `boto g migration` continuam, e a
  migration avulsa passa a gerar `Boto::Migration.define`.

## Estrutura

```
gems/boto-rb/lib/boto/model.rb                          # Boto::Model: DSL, Invalid, NotLoadedError
gems/boto-rb/lib/boto/model/compiler.rb                 # initialize, leitores, with, ==, hash, to_h, deconstruct_keys
gems/boto-rb/lib/boto/model/association.rb              # belongs_to e has_many: nome, classe, FK, resolução no boot
gems/boto-rb/lib/boto/types/uuid.rb                     # Boto::Uuid (validação, normalização, OpenAPI)
gems/boto-rb/lib/boto/types/...                         # BigDecimal e json no catálogo comum de tipos
gems/boto-rb/lib/boto/solution/botofile.rb              # ids, database e o bloco do projeto
gems/boto-rb-data/lib/boto/database/type_catalog.rb     # tipo do Boto -> Sequel por adaptador, opções válidas
gems/boto-rb-data/lib/boto/migration.rb                 # Boto::Migration.define, create_table/alter_table, up/down
gems/boto-rb-data/lib/boto/migration/plan.rb            # validação das migrations pendentes antes de executar
gems/boto-rb-data/lib/boto/database/config_file.rb      # config/database.yml com ERB e env do projeto
gems/boto-rb-data/lib/boto/repository/including.rb      # includes: com uma consulta por associação
gems/boto-rb-data/lib/boto/repository/...               # id, timestamps, validação e conferência de tipos
gems/boto-rb/lib/boto/configuration.rb                  # liga o :database quando o database.yml existe
gems/boto-rb-cli/lib/boto/cli/commands/new.rb           # --database e o driver no Gemfile
gems/boto-rb-cli/lib/boto/cli/commands/add.rb           # database.yml e gem/driver no Gemfile
gems/boto-rb-cli/lib/boto/cli/support/model_blueprint.rb  # model, repository e migration a partir dos campos
gems/boto-rb-cli/templates/...                          # database.yml por driver, Gemfile do boto new
```

- **Na `boto-rb` (core):** o model, os tipos e o Botofile. O model não depende
  de banco, então serve também para projetos `library`.
- **Na `boto-rb-data`:** o banco, o catálogo, as migrations, o
  `database.yml` e o `includes:`.
- **Como o core liga o `:database` sem depender da gem:** o core consulta
  `Boto::Plugin` registrados como automáticos para o projeto. A `boto-rb-data`
  registra o `:database` com a condição "existe `config/database.yml`". É o
  mesmo mecanismo que um plugin de terceiro pode usar.

## Fase do roadmap

Fase 1/2: completa a camada de dados (0018) antes do template `microservice`
e do `boto g resource`, que vai usar o `boto g model`.

## Performance

- **Boot:**
  - compilação de cada model (métodos gerados uma vez);
  - resolução dos relacionamentos;
  - leitura do `database.yml`;
  - conferência das tabelas e tipos, uma consulta de estrutura por tabela.
- **Por request:**
  - construir um model valida tipo e restrições com código gerado, sem
    reflexão. É um objeto por registro, como o `Data`;
  - o `includes:` faz uma consulta por associação, com `IN`;
  - a validação de cada linha lida tem custo, e o cenário `db_repository` do
    benchmark mede antes e depois. A meta é ficar dentro da tolerância do CI.
- **Migrations:** a validação do plano roda só no `boto db migrate` e no
  `boto test`.

## Segurança

- **Validação em duas camadas:** o schema valida o que entra e sai pela API, e
  o model valida o dado de qualquer origem (API, worker, script ou banco).
  Nenhuma das duas pode ser desligada.
- **Segredos fora do YAML:** o `database.yml` lê o `env` do projeto, as senhas
  ficam no `.env` ou no ambiente, e o painel `/_boto` continua mascarando.
- **ERB do `database.yml`:** roda código do próprio repositório, como o
  `config/app.rb`. Nenhum valor externo entra no template.
- **Nomes validados:** tabelas, colunas e índices só com
  `[a-z_][a-z0-9_]*`, e valores sempre por parâmetro do Sequel. O
  `execute`/`native` é a única porta para SQL livre, e é explícita.
- **UUID:** o v7 revela quando o registro foi criado. A documentação recomenda
  o `uuid_v4` quando isso importar.
- **`includes:`:** só aceita relacionamentos declarados no model. Um nome
  desconhecido é erro, nunca um join montado por string.

## Compatibilidade

- **Minor, com uma obsolescência:**
  - `app.use :database, url:` dá aviso nesta versão e vira erro na próxima
    minor;
  - `Data` como `entity`, `Sequel.migration` e `models/` continuam funcionando.
- **Mudanças de comportamento:**
  - o `boto g model` passa a gerar `Boto::Model`, repository e migration;
  - o `boto g migration` passa a gerar `Boto::Migration.define`;
  - o `boto new` e o `boto add` passam a escrever a `boto-rb-data`, o driver e
    o `database.yml`.
- **CHANGELOG:**
  - Added: `Boto::Model`, `belongs_to`/`has_many`, `includes:`,
    `Boto::Migration`, o catálogo de tipos, `Boto::Uuid`, `BigDecimal` e json,
    `ids`, `database` e o bloco do projeto no Botofile, `config/database.yml`,
    o `:database` automático e `boto new --database`;
  - Changed: geradores de model e migration, `:id` seguindo a PK;
    `boto run <projeto>` respeita a `PORT` do processo;
  - Deprecated: `app.use :database, url:`.

## Testes planejados

- **`Boto::Model`:**
  - cada tipo e restrição, obrigatório e opcional, `Invalid` com todos os
    erros, sem conversão;
  - `with`, `==`, `hash`, `to_h` e pattern matching;
  - campos implícitos e `timestamps false`;
  - `belongs_to` e `has_many` com a convenção e com `model:`/`key:`, ciclos
    entre arquivos, `NotLoadedError`;
  - herança proibida e nomes reservados.
- **`Boto::Uuid`:** formatos válidos e inválidos, normalização, `422` no
  endpoint e OpenAPI.
- **Botofile:** `ids`, `database`, bloco do projeto, precedência e erros.
- **Catálogo e migrations:**
  - cada tipo por adaptador;
  - opções válidas e inválidas, `decimal` sem precisão, sugestão de nome;
  - `references` com integer e uuid, tipos divergentes;
  - `create_table` com id e timestamps;
  - rollback automático e `up`/`down`;
  - plano validado antes de qualquer SQL;
  - `Sequel.migration` antigo junto do novo.
- **`database.yml`:** ERB com o `env` do projeto, ambientes, chaves
  desconhecidas, campos separados e `url`.
- **`:database` automático:** liga com o arquivo, não liga sem ele, aviso do
  `app.use :database, url:` e `boto db` lendo o arquivo.
- **Repository:**
  - `includes:` em cada método, número de consultas;
  - `create` com v7, v4 e autoincremento, timestamps, `category:`;
  - validação na leitura;
  - conferência de tipos e FKs no boot;
  - `entity` em `Data` como hoje.
- **CLI:**
  - `boto new --database` (Gemfile e Botofile);
  - `boto add` (database.yml e linhas no Gemfile);
  - `boto g model` completo, sem a gem, `references` sem o alvo, opções.
- **`boto run` com um projeto:** `PORT` do processo usada, `--port` vencendo,
  `.env` do projeto depois, e ignorada com vários projetos ou gateway.
- **De ponta a ponta:** solution nova com Postgres e SQLite, `boto g model`
  para `category` e `product`, `boto db migrate`, endpoints com `includes:`,
  `/health/ready` com o check do banco.
- **Benchmark:** `db_repository` antes e depois.

## Alternativas descartadas

- **ORM próprio sobre o `pg`:** reescreveria pool, tipos, SQL, migrations e
  leitura de estrutura, e perderia o SQLite dos testes. O Repository custa
  cerca de 3% sobre o Sequel, e nada mostra o Sequel como gargalo.
- **Expor o Sequel nas migrations:** prenderia todos os projetos ao Sequel.
- **`Data` por baixo do `Boto::Model`:** obrigaria a devolver outra classe no
  `new` ou a alocar dois objetos por registro.
- **Herdar o model do `Sequel::Model` (ActiveRecord):** mistura dados,
  persistência e regras na mesma classe.
- **`has_many` no repository e `many:` no model:** dois lugares para a mesma
  relação.
- **Classe (constante) no `belongs_to`:** recriaria o ciclo de carregamento
  quando os dois lados se citam.
- **Carregamento implícito ao acessar a associação:** esconderia consultas
  (N+1) e quebraria a imutabilidade.
- **`has_one` e muitos-para-muitos agora:** fora do escopo pedido. Podem vir
  depois sobre o mesmo mecanismo.
- **Conversão de tipos no model:** a conversão é da borda (schema). No model,
  um tipo errado é um bug, não uma entrada.
- **Arquivo `Botofile.project`:** um terceiro lugar de configuração. O bloco
  do projeto no Botofile resolve.
- **`app.use :database, url:` como único lugar (decisão da 0018):** o
  `database.yml` passa a ser o único lugar, com um bloco por ambiente e o
  plugin ligado sozinho.
- **`Boto::Entity` e pasta `entities/`:** o nome `Model` e a pasta `models/`
  já são conhecidos e continuam.
