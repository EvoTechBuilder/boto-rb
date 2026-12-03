<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/assets/boto-logo-dark.svg">
  <img src="site/assets/boto-logo.svg" alt="Boto" height="72">
</picture>

**Framework Ruby para APIs e microservices, organizado em solutions.**

[![Gem](https://img.shields.io/gem/v/boto-rb-cli?label=boto-rb-cli&color=cc342d)](https://rubygems.org/gems/boto-rb-cli)
[![CI](https://github.com/EvoTechBuilder/boto-rb/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/EvoTechBuilder/boto-rb/actions/workflows/ci.yml)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.4-cc342d)](https://www.ruby-lang.org/)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Primeiros passos](#primeiros-passos) ·
[Endpoints](#endpoints) ·
[Plugins](#plugins) ·
[CLI](#referência-do-cli) ·
[Changelog](CHANGELOG.md)

</div>

---

O Boto organiza um sistema Ruby em **projetos isolados** (APIs, bibliotecas e,
em breve, workers e frontends) dentro de uma mesma **solution**, com
referências explícitas entre eles. No desenvolvimento, tudo roda num processo
só. Em produção, cada serviço roda separado, sem mudar o código.

```bash
gem install boto-rb-cli
boto new loja && cd loja
bundle install
boto add webapi pedidos
boto run
```

Open source, sob a licença [MIT](LICENSE), mantido pela
[Evo Tech Builder](https://github.com/EvoTechBuilder).

## Sumário

- **Visão geral**
  - [Por que o Boto](#por-que-o-boto)
  - [Requisitos](#requisitos)
  - [Primeiros passos](#primeiros-passos)
- **Conceitos**
  - [Botofile](#botofile)
  - [Estrutura de pastas](#estrutura-de-pastas)
  - [Namespaces e isolamento](#namespaces-e-isolamento)
  - [Organizando o projeto](#organizando-o-projeto)
  - [Gems de cada projeto](#gems-de-cada-projeto)
- **Construindo uma API**
  - [Endpoints](#endpoints)
  - [Versões da API](#versões-da-api)
  - [Schemas](#schemas)
  - [Upload de arquivos](#upload-de-arquivos)
  - [Operations](#operations)
  - [Async e concorrência](#async-e-concorrência)
  - [Tempo real (server-sent events)](#tempo-real-server-sent-events)
  - [Banco de dados](#banco-de-dados)
  - [Erros](#erros)
- **Plugins**
  - [Configurando plugins](#plugins)
  - [Plugins disponíveis](#plugins-disponíveis)
  - [Ordem de execução](#ordem-de-execução)
  - [Autenticação](#autenticação)
  - [Middlewares](#middlewares)
  - [Configuração por ambiente](#configuração-por-ambiente)
  - [Variáveis e arquivos `.env`](#variáveis-e-arquivos-env)
  - [OpenAPI e Swagger UI](#openapi-e-swagger-ui)
  - [Telemetria](#telemetria)
- **Operação**
  - [Rodando a solution](#rodando-a-solution)
  - [Gateway e painel `/_boto`](#gateway-e-painel-_boto)
  - [Deploy](#deploy)
  - [Gerando código](#gerando-código)
  - [Testes](#testes)
- **Referência**
  - [CLI](#referência-do-cli)
  - [Estendendo o Boto](#estendendo-o-boto)
  - [Gems](#gems)
- **Projeto**
  - [Contribuindo](#contribuindo)
  - [Licença](#licença)

## Por que o Boto

Uma *solution* reúne vários projetos com referências explícitas entre eles.
Sem isso, um sistema Ruby costuma virar um monólito, ou cada serviço vive num
repositório com cópias do código compartilhado.

| | |
|---|---|
| **Uma solution, vários projetos** | O [`Botofile`](#botofile) declara os projetos e quem referencia quem. |
| **Isolamento de verdade** | Um projeto só enxerga o código dos projetos que referencia. O `boto check` aponta qualquer violação. |
| **Um processo no dev, serviços em produção** | O `boto run` sobe a solution inteira num processo, sem mudar o código. |
| **Contratos declarados uma vez** | O mesmo [schema](#schemas) valida a entrada, serializa a saída e gera o [OpenAPI](https://www.openapis.org/). |
| **Desempenho** | [Rack 3](https://github.com/rack/rack), [Falcon](https://github.com/socketry/falcon) (async, fibers), roteador radix compilado no boot e poucas alocações por request. O CI compara com Roda e Sinatra e falha em caso de regressão ([benchmarks](benchmarks/README.md)). |

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Requisitos

- [Ruby](https://www.ruby-lang.org/) **3.4** ou mais novo. O Boto acompanha as
  versões mantidas pelo core team do Ruby.
- [Bundler](https://bundler.io/).

## Primeiros passos

```bash
gem install boto-rb-cli

boto new loja                # cria a solution: Botofile, Gemfiles, bin/, AGENTS.md, .ruby-version...
cd loja
bin/setup                    # bundle install, .env a partir dos .env.example, migrations

bin/boto add library dominio # cria libs/dominio
bin/boto add webapi pedidos  # cria apps/pedidos, com Gemfile, Dockerfile e bin/
bin/boto ref pedidos dominio # pedidos passa a enxergar Dominio::
bin/boto bundle              # instala as gems dos projetos novos

bin/dev                      # sobe os serviços HTTP em http://127.0.0.1:3000, 3001...
bin/boto test                # roda os testes de todos os projetos
```

### Dev container

`boto new loja --dev-container` gera `.devcontainer/`, que VS Code, RubyMine,
Zed e GitHub Codespaces abrem como ambiente de desenvolvimento:

- `Dockerfile`: imagem oficial `ruby` na versão da solution, usuário `boto`
  (não `root`), `BOTO_HOST=0.0.0.0` e, com postgres ou mysql, o cliente do
  banco.
- `devcontainer.json`: roda o `bin/setup` ao criar o container, sugere a
  extensão Ruby LSP e encaminha as portas 3000 a 3004 (`forwardPorts`), as
  que o `boto run` usa: o gateway ou o primeiro serviço na 3000, e os
  seguintes na sequência. Com mais serviços, acrescente as portas na lista.
- `compose.yaml` (só com `--database postgres` ou `mysql`): sobe o banco
  junto, na mesma rede do container, então o `localhost` das URLs padrão do
  `config/database.yml` já funciona. O banco aceita conexão sem senha e não
  publica porta: é só para development.

O `boto db migrate` não cria o banco; com postgres ou mysql, crie o de cada
projeto antes (`createdb loja_pedidos_development` ou
`mysql -uroot -e "create database loja_pedidos_development"`).

### Scripts `bin/`

| Script | O que faz |
|---|---|
| `bin/boto` | O `boto` da solution, na versão do `Gemfile.lock`, sem `bundle exec`. |
| `bin/setup` | Prepara um clone novo: `bundle install`, cria cada `.env` a partir do `.env.example` (sem sobrescrever) e roda as migrations. Pode rodar de novo. |
| `bin/dev` | `bin/boto run`, repassando os argumentos. |
| `bin/console` | IRB com a solution inteira carregada. |

Cada projeto tem também o seu `bin/`, que já preenche o projeto nos
comandos:

```bash
cd apps/pedidos
bin/boto test                  # = boto test pedidos
bin/boto db migrate            # = boto db migrate pedidos
bin/boto generate model order "total:decimal{10,2}"
bin/console                    # IRB só com pedidos e suas refs
```

> [!TIP]
> As pastas `apps/`, `libs/` e `workers/` não vêm vazias no `boto new`: cada
> uma nasce no primeiro `boto add` de um projeto daquele tipo.

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Conceitos

### Botofile

O arquivo na raiz que descreve a solution. Cada projeto declara o template e
as referências:

```ruby
solution "loja"

database :sqlite             # driver padrão dos projetos (sqlite, postgres, mysql)
ids :uuid_v7                 # chave primária padrão (integer, uuid_v7, uuid_v4)

project "dominio", template: :library
project "pedidos", template: :webapi, refs: %w[dominio]
project "legado",  template: :webapi do
  database :postgres         # o bloco sobrescreve a solution
  ids :integer
  generators tests: false
end
```

O Boto valida o arquivo: uma referência a um projeto que não existe, ou um
ciclo entre projetos, é erro. O `boto graph` mostra o grafo de dependências.

### Estrutura de pastas

```
loja/
├── Botofile
├── Gemfile                   # gems da solution: o framework, ferramentas e o grupo test
├── Gemfile.projects          # gerado pelo `boto bundle` a partir dos Gemfiles dos projetos
├── Gemfile.lock              # um só para a solution
├── .dockerignore
├── apps/                     # projetos webapi
│   └── pedidos/
│       ├── Gemfile           # gems deste projeto
│       ├── Dockerfile        # imagem deste serviço (veja Deploy)
│       ├── config/
│       │   ├── app.rb           # ajustes do projeto (api_version, middleware, uploads...)
│       │   ├── plugins.rb       # plugins do projeto, na ordem em que rodam
│       │   └── environments/    # <env>/app.rb e <env>/plugins.rb, por ambiente
│       ├── endpoints/        # um endpoint por classe
│       ├── middlewares/      # middlewares próprios do projeto
│       ├── schemas/          # contratos de entrada e saída
│       ├── operations/       # regras de negócio (casos de uso)
│       ├── models/           # persistência
│       └── test/             # testes do projeto
└── libs/                     # projetos library: schemas/, operations/, models/ e test/
```

### Namespaces e isolamento

Cada projeto tem um namespace derivado do nome. O
[Zeitwerk](https://github.com/fxn/zeitwerk) carrega `endpoints/`, `schemas/`,
`operations/` e `models/` sob ele:

| Arquivo | Constante |
|---|---|
| `apps/pedidos/endpoints/users/show.rb` | `Pedidos::Users::Show` |
| `apps/pedidos/schemas/user_schema.rb` | `Pedidos::UserSchema` |
| `libs/dominio/operations/search_users.rb` | `Dominio::SearchUsers` |

Isso evita colisões quando a solution roda num processo só e reforça o
isolamento: `pedidos` usa `Dominio::` porque referencia `dominio`. O
`boto check` aponta o uso do namespace de um projeto sem a referência.

### Organizando o projeto

As pastas padrão são as que o `boto add` cria: `endpoints/`, `middlewares/`,
`operations/`, `models/`, `repositories/`, `schemas/` e `db/migrations/`. Para
outra arquitetura, declare as pastas no `Botofile`, com `paths:` ou com o bloco
`paths` do projeto:

```ruby
# Botofile
project "pedidos", template: :webapi,
        paths: { models: "domain/models", repositories: "infra/repositories",
                 endpoints: "http/endpoints", migrations: "infra/db/migrations" }

# ou no bloco, como o generators
project "pedidos", template: :webapi do
  paths models: "domain/models", ignore: %w[scripts]
end
```

- **Pastas declaradas:** as chaves `endpoints`, `middlewares`, `operations`,
  `models`, `repositories`, `schemas` e `migrations` aceitam uma pasta
  relativa ao projeto. A pasta declarada ocupa o lugar da padrão e é raiz:
  `domain/models/order.rb` vira `Pedidos::Order`.
- **Middlewares:** a pasta de middlewares (a padrão ou a declarada) é a
  exceção: carrega sob `Pedidos::Middlewares`. `middlewares/request_id.rb`
  vira `Pedidos::Middlewares::RequestId`, e `middlewares/auth/user_token.rb`
  vira `Pedidos::Middlewares::Auth::UserToken`.
- **Pastas extras:** qualquer outra pasta do projeto com `.rb` é carregada sob o
  namespace do projeto, com o nome da pasta. `utils/money.rb` vira
  `Pedidos::Utils::Money`, e `domain/services/pricing.rb` vira
  `Pedidos::Domain::Services::Pricing`.
- **Nunca carregadas:** as pastas reservadas (`config`, `db`, `test`, `bin`,
  `tmp`, `log`, `vendor`, `public`, `node_modules`, `script` e `scripts`), as
  que começam com ponto, os `.rb` soltos na raiz do projeto e as de `ignore:`.
  `ignore:` lista pastas que não são código, como scripts.
- **Caminhos:** `paths:` fica dentro do projeto. Caminho com `..`, absoluto ou
  vazio é recusado pelo `Botofile`, com a linha do erro. Um link simbólico para
  fora do projeto também faz o boot falhar.

Uma pasta extra com `.rb` que não define a constante do seu caminho faz o boot
falhar. A correção é mover o arquivo ou pôr a pasta em `ignore:`. Use
`boto check` para ver quais pastas extras estão sendo carregadas.

As ferramentas seguem o `paths:`: `boto g` grava no caminho declarado, `boto db`
lê a pasta de migrations, o reload do `boto run` vigia as pastas carregadas e o
`boto check` confere o isolamento nelas. `boto add` continua criando a estrutura
padrão.

### Gems de cada projeto

Cada projeto declara as gems que usa no próprio `Gemfile`. As referências
entre projetos ficam no Botofile, nunca no Gemfile.

```ruby
# apps/pedidos/Gemfile
source "https://rubygems.org"

gem "boto-rb-security"   # gems do Boto sem versão: vale a da solution
gem "boto-rb-data"
gem "stripe", "~> 12.0"

source "https://gems.empresa.com.br" do
  gem "auth-interno", "~> 2.0"
end
```

Depois de mudar um Gemfile de projeto, rode `boto bundle`. Ele junta os
Gemfiles no `Gemfile.projects` (cada gem uma vez, num grupo por projeto) e
roda o `bundle install`; argumentos vão para o Bundler
(`boto bundle update stripe`).

- **Uma versão por gem na solution:** em desenvolvimento tudo roda num
  processo, então há um só `Gemfile.lock`. Restrições compatíveis se combinam
  (`>= 6.0` e `~> 6.19`); versões incompatíveis, a mesma gem de fontes
  diferentes ou com opções diferentes são recusadas, com arquivo e linha.
- **Gems privadas** (servidor da empresa, `git:`, `path:`) funcionam como em
  qualquer Gemfile. As credenciais ficam no `bundle config` ou em variáveis
  `BUNDLE_*`, nunca no Gemfile.
- **O `Gemfile` da raiz** é seu, para o que vale para a solution inteira:
  ferramentas como o `rubocop`, gems de template e o grupo `test`. Uma gem não
  pode estar nele e num projeto ao mesmo tempo.
- **`boto check`** acusa um `Gemfile.projects` desatualizado e um plugin
  ligado num projeto cuja gem ele (ou suas refs) não declara. Em
  desenvolvimento a gem estaria carregada por outro projeto, e o erro só
  apareceria na imagem do serviço.

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Endpoints

Um endpoint por classe, herdando de `Boto::Endpoint`. A classe declara a rota,
os params tipados e o retorno. A lógica fica em `call`, que recebe os params
como keyword args. Não existe arquivo de rotas: tudo o que está em
`endpoints/` é descoberto no boot.

```ruby
# apps/pedidos/endpoints/users/show.rb
class Pedidos::Users::Show < Boto::Endpoint
  get "/users/:id"
  summary "Mostra um usuário"
  param :id, Integer, min: 1
  returns Pedidos::UserSchema
  errors 404

  USERS = { 1 => { id: 1, name: "Ana" } }.freeze

  def call(id:)
    USERS[id] or not_found("user #{id} not found")
  end
end
```

| Declaração | O que faz |
|---|---|
| `get`, `post`, `put`, `patch`, `delete`, `query` | Verbo e rota. O `HEAD` responde a partir do `get`. |
| `param :nome, Tipo, ...` | Param tipado. Os do path vêm da rota; os demais, da query string ou do corpo JSON. Opções: `required: false`, `default:`, `min:`, `max:`, `enum:` e `pattern:`. Listas usam colchetes: `[Integer]`. |
| `body Schema` | Corpo validado pelo schema, entregue ao `call` como `body:`. |
| `returns Schema` / `returns [Schema]` | Serializa a saída. Sem `returns`, o retorno vira JSON direto, e `nil` vira `204`. |
| `status 201` | Status de sucesso. |
| `summary "..."` / `errors 404, 409` | Documentação no OpenAPI. |
| `skip :plugin` / `authenticate :estratégia, ...` | Exceções aos [plugins](#plugins) do projeto. `authenticate` também aceita uma [estratégia do projeto](#autenticação). |
| `authorize { \|principal, id:\| ... }` | Regra de acesso depois do `:auth`: falso responde `403`. O bloco recebe o principal e os params que declarar. |
| `rate_limit limit:, period:, key:` | Limite próprio do endpoint, por um param, um campo do body ou um bloco (ex.: tentativas de login por email). Passou, `429`. |
| `middleware Classe, ...` | [Middleware](#middlewares) só deste endpoint. |

Só os params declarados chegam ao `call`, já convertidos para o tipo.

**O verbo `query`** corresponde ao método HTTP
[QUERY](https://datatracker.ietf.org/doc/draft-ietf-httpbis-safe-method-w-body/):
seguro e idempotente como o GET, mas com a consulta no corpo. Serve para
buscas que não cabem na query string.

```ruby
# apps/pedidos/endpoints/users/search.rb
class Pedidos::Users::Search < Boto::Endpoint
  query "/users/search"
  body Pedidos::UserFilterSchema
  returns [Pedidos::UserSchema]

  def call(body:) = Dominio::SearchUsers.call(body)
end
```

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

### Versões da API

```
apps/catalogo/endpoints/
├── v1/products/show.rb      # Catalogo::V1::Products::Show  ->  GET /v1/products/:id
├── v2/products/show.rb      # Catalogo::V2::Products::Show  ->  GET /v2/products/:id
└── sessions/create.rb       # sem versão                    ->  POST /sessions
```

```ruby
class Catalogo::V2::Products::Show < Boto::Endpoint
  get "/products/:id"        # a pasta v2/ acrescenta o /v2
  returns Catalogo::V2::ProductSchema
end
```

- **A pasta define a versão:** não há nada para declarar. Escrever `/v2` na
  rota de um endpoint em `v2/` é erro no boot.
- **Versão obsoleta:** `app.api_version :v1, deprecated: true, sunset: "2027-06-30"`
  no `config/app.rb`. As respostas da v1 levam `Deprecation: true` e `Sunset`,
  e as operações dela saem com `deprecated` no OpenAPI.
- **OpenAPI por versão:** `/openapi/v1.json` e `/openapi/v2.json` (ao lado do
  `path:` do `:openapi`, com o mesmo `auth:`) trazem a versão e os endpoints
  sem versão; `/openapi.json` continua com tudo. O Swagger UI e o Scalar mostram
  um seletor, com a versão mais nova primeiro.
- **CLI:** `boto g endpoint catalogo v2/products/show` gera `GET /v2/products/:id`
  e procura os schemas em `schemas/v2/` primeiro; `boto openapi catalogo --api v2`
  grava só a v2.

## Schemas

```ruby
# apps/pedidos/schemas/user_schema.rb
class Pedidos::UserSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 80
  field :email, String, pattern: /\A[^@\s]+@[^@\s]+\z/
  field :role, String, enum: %w[admin customer]
  field :tags, [String], required: false
  field :address, Pedidos::AddressSchema, required: false
end
```

| | |
|---|---|
| **Tipos** | `String`, `Integer`, `Float`, `Boto::Boolean`, `Date`, `Time`, listas (`[Tipo]`) e outros schemas. |
| **Restrições** | `min:` e `max:` (valor, tamanho do texto ou número de itens), `enum:`, `pattern:` (sempre ancorado com `\A` e `\z`) e `required: false`. |
| **Usos** | Validar a entrada (`body`), serializar a saída (`returns`) e gerar os componentes do OpenAPI. |

## Upload de arquivos

Um campo `Boto::FormFile` no schema do `body` faz o endpoint receber
`multipart/form-data`:

```ruby
# apps/catalogo/schemas/product_image_schema.rb
class Catalogo::ProductImageSchema < Boto::Schema
  field :image, Boto::FormFile, max: 5 * 1024 * 1024, types: %w[image/png image/jpeg]
  field :manuals, [Boto::FormFile], max: 3, types: %w[application/pdf], required: false
  field :alt, String, max: 120, required: false
end

# apps/catalogo/endpoints/products/images/create.rb
class Catalogo::Products::Images::Create < Boto::Endpoint
  post "/products/:id/images"
  param :id, Integer
  body Catalogo::ProductImageSchema

  def call(id:, body:)
    body.image.open { |io| ... }   # também filename, content_type, size, path e read
  end
end
```

| | |
|---|---|
| **Tipo do arquivo** | Detectado pelos bytes (gem `marcel`), nunca pelo nome ou pelo `Content-Type` do cliente. `types:` é obrigatório e aceita qualquer tipo MIME e curinga (`image/*`). Formatos de texto (CSV, JSON, TXT) usam a extensão e precisam ser texto de verdade. |
| **Limites** | `max:`/`min:` em bytes por arquivo; numa lista, `max:` conta os arquivos. O corpo inteiro tem o limite de `app.uploads max_size:` (padrão 10 MiB), que não pode passar do limite de multipart do Rack (10 GiB, `RACK_MULTIPART_PARSER_BYTESIZE_LIMIT`): o boot falha. Arquivos muito grandes devem ir direto para o armazenamento (URL pré-assinada). |
| **Respostas** | 413 acima do limite, 415 se o corpo não for multipart, 422 por tipo, tamanho ou campo faltando (`image`, `manuals[1]`). |
| **Arquivo temporário** | Apagado ao fim do request; para guardar, copie antes de responder. O nome (`filename`) já vem sem diretórios nem bytes de controle. |
| **OpenAPI** | O corpo sai como `multipart/form-data`, e o Swagger UI e o Scalar mostram o seletor de arquivo. |

Tipos que o `marcel` não conhece e conjuntos nomeados ficam no `config/app.rb`:

```ruby
Boto.configure do |app|
  app.uploads max_size: 20 * 1024 * 1024
  app.file_type "application/x-rh-export", signature: "RHX1", extensions: %w[rhx]
  app.file_type "application/x-legacy", check: ->(io) { io.read(4) == "LGC1" }
  app.file_types :gallery, app.env.fetch("GALLERY_TYPES", "image/png,image/jpeg").split(",")
end

field :photo, Boto::FormFile, types: :gallery
```

Um tipo desconhecido em `types:` ou num conjunto é erro no boot. Nos testes,
o próprio Rack monta o multipart:

```ruby
file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file })
```

## Operations

Regras de negócio ficam em `operations/`, como subclasses de
`Boto::Operation`. A operation é chamada com `.call`, que sempre devolve um
`Boto::Operation::Result`:

```ruby
# apps/catalogo/operations/create_product.rb
class Catalogo::CreateProduct < Boto::Operation
  def initialize(input, repository: Catalogo::Products)
    super(input)
    @repository = repository
  end

  def call
    return failure(:conflict, "a product named #{input.name} already exists") if @repository.exists?(input.name)

    @repository.create(input)              # um retorno comum vira success(...)
  end
end
```

```ruby
result = Catalogo::CreateProduct.call(input)
result.success?          # true ou false
result.value             # o valor, no sucesso
result.failure.code      # :conflict, na falha
result.value!            # o valor, ou levanta Boto::Operation::FailedError
```

- **Sucesso implícito, falha explícita:** qualquer retorno vira sucesso, e só
  `failure(:codigo, "mensagem", **details)` é falha. Exceções continuam sendo
  exceções (bug vira `500`).
- **`new` é privado:** a única entrada é o `.call`, com uma instância nova por
  chamada. Dependências entram pelo `initialize`, o que facilita os testes.
- **No endpoint:** devolver o `Result` basta. O sucesso segue o `returns` e o
  `status`, e a falha vira problem+json com o status do código, mais o campo
  `code` na resposta. Os `details` nunca vão para o cliente.

  ```ruby
  def call(body:) = Catalogo::CreateProduct.call(body)
  ```

  | `code` | Status |
  |---|---|
  | `:not_found` | 404 |
  | `:conflict` | 409 |
  | `:unauthorized` | 401 |
  | `:forbidden` | 403 |
  | `:invalid` e qualquer outro | 422 |

## Async e concorrência

O Boto é async sem configuração: o Falcon atende cada request numa fiber, e
todo IO de código Ruby comum (banco com `pg`, Redis, `Net::HTTP`, `sleep`)
cede a vez para os outros requests enquanto espera. Não existe `async` nem
`await`: você escreve código sequencial e ele já é não bloqueante.

Para fazer vários IOs ao mesmo tempo dentro de um request, use o
`concurrently`, o equivalente ao `Promise.all`:

```ruby
class Pedidos::Users::Show < Boto::Endpoint
  get "/users/:id"
  param :id, Integer
  returns UserProfileSchema

  def call(id:)
    user, orders = concurrently(
      -> { Pedidos::UserRepository.find!(id) },
      -> { Pedidos::OrderRepository.where(user_id: id, limit: 10) }
    )
    { user:, orders: }
  end
end
```

- **Onde:** em endpoints, operations e middlewares, e como
  `Boto.concurrently` em qualquer lugar.
- **Resultado:** os valores voltam na ordem dos blocos. Se algum levantar, o
  `concurrently` espera os outros terminarem e levanta o primeiro erro pela
  ordem dos blocos.
- **`timeout:`** em segundos: estourado, levanta
  `Boto::Concurrency::Timeout`.
- **Nos testes:** sem o servidor (chamando `call` direto), os blocos rodam em
  sequência, com o mesmo resultado.
- **Dentro de `transaction`:** levanta `Boto::Concurrency::TransactionError`.
  Os blocos usariam outras conexões do pool e gravariam fora da transação.

Código que segura a CPU ou um driver bloqueante trava todos os requests do
processo. Em development, o `boto run` avisa quando o reactor fica bloqueado
por mais de 100 ms, e o `boto check` avisa sobre drivers bloqueantes
conhecidos (`mysql2`: use o `trilogy`).

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Tempo real (server-sent events)

Um endpoint declara os eventos que manda e devolve um `stream`. O
`subscribe` vem antes do snapshot: o que for publicado entre os dois fica na
fila, e o `after:` descarta o que o snapshot já mostrou.

```ruby
# apps/pedidos/endpoints/orders/updates.rb
class Pedidos::Orders::Updates < Boto::Endpoint
  get "/orders/:id/updates"
  param :id, Integer
  events status: OrderStatusSchema, item: ItemSchema

  def call(id:)
    updates = subscribe("orders:#{id}")
    order = Orders.find(id) or not_found

    stream(updates) do |events|
      events.emit :status, order, id: order.version
      events.forward updates, after: order.version
    end
  end
end

# qualquer endpoint, operation ou middleware do projeto
publish("orders:#{order.id}", :status, order, id: order.version)
```

- **Peças:** `events.emit(evento, dado, id:)`, `events.forward(inscrição,
  after:)` (repassa o que chega, com heartbeat enquanto espera),
  `events.close(reconnect: false)` (manda `boto.end`) e `events.last_id` (o
  `Last-Event-ID` de quem reconectou). `events` não combina com `returns`,
  `body` nem `status`.
- **Pub/sub:** `plugin.use :pubsub` no `config/plugins.rb`. Sem `store:`, a
  fila fica em memória e serve a solution inteira num processo (dev, ou
  produção com um processo). Com vários processos, use
  `store: Boto::Redis::PubSubStore.new(url: ENV.fetch("REDIS_URL"), solution: "loja")`
  (gem `boto-rb-redis`); o `boto check` avisa. `publish` dentro de
  `transaction` levanta erro: publique depois do commit.
- **Limites** (`config/app.rb`): `app.streams heartbeat: 15,
  max_duration: 3600, max_connections: 1_000, max_per_client: 20,
  queue_size: 100`. Acima deles, 503 ou 429 com `Retry-After`. Um cliente que
  não lê enche a fila e é desligado (`overflow`); ele reconecta com o
  `Last-Event-ID`.
- **Shutdown:** o drain recusa streams novos, fecha os abertos e corta, no
  prazo, os que não terminaram. O cliente reconecta noutro processo.
- **Cliente TypeScript:** cada operação com eventos ganha um `subscribe`
  tipado, que reconecta com backoff e para no `boto.end`.

  ```ts
  const sub = pedidos.ordersUpdates.subscribe({ id: 42 }, {
    status: (order) => setStatus(order.status),
    item: (item) => addItem(item),
  });
  sub.done.catch(showError); // 4xx: parou de vez
  sub.stop();
  ```

**Garantias e limitações:**

- Entrega no máximo uma vez: nem a memória nem o Redis Pub/Sub guardam
  eventos. Replay depois de uma queda é do projeto (o snapshot com `after:`).
- A autorização vale na abertura; uma permissão revogada dura até o
  `max_duration`.
- `max_connections` e `max_per_client` são por processo, não globais.
- O padrão de 1 000 conexões é provisório: o benchmark `sse` mede cerca de
  110 KiB por stream parado e o p99 de entrega cresce num canal com milhares
  de assinantes (veja `benchmarks/README.md`).
- WebSocket fica para depois.

## Banco de dados

A gem [`boto-rb-data`](gems/boto-rb-data), que o `boto new` já coloca no
Gemfile, traz models tipados, repositórios, relacionamentos e migrations, sobre
o [Sequel](https://sequel.jeremyevans.net/), que fica escondido.

### Configuração

```bash
boto new loja                      # SQLite por padrão; --database postgres | mysql
boto add webapi catalogo           # gera apps/catalogo/config/database.yml
```

```yaml
# apps/catalogo/config/database.yml
development:
  url: "<%= env.fetch("DATABASE_URL", "sqlite://db/development.sqlite3") %>"
  pool: 5
test:
  url: "<%= env.fetch("DATABASE_URL", "sqlite://db/test.sqlite3") %>"
production:
  url: "<%= env.fetch("DATABASE_URL") %>"
  pool: <%= env.fetch("DB_POOL", "10") %>
```

- **O plugin `:database` liga sozinho** quando o projeto tem
  `config/database.yml`: conecta no boot, confere as tabelas e entra no
  `/health/ready`. Não há `plugin.use :database` no `config/plugins.rb`.
- **O ERB lê o `env` do projeto** (`.env` e processo). Senhas ficam fora do
  arquivo, e só o ambiente lido precisa das variáveis dele.
- **SQLite relativo à pasta do projeto:** `sqlite://db/development.sqlite3` fica
  em `apps/catalogo/db/`. Coloque a URL entre aspas no YAML.

### Models

```ruby
# apps/catalogo/models/category.rb
class Catalogo::Category < Boto::Model
  field :name, String, min: 1, max: 80
  has_many :products
end

# apps/catalogo/models/product.rb
class Catalogo::Product < Boto::Model
  field :name,  String, max: 120
  field :price, BigDecimal, min: 0, precision: 10, scale: 2
  field :description, String, required: false, text: true
  belongs_to :category
end
```

- **Tipados e estritos:** o mesmo `field` dos schemas (`String`, `Integer`,
  `Float`, `BigDecimal`, `Boto::Boolean`, `Date`, `Time`, `Boto::Uuid`,
  `Boto::Json`, com `required:`, `min:`, `max:`, `pattern:` e `enum:`). O `new`
  e o `with` validam tudo, sem converter, e levantam `Boto::Model::Invalid` com
  todos os erros.
- **Imutáveis e por valor**, como um `Data`: `with`, `==`, `to_h` e pattern
  matching.
- **`id`, `created_at` e `updated_at` implícitos.** O tipo do `id` vem do
  `ids` do Botofile (`:integer`, `:uuid_v7` ou `:uuid_v4`). `timestamps false`
  desliga os timestamps.
- **Relacionamentos pelo nome:** `belongs_to :category` cria `category_id`, e
  `has_many :products` acha `Catalogo::Product` pela convenção (`model:` e
  `key:` sobrescrevem). Ler um relacionamento não carregado levanta
  `Boto::Model::NotLoadedError`.

### Repositórios

```ruby
class Catalogo::ProductRepository < Boto::Repository
  entity Catalogo::Product
  table :products
end
```

```ruby
repo = Catalogo::ProductRepository
repo.find(1, includes: :category)          # model ou nil (find! levanta NotFound)
repo.all(order: :name, limit: 50, includes: [:category])
repo.where(price: 10..50, order: :price)   # igualdade, Range, Array (IN) e nil (IS NULL)
repo.find_by_name("Caneca")
repo.exists?(name: "Caneca")
repo.count
repo.create(name: "Caneca", price: BigDecimal("39.9"), category: categoria)
repo.update(1, price: BigDecimal("29.9"))
repo.delete(1)
repo.transaction { ... }
```

- **`includes:` sem N+1:** uma consulta por relacionamento, nunca uma por
  registro.
- **Validação antes do SQL:** `create` e `update` montam o model primeiro. O
  `id` (UUID v7, v4 ou autoincremento) e os timestamps são preenchidos pelo
  repositório.
- **O boot confere cada repositório contra a tabela:** colunas, tipos e o
  repositório de cada relacionamento.
- **Erros do banco:** `UniqueViolation` e `ForeignKeyViolation`, sem os valores
  na mensagem.
- **Consulta própria:** o método privado `query { |dataset| ... }`.

### Tabelas sem `id`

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

### Migrations

```ruby
# apps/catalogo/db/migrations/20261128140000_create_products.rb
Boto::Migration.define do
  create_table :products do |t|              # id e timestamps pelo ids do projeto
    t.string :name, null: false, size: 120
    t.decimal :price, null: false, precision: 10, scale: 2
    t.text :description
    t.references :category                   # category_id com o tipo da PK, e a FK
  end
end
```

- **Tipos do Boto** (`string`, `text`, `integer`, `bigint`, `float`, `decimal`,
  `boolean`, `date`, `time`, `json`, `uuid`, `references`), traduzidos para
  Postgres, SQLite e MySQL.
- **Validadas antes de rodar:** o `boto db migrate` confere todas as
  pendentes (tipos, opções, nomes, tabelas, colunas, tipos das FKs) e não
  executa nada se houver erro, com o arquivo e a linha.
- **Rollback automático** para `create_table`, `add`, `index` e `references`;
  `up`/`down` e `execute` para o resto. Migrations antigas em
  `Sequel.migration` continuam rodando.

### Gerando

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

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Erros

As respostas de erro seguem o formato *Problem Details*
([RFC 9457](https://www.rfc-editor.org/rfc/rfc9457)), com
`content-type: application/problem+json`:

```json
{ "type": "about:blank", "title": "Unprocessable Content", "status": 422,
  "errors": [{ "param": "id", "message": "must be greater than or equal to 1" }] }
```

| Situação | Status |
|---|---|
| Param ou corpo inválido | `422`, com a lista de `errors` |
| Rota inexistente | `404` |
| Verbo não suportado | `405`, com o header `Allow` |
| `not_found`, `bad_request`, `unprocessable`, `unauthorized` no endpoint | `404`, `400`, `422`, `401` |
| `authorize` que nega | `403` |
| `rate_limit` do endpoint estourado | `429`, com `Retry-After` |
| Exceção não tratada | `500`, com detalhes só em development |

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Plugins

Recursos transversais são plugins ligados no projeto, em `config/plugins.rb`, e
nunca dentro dos endpoints. O núcleo é mínimo, e o `plugin.use :nome` acha o
plugin de qualquer gem do Gemfile, sem `require` manual.

```ruby
# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts, allow: %w[api.loja.com]
  plugin.use :cors, origins: %w[https://painel.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
  plugin.use :openapi, title: "Pedidos API", description: "Pedidos e pagamentos da Loja.", version: "1.4.0"
end
```

Dentro do bloco, `plugin.use` declara um plugin, `plugin.remove` tira um (só
faz sentido nos ambientes), `plugin.env` é o `Boto::Env` do projeto e
`plugin.env_name` diz o ambiente (`"development"`, `"production"`...).

> [!NOTE]
> O formato antigo, `app.use :nome` dentro de `Boto.configure`, ainda funciona
> nesta versão e avisa no boot. Ele sai na 1.0: mova cada linha para
> `config/plugins.rb` como `plugin.use`.

Um endpoint pode abrir mão de um plugin de endpoint (`skip :auth`,
`skip :rate_limit`) ou trocar a autenticação do projeto pela sua
(`authenticate`), como num webhook assinado:

```ruby
class Pedidos::Webhooks::Pagamento < Boto::Endpoint
  post "/webhooks/pagamento"
  authenticate :signature, secret: -> { ENV.fetch("WEBHOOK_SECRET") }, header: "X-Signature"

  def call = nil
end
```

> [!NOTE]
> Segredos entram como lambdas (`-> { plugin.env.fetch(...) }`), lidas uma vez no
> boot. Opções inválidas e segredos ausentes fazem o boot falhar com uma
> mensagem clara, não o primeiro request.

### Configuração por ambiente

Os plugins são declarados em `config/plugins.rb`, que vale para todos os
ambientes. O que muda por ambiente fica na pasta `config/environments/<env>/`
(`<env>` é o `BOTO_ENV`), com dois arquivos opcionais:

- `app.rb`: os ajustes do `config/app.rb` (`api_version`, `middleware`,
  `uploads`...), mesclados com os gerais;
- `plugins.rb`: as mudanças nos plugins.

A ordem de carga é: `config/app.rb`, `config/plugins.rb`,
`config/environments/<env>/app.rb` e `config/environments/<env>/plugins.rb`.

```ruby
# config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :hosts, allow: %w[api.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
end

# config/environments/development/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.remove :hosts                         # em development, aceita qualquer host
  plugin.use :auth, tokens: %w[dev-token]      # só troca os tokens; strategy continua :bearer
end

# config/environments/production/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :rate_limit, limit: 100, period: 60   # só muda a opção; a posição não muda
end
```

- **Posição:** redeclarar um plugin no `plugins.rb` do ambiente mescla as
  opções e mantém a posição dele. Um plugin que só existe no ambiente entra
  depois dos outros. `plugin.remove :nome` tira um plugin.
- **Padrão recomendado:** declare todos os plugins em `config/plugins.rb` e,
  nos ambientes, só mude opções ou remova. Assim a ordem fica em um lugar só.
- **Lambdas:** os plugins são criados no fim do boot, já com as opções finais.
  Quando o ambiente redeclara uma opção, a lambda geral dela não roda nesse
  ambiente.

O arquivo `config/environments/<env>.rb` (sem pasta) ainda carrega nesta
versão, com aviso no boot. Ele sai na 1.0: mova para `config/environments/<env>/`.

### Variáveis e arquivos `.env`

O Boto lê os arquivos `.env` sozinho. Vence o primeiro que tiver a chave:

1. as variáveis já exportadas no processo (shell, CI, orquestrador);
2. `.env.<env>.local`;
3. `.env.local` (não é lido no `test`);
4. `.env.<env>`;
5. `.env`.

- **`.env` da solution (raiz):** compartilhados, também vão para o `ENV`, sem
  sobrescrever.
- **`.env` de cada projeto (`apps/<projeto>/`):** ficam só no `app.env`
  daquele projeto. Assim `catalogo` e `pedidos` podem ter cada um o seu
  `DATABASE_URL`, mesmo no mesmo `boto run`.
- **`app.env` em qualquer lugar do projeto** (nos blocos de `config/plugins.rb`,
  o `plugin.env`, que é o mesmo `Boto::Env`):
  ```ruby
  Boto::Plugin.configure do |plugin|
    plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  end
  def call = { url: app.env.fetch("FRONTEND_URL") }              # endpoint ou operation
  Catalogo.app.env.fetch("FRONTEND_URL")                         # qualquer código do projeto
  ```
- **Formato:** `CHAVE=valor`, `export`, comentários, aspas simples (literal)
  e duplas (`\n`, `\t`). Não há interpolação nem `$(comando)`: ler um `.env`
  nunca executa nada.
- **Git:** o `.gitignore` do `boto new` ignora todos os `.env*`, exceto o
  `.env.example`.

### Plugins disponíveis

| Plugin | Gem | O que faz |
|---|---|---|
| `:health` | [`boto-rb`](gems/boto-rb) | `GET /health/live` e `GET /health/ready`. O ready roda os `checks:` do projeto e os dos plugins (como o Redis do rate limit) e responde `503` durante o shutdown. Não exige credencial. |
| `:pubsub` | [`boto-rb`](gems/boto-rb) | Pub/sub dos [server-sent events](#tempo-real-server-sent-events): `publish` e `subscribe` no projeto. Em memória por padrão (um store para a solution no processo); `store: Boto::Redis::PubSubStore.new(...)` do [`boto-rb-redis`](gems/boto-rb-redis) entre processos. `on_publish_error:` (`:raise` ou `:log`) e um check `pubsub` no `:health`. |
| `:openapi` | [`boto-rb`](gems/boto-rb) | Serve o documento OpenAPI em qualquer ambiente: `path:` (`/openapi.json`), `title:` (o namespace do projeto), `description:`, `version:` (`"0.0.0"`) e `auth:` (`true`, protegido pelo `:auth` do projeto). |
| `:swagger_ui` | [`boto-rb-swaggerui`](gems/boto-rb-swaggerui) | [Swagger UI](https://swagger.io/tools/swagger-ui/) em `/docs` (`path:`), com os arquivos embutidos na gem, sem CDN. Precisa do `:openapi`. |
| `:scalar` | [`boto-rb-scalar`](gems/boto-rb-scalar) | [Scalar](https://github.com/scalar/scalar) em `/scalar` (`path:`), alternativa ao Swagger UI, com os arquivos embutidos na gem e sem telemetria, proxy ou IA da Scalar. Precisa do `:openapi` e convive com o `:swagger_ui`. |
| `:telemetry` | [`boto-rb-telemetry`](gems/boto-rb-telemetry) | Agente de monitoramento: métricas por rota e operation, erros agrupados, traces amostrados (com SQL, plugins e chamadas HTTP), N+1 e runtime. Envia os lotes ao gateway (`BOTO_MONITOR_URL`) e, em development, ao gateway do mesmo processo. Também uma linha de log JSON por request e máscara de parâmetros sensíveis. Opções: `filter:`, `log:`, `sample:`, `slow:`, `http:`, `propagate:` e `n_plus_one:`. |
| `:hosts` | [`boto-rb-security`](gems/boto-rb-security) | Só aceita os hosts de `allow:`, contra DNS rebinding. |
| `:cors` | [`boto-rb-security`](gems/boto-rb-security) | [CORS](https://developer.mozilla.org/docs/Web/HTTP/CORS) com `origins:`, `methods:`, `headers:`, `expose:`, `credentials:` e `max_age:`. Responde o preflight. |
| `:auth` | [`boto-rb-security`](gems/boto-rb-security) | Estratégias `:basic`, `:bearer`, `:api_key`, `:jwt` e `:signature` (webhooks), ou uma [do projeto](#autenticação), herdando de uma delas. |
| `:gateway` | [`boto-rb-gateway`](gems/boto-rb-gateway) | Monta os serviços das `refs` do projeto, cada um em `/<projeto>` (`prefixes:`), e serve o painel `/_boto` com a aba Monitor (`panel:`). Em production, não monta os serviços: recebe os lotes do `:telemetry` (`/_boto/ingest`) e guarda o monitor (`retention:`). Não roteia tráfego em production. |
| `:rate_limit` | [`boto-rb-security`](gems/boto-rb-security) | Limite por chave (`limit:` e `period:`), em memória. Com o [`boto-rb-redis`](gems/boto-rb-redis), a contagem é compartilhada entre processos. |

### Ordem de execução

Os plugins rodam na ordem das linhas em `config/plugins.rb`. Num ambiente,
redeclarar um plugin mantém a posição dele (veja a configuração por ambiente).
A ordem vale dentro de cada grupo:

- **Plugins globais** (`:health`, `:hosts`, `:cors`, `:secure_headers`,
  `:sessions`, `:csrf`, `:openapi`, `:swagger_ui`, `:scalar`, `:telemetry`, `:gateway`)
  rodam antes do roteamento e valem também para `404`, `405` e preflight.
- **Plugins de endpoint** (`:auth` e `:rate_limit`) rodam depois do roteamento
  e aceitam `skip`. Ficam sempre depois dos globais, mesmo que a linha esteja
  antes.
- Por isso o CORS responde o preflight antes do `:auth`, em qualquer ordem de
  linhas, e os probes de `:health` não exigem credencial.
- O `authenticate` de um endpoint entra na posição do `:auth` do projeto. Se o
  projeto não tem `:auth`, entra antes dos outros plugins de endpoint.
- Recomendação: declare `:health` antes de `:hosts`. O probe do Kubernetes
  chama pelo IP, e um `:hosts` antes dele poderia recusá-lo.

No template `webapi`, a ordem resultante é `:health`, `:cors`, `:auth` e
`:rate_limit`.

### Autenticação

O `:auth` não faz o login por você: ele entrega as peças, e o código de quem é
o usuário, onde ele fica e o que ele pode fazer continua no projeto.

**Estratégia do projeto.** Cada esquema é uma classe em `Boto::Authentication`
(`Bearer`, `Basic`, `ApiKey`, `Jwt` e `Signature`). O esquema lê o header,
valida o formato e a assinatura e compara em tempo constante. O projeto herda
do esquema e escreve só a regra, em `authenticate`, que já recebe o dado
extraído. O retorno vira o `principal` do endpoint, e `nil` responde `401`.

```ruby
# apps/pedidos/middlewares/auth/user_token.rb
class Pedidos::Middlewares::Auth::UserToken < Boto::Authentication::Jwt
  # O Jwt já conferiu assinatura, exp, iss e aud.
  def authenticate(claims)
    Pedidos::UserRepository.find(claims["sub"])   # usuário apagado: nil, 401
  end
end

# apps/pedidos/config/plugins.rb
plugin.use :auth, strategy: Pedidos::Middlewares::Auth::UserToken,
                  algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```

| Esquema | `authenticate` recebe | Sem sobrescrever |
|---|---|---|
| `Bearer` | o token | confere contra `tokens:` |
| `Basic` | `username, password` | confere contra `credentials:` |
| `ApiKey` | a chave do `header:` | confere contra `keys:` |
| `Jwt` | as claims verificadas | devolve as claims |
| `Signature` | o corpo assinado | devolve o principal padrão |

- `strategy: :jwt` é o atalho de `Boto::Authentication::Jwt`. Uma subclasse
  entra pelo nome da classe, também no `authenticate` do endpoint.
- Ao sobrescrever `authenticate`, `tokens:`, `credentials:` e `keys:` deixam de
  ser obrigatórios. Opções próprias vão no `configure` privado, chamando
  `super` com as do esquema.
- A pasta recomendada é `middlewares/auth/`. A estratégia não é um
  `Boto::Middleware`: não entra no `app.middleware`, só no `strategy:` e no
  `authenticate`.
- Os nomes antigos (`Boto::Plugins::Auth::Jwt` e os outros) funcionam com
  aviso até a 1.0.

**Autorização.** `authorize` roda depois do `:auth`, com o principal e os
params que o bloco pedir:

```ruby
class Pedidos::Orders::Destroy < Boto::Endpoint
  delete "/orders/:id"
  param :id, Integer
  authorize { |user, id:| user.admin? || user.owns_order?(id) }   # falso: 403

  def call(id:) = Pedidos::OrderRepository.delete(id)
end
```

Um `authorize` com `skip :auth`, sem `:auth` no projeto ou pedindo um param que
não existe faz o boot falhar.

**Login.** As partes fáceis de errar vêm prontas:

```ruby
# apps/pedidos/endpoints/sessions/create.rb
class Pedidos::Sessions::Create < Boto::Endpoint
  post "/sessions"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Pedidos::LoginSchema

  def call(body:)
    user = Pedidos::UserRepository.find_by(:email, body.email)
    unauthorized unless user && Boto::Security::Password.verify(body.password, user.password_hash)

    { token: app.plugin(:auth).issue_token({ sub: user.id }, expires_in: 3600) }
  end
end
```

- `Boto::Security::Password.hash(senha)` e `.verify(senha, hash)`: scrypt do
  OpenSSL, com sal aleatório e os custos gravados no hash. `verify` compara em
  tempo constante e devolve `false` para um hash inválido. O hash custa ~50 ms
  de CPU, então use `rate_limit` na rota de login.
- `app.plugin(:auth).issue_token(claims, expires_in:)` assina com o mesmo `:jwt`
  que verifica os requests, e acrescenta `iat`, `exp`, `iss` e `aud`. Com outra
  estratégia, ou com um `:jwt` que só tem `public_key:`, é erro.
  `Boto::Security::Token.issue(claims, expires_in:, algorithm:, secret:)` (ou
  `private_key:`) serve sem o plugin.
- `Boto::Security::Token.random` gera um token opaco, para quem guarda sessões
  no banco.
- `rate_limit` do endpoint usa o store do `:rate_limit` do projeto (memória ou
  Redis), conta antes do `authorize` e grava a chave como digest, sem o email
  em texto. O limite por IP do projeto continua valendo antes.

### Middlewares

Para código próprio que roda em volta do request (request id, timing,
auditoria), sem escrever um plugin, herde de `Boto::Middleware`. É um
middleware Rack comum: recebe o `env`, segue com `call_next(env)` e devolve a
tripla `[status, headers, body]`.

```ruby
# apps/pedidos/middlewares/request_id.rb
class Pedidos::Middlewares::RequestId < Boto::Middleware
  def call(env)
    id = env["HTTP_X_REQUEST_ID"] ||= SecureRandom.uuid
    status, headers, body = call_next(env)
    [status, headers.merge("x-request-id" => id), body]
  end
end
```

```ruby
# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.middleware [Pedidos::Middlewares::RequestId, Pedidos::Middlewares::Timing]
end

# apps/pedidos/endpoints/orders/create.rb
class Pedidos::Orders::Create < Boto::Endpoint
  post "/orders"
  middleware Pedidos::Middlewares::Audit, action: "create_order"
  # ...
end
```

- `app.middleware` recebe um array e roda os middlewares na ordem dele: o
  primeiro vê o request primeiro e a resposta por último. Uma nova chamada em
  `config/environments/<env>/app.rb` acrescenta no fim.
- Os do projeto rodam depois dos plugins globais e antes do roteamento, então
  valem também para `404` e `405`. Os do endpoint rodam depois do `:auth` e do
  `:rate_limit`, e enxergam `env["boto.path_params"]` e `env["boto.principal"]`.
- Opções vão para o `configure` privado, validado no boot. `request(env)`
  devolve um `Rack::Request` sobre o `env`.
- `call_next(env)` sempre devolve a tripla, também quando algo mais para dentro
  falha: um `not_found`, um `422` do schema, um `Boto::Error` levantado por
  outro middleware ou plugin, ou um erro inesperado (`500`, logado uma vez)
  chegam já como resposta. O mesmo vale para o `app.call(env)` dos plugins,
  então o `:cors` põe os headers também nas respostas de erro.
- Sem `call_next`, o request para ali: devolva uma tripla própria ou levante
  um `Boto::Error`, que vira resposta JSON como em qualquer endpoint.
- A mesma instância atende todos os requests: não guarde estado do request
  em variáveis de instância.
- Os arquivos de `middlewares/` carregam sob `Pedidos::Middlewares` (0.29).
  Referências ao nome antigo (`Pedidos::RequestId`) funcionam com aviso até a
  1.0, mas a classe do arquivo precisa ter o nome novo; senão o boot falha e
  diz a correção. O `boto check` aponta os arquivos antes de atualizar.

### OpenAPI e Swagger UI

| Onde | Como |
|---|---|
| **Development** | O `boto run` serve o documento em `GET /openapi.json`, sem configuração. |
| **Arquivo** | `boto openapi pedidos -o openapi.json --api-version 1.4.0` |
| **Produção, pelo serviço** | `plugin.use :openapi` e, para a UI, `plugin.use :swagger_ui` |

```ruby
# Gemfile: gem "boto-rb-swaggerui"
# config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :openapi, auth: false   # ou proteja com plugin.use :auth, strategy: :basic
  plugin.use :swagger_ui             # GET /docs
  plugin.use :scalar                 # GET /scalar (gem boto-rb-scalar); os dois podem conviver
end
```

> [!IMPORTANT]
> O navegador não envia bearer token nem API key sozinho. Por isso o
> `:swagger_ui` só aceita um documento público ou protegido por `:basic`, e o
> boot explica isso quando a configuração não serve.

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

### Telemetria

Um agente de monitoramento próprio, sem OpenTelemetry: métricas por rota e por
operation (contagem, duração e status), erros agrupados, traces de alguns
requests (com os spans de plugins, operations, consultas SQL e chamadas HTTP
para outros serviços), detecção de N+1 (a mesma consulta repetida no request),
runtime (CPU, memória, GC e pool do banco) e uma linha de log JSON por request
no `stdout`, com a máscara de parâmetros sensíveis. Vem na gem
[`boto-rb-telemetry`](gems/boto-rb-telemetry):

```ruby
# apps/pedidos/Gemfile
gem "boto-rb-telemetry"

# apps/pedidos/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry              # agente do monitor e log JSON
  # ... os demais plugins
end
```

O agente envia os lotes ao gateway (a gem `boto-rb-gateway`), que guarda os
dados e mostra tudo na aba Monitor do painel `/_boto`:

- **Development:** o gateway da solution roda no mesmo processo. Sem a
  variável de envio, nada é preciso; os dados ficam em memória, na última hora.
- **Production:** o projeto gateway recebe os lotes em `/_boto/ingest` e guarda
  no banco (SQLite por padrão, ou Postgres), com retenção configurável. O
  serviço define `BOTO_MONITOR_URL` (o endereço do gateway) e
  `BOTO_MONITOR_TOKEN` (o token que o gateway confere). Sem `BOTO_MONITOR_URL`,
  o agente não coleta nada em production.

```ruby
# apps/borda/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, retention: { metrics: 7, traces: 3 }   # dias
end

# apps/borda/config/environments/production/plugins.rb: o :auth do painel
Boto::Plugin.configure do |plugin|
  plugin.use :auth, strategy: :basic,
                    credentials: -> { plugin.env.fetch("PANEL_USERS").split(",").to_h { _1.split(":", 2) } }
end
```

O exemplo de log abaixo mostra a linha de um request com trace; o `trace_id`
leva ao trace no painel:

```json
{"time":"2026-12-01T12:00:00.123Z","level":"info","project":"pedidos","method":"GET","route":"/users/:id","path":"/users/42","status":200,"duration_ms":12.4,"trace_id":"4bf92f3577b34da6a3ce929d0e0e4736","span_id":"00f067aa0ba902b7"}
```

Corpo e headers nunca entram no log nem nos traces, e os valores de parâmetros
sensíveis da query saem como `[FILTERED]`.

Os traces ligam os serviços: quando um request de `pedidos` chama `catalogo` por
HTTP (`Net::HTTP`), o header `traceparent` leva o trace adiante, e o painel mostra
o trace de `catalogo` abaixo do span da chamada. A opção `propagate:` escolhe
para quais hosts o header vai. O N+1 aparece na aba N+1 do serviço e como selo
nas rotas.

As opções (`filter:`, `log:`, `sample:`, `slow:`, `http:`, `propagate:` e
`n_plus_one:`), as variáveis `BOTO_MONITOR_*`, o formato do lote e a migração da
0.26 estão no [README da gem](gems/boto-rb-telemetry/README.md). O monitor e o
painel estão no [README do gateway](gems/boto-rb-gateway/README.md).

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Rodando a solution

```bash
boto run                     # todos os serviços HTTP, a partir da porta 3000
boto run pedidos --port 4000 # só um projeto
```

- **Ambiente:** o `boto run` sobe com `BOTO_ENV=development`. Fora dele, o
  padrão é `production`.
- **Reload automático:** em development, o primeiro request depois de salvar
  um arquivo em `endpoints/`, `schemas/`, `operations/`, `models/` ou
  `config/` já usa o código novo, sem reiniciar o processo. Se o código novo
  não carregar, a resposta é um `500` com o erro, e o servidor segue de pé
  até a correção. `--no-reload` desliga. Mudanças no `Gemfile`, ou no
  `Botofile` que adicionam ou removem projetos, pedem reiniciar.
- **Graceful shutdown:** no `SIGTERM` ou `SIGINT`, o readiness passa a
  responder `503`. Depois de `--drain-delay`, o servidor para de aceitar
  conexões e espera até `--shutdown-timeout` segundos (25 por padrão) pelos
  requests em andamento.
- **Portas:** cada projeto pode fixar a própria porta com `PORT` no `.env` da
  pasta dele (`apps/catalogo/.env`). `PORT=0` pede uma porta livre. Sem
  `PORT`, a porta segue a sequência a partir de `--port`, pulando as fixas. A
  `PORT` do processo e a do `.env` da raiz não contam aqui, porque valeriam
  para todos os projetos. No `app.env`, `PORT` sempre traz a porta em que o
  projeto está escutando.

### Gateway e painel `/_boto`

Com a gem [`boto-rb-gateway`](gems/boto-rb-gateway), a solution inteira
responde numa porta só:

```bash
# Gemfile: gem "boto-rb-gateway"
boto add gateway borda --refs catalogo,users
boto run
```

```
Gateway borda on http://localhost:3000
  catalogo  http://localhost:3000/catalogo   http://localhost:4101
  users     http://localhost:3000/users      http://localhost:53817 (random)
  panel     http://localhost:3000/_boto
```

- **Um prefixo por serviço:** `GET /catalogo/products/1` chega ao `catalogo`
  como `GET /products/1`. Os serviços rodam no mesmo processo do gateway, sem
  proxy, e os endpoints não mudam nada.
- **Porta própria também:** cada serviço segue respondendo na porta dele (a
  `PORT` do projeto ou uma livre), com o mesmo app.
- **Plugins:** `:cors` e `:hosts` do gateway valem para tudo o que passa por
  ele; os plugins de cada serviço continuam valendo dentro do serviço.
- **OpenAPI e Swagger:** o documento de um serviço montado ganha
  `servers: [{ url: "/catalogo" }]`, e o Swagger em `/catalogo/docs` chama as
  rotas com o prefixo.
- **Painel `/_boto`:** lista os serviços com prefixo, porta, health (chamado
  no mesmo processo), rotas, links do OpenAPI e do Swagger e as variáveis da
  solution e de cada projeto, com senhas, tokens e chaves mascarados. Também
  em JSON, em `/_boto/services.json`. Em development, o painel é livre; em
  production, fica atrás do `:auth` do projeto gateway.
- **Monitor:** a aba Monitor do painel mostra a solution e cada serviço (rotas,
  erros, N+1, traces e runtime) a partir dos dados do `:telemetry`. Em development,
  os dados ficam em memória; em production, o gateway recebe os lotes em
  `/_boto/ingest` e os guarda no banco, com retenção. Veja o
  [README do gateway](gems/boto-rb-gateway/README.md).
- **Produção:** o gateway não monta os serviços em `production`: cada serviço
  roda separado, atrás do ingress, e o gateway só recebe os lotes do monitor e
  serve o painel.

```ruby
# apps/borda/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/contas" }
end
```

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Deploy

Cada serviço vira uma imagem Docker só com o próprio código, as libs que ele
referencia e as gems deles. O `boto add webapi` gera o Dockerfile do projeto,
que se constrói a partir da raiz da solution:

```bash
docker build -f apps/pedidos/Dockerfile -t pedidos .
docker build -f apps/pedidos/Dockerfile -t pedidos \
  --secret id=bundle_config,src=$HOME/.bundle/config .   # com gems privadas
```

O Dockerfile não precisa ser regenerado: refs e gems novas entram no próximo
build. Ele é seu, para editar (pacotes do sistema, imagem base). Dentro dele,
dois comandos fazem o trabalho:

- **`boto deploy prepare <projeto> --out DIR`**, no estágio de build: copia o
  projeto e o fecho de refs (sem `test/` e sem `.env*`), escreve um Botofile
  só com eles e instala as gems desses projetos, em modo deployment.
- **`boto deploy`**, o comando da imagem: sobe o único serviço da solution
  reduzida com `BOTO_ENV=production`, em `0.0.0.0`, na `PORT` do ambiente,
  sem reload e com graceful shutdown. Usa um processo por núcleo: o
  principal carrega o código, abre a porta e faz fork dos workers, que abrem
  as próprias conexões e atendem na mesma porta. Um worker que morre é
  substituído.

O mesmo vale fora do Docker, por exemplo para conferir o que vai para a
imagem:

```bash
boto deploy prepare pedidos --out ../build/pedidos
cd ../build/pedidos && bundle exec boto deploy
```

- As credenciais de gems privadas entram só no estágio de build, como secret;
  a imagem final não as carrega e roda com um usuário sem privilégios.
- Em produção as variáveis vêm do ambiente: nenhum `.env` vai para a imagem.
- Migrations não rodam no `boto deploy`: rode `boto db migrate` como etapa do
  seu pipeline.
- **Host:** o `boto run` escuta em `127.0.0.1`; `--host` ou `BOTO_HOST`
  trocam (o dev container usa `BOTO_HOST=0.0.0.0`, para as portas
  encaminhadas alcançarem o servidor).
- **Processos:** `--processes N` ou `BOTO_PROCESSES=N` fixa o número
  (`auto`, o padrão, usa a contagem de CPUs). Num container com limite de CPU
  o `auto` pode contar mais núcleos do que a cota: fixe `BOTO_PROCESSES` no
  Kubernetes. Estado em memória fica por worker; o store `:memory` do
  `:rate_limit`, por exemplo, conta separado em cada um (use o store Redis).

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Gerando código

O `boto generate` (ou `boto g`) cria o arquivo na pasta certa, com o namespace
do projeto, e o teste em `test/`:

```bash
boto g schema catalogo product name:string price:float tags:[string] available_on:date?
boto g endpoint catalogo products/show          # GET /products/:id, --returns product
boto g endpoint catalogo products/publish post /products/:id/publish
boto g operation catalogo create_product
boto g model catalogo product id:integer name:string
```

- **Tipos dos campos:** `string`, `integer`, `float`, `boolean`, `date`,
  `time`, listas (`[tipo]`) e outros schemas do projeto pelo nome. Um `?` no
  fim torna o campo opcional.
- **Testes gerados:** falham com `flunk` até serem escritos, para não passar
  verde sem asserção. `--skip-tests` pula o teste num comando, e
  `generators tests: false` no Botofile desliga para a solution, com exceção
  por projeto em `generators: { tests: true }`.
- **Endpoints por convenção:** sem verbo e rota, a ação do nome decide:
  `index` (`GET /products`), `show` (`GET /products/:id`), `create`
  (`POST /products`), `update` (`PATCH /products/:id`), `destroy`
  (`DELETE /products/:id`) e `search` (`QUERY /products/search`). Os schemas
  `product`, `product_input` e `product_filter` entram quando existem
  (`--no-body` e `--no-returns` desligam), e a saída resume o que foi
  decidido. Outra ação pede verbo e rota. `:id` e `:<algo>_id` sem tipo viram
  `Integer`.
- **Arquivos existentes:** nunca são sobrescritos sem `--force`.
- **Operations:** são verbos sem pasta (`create_product`), porque endpoints e
  operations dividem o namespace do projeto.

## Testes

Os testes ficam dentro de cada projeto, com
[Minitest](https://github.com/minitest/minitest), e o `boto test` roda todos:

```bash
boto test               # todos os projetos
boto test pedidos       # um projeto
boto test --affected    # só os projetos afetados desde a main
```

**Endpoint testado chamando `call` direto**, sem servidor:

```ruby
# apps/pedidos/test/endpoints/users/show_test.rb
require "test_helper"

class Pedidos::Users::ShowTest < Minitest::Test
  def test_returns_the_user
    assert_equal "Ana", Pedidos::Users::Show.new.call(id: 1)[:name]
  end
end
```

**Pilha completa** (roteamento, params e plugins): o `test_helper.rb` gerado
expõe o app do projeto como `APP`, para usar com `Rack::MockRequest`:

```ruby
response = Rack::MockRequest.new(APP).get("/users/1", "HTTP_AUTHORIZATION" => "Bearer test-token")
assert_equal 200, response.status
```

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Referência do CLI

| Comando | O que faz |
|---|---|
| `boto new <nome>` | Cria uma solution (`--database`, `--dev-container`). Não existe projeto avulso. |
| `boto add <template> <nome>` | Adiciona um projeto e o registra no Botofile (`--refs a,b`). |
| `boto templates list` | Lista os templates, com a gem de origem. `install <gem>` acrescenta a gem ao Gemfile. |
| `boto plugin new <gem>` | Gera uma gem que estende o Boto (`--plugin`, `--template`). |
| `boto ref <projeto> <referência>` | Adiciona uma referência e recusa ciclos. |
| `boto generate <tipo> <projeto> <nome>` | Gera schema, model, endpoint ou operation com o teste (`boto g`, `--skip-tests`, `--force`). |
| `boto graph` | Mostra o grafo de dependências. |
| `boto bundle [args]` | Junta os Gemfiles dos projetos no `Gemfile.projects` e roda `bundle` (padrão `install`). |
| `boto check [projeto]` | Confere o isolamento entre projetos, o `Gemfile.projects` e as gems dos plugins, e avisa sobre drivers bloqueantes. |
| `boto run [projeto]` | Sobe os serviços num processo, com reload em development (`--port`, `--host`, `--no-reload`, `--shutdown-timeout`, `--drain-delay`, `--processes` fora de development). Com um gateway, tudo responde na porta dele. |
| `boto test [projeto]` | Roda os testes (`--affected`, `--base REF`). |
| `boto db <migrate\|rollback\|status> [projeto]` | Migrations por projeto (`--steps N` no rollback). Precisa da `boto-rb-data`. |
| `boto openapi <projeto>` | Imprime ou grava (`-o`) o documento OpenAPI (`--api-version`). |
| `boto deploy prepare <projeto> --out DIR` | Monta a solution reduzida de um serviço, com só suas refs e gems. |
| `boto deploy` | Sobe o serviço da solution reduzida em produção, um processo por núcleo (`--processes`, `--shutdown-timeout`, `--drain-delay`). |
| `boto console [projeto]` | Abre um IRB com a solution, ou com um projeto e suas refs, carregados. |

`boto help <comando>` mostra as opções, e `boto -v`, a versão.

Nos comandos que recebem projeto (`run`, `test`, `check`, `openapi`, `db`,
`generate`, `console`, `deploy prepare`), a variável `BOTO_PROJECT` vale como
projeto padrão; um projeto passado no comando vence. É ela que o `bin/boto` de
cada projeto define.

## Estendendo o Boto

Plugins (`plugin.use`) e templates de projeto (`boto add`) podem vir de gems. O
`boto plugin new` gera o esqueleto:

```bash
boto plugin new boto-auditoria --plugin auditoria --template painel --http
```

```
boto-auditoria/
├── lib/boto/auditoria.rb                     # entrada (Zeitwerk)
├── lib/boto/plugins/auditoria.rb             # Boto::Plugins::Auditoria < Boto::Plugin
└── lib/boto/templates/painel/
    ├── template.rb                           # Boto::Template.define :painel
    └── files/                                # o esqueleto do projeto (.erb)
```

```ruby
# lib/boto/templates/painel/template.rb
Boto::Template.define :painel do |t|
  t.folder "apps"                       # apps, libs ou workers
  t.http true                           # o boto run sobe e tem endpoints
  t.files File.join(__dir__, "files")
end
```

Com a gem no Gemfile da solution, nada mais precisa ser configurado:

- **`plugin.use :auditoria`** encontra o plugin;
- **`boto templates list`** mostra o template `painel`;
- **`boto add painel admin --refs catalogo`** gera o projeto.

Só entram templates das gems do bundle, e os nomes oficiais (`webapi`,
`library`...) não podem ser redefinidos.

## Gems

| Gem | Conteúdo |
|---|---|
| [`boto-rb`](https://rubygems.org/gems/boto-rb) | Core: endpoints, roteador, params, schemas, OpenAPI, Botofile, isolamento e os plugins `:health` e `:openapi`. |
| [`boto-rb-cli`](https://rubygems.org/gems/boto-rb-cli) | O comando `boto` e os templates oficiais. |
| [`boto-rb-security`](https://rubygems.org/gems/boto-rb-security) | `:hosts`, `:cors`, `:auth` e `:rate_limit`. |
| [`boto-rb-redis`](https://rubygems.org/gems/boto-rb-redis) | Store Redis do `:rate_limit`. |
| [`boto-rb-swaggerui`](gems/boto-rb-swaggerui) | Plugin `:swagger_ui`. |
| [`boto-rb-scalar`](gems/boto-rb-scalar) | Plugin `:scalar`. |
| [`boto-rb-telemetry`](gems/boto-rb-telemetry) | Plugin `:telemetry`: agente do monitor (métricas, erros, traces com SQL e runtime), envio ao gateway e log JSON por request. |
| [`boto-rb-data`](gems/boto-rb-data) | `Boto::Repository`, plugin `:database` e migrations, sobre o Sequel. |
| [`boto-rb-gateway`](gems/boto-rb-gateway) | Template `gateway`, plugin `:gateway`, o painel `/_boto` e o monitor (guardado em memória em development e no banco em production). |

O módulo Ruby é sempre `Boto`, e o executável é `boto`. As gems se chamam
`boto-rb-*` porque o nome `boto` já existia no RubyGems.

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>

## Contribuindo

```bash
git clone https://github.com/EvoTechBuilder/boto-rb.git
cd boto-rb
bundle install
bundle exec rake test   # suítes de todas as gems
```

- **CI:** Ruby 3.4, 4.0 e `ruby-head`, cada um com e sem YJIT.
- **Redis:** os testes do `boto-rb-redis` usam um Redis real (`REDIS_URL`) e
  são pulados sem ele.
- **Commits:** seguem [Conventional Commits](https://www.conventionalcommits.org/).
- **Mudanças maiores:** começam por uma proposta em
  [docs/proposals/](docs/proposals).
- **Versões:** [Semantic Versioning](https://semver.org/), com o histórico no
  [CHANGELOG](CHANGELOG.md).

## Licença

Distribuído sob a licença [MIT](LICENSE). O Swagger UI embutido no
`boto-rb-swaggerui` mantém a licença
[Apache-2.0](gems/boto-rb-swaggerui/vendor/swagger-ui/LICENSE) dele.

<p align="right"><a href="#sumário">↑ voltar ao sumário</a></p>
