---
title: Solutions e projetos
parent: Guia
lang: pt-BR
permalink: /guide/solutions/
nav_order: 2
---

# Solutions e projetos

Como uma solution se organiza: o Botofile, a estrutura de pastas, os namespaces e as gems de cada projeto.

## Botofile

O arquivo na raiz que descreve a solution. Cada projeto declara o template e
as referências:

```ruby
solution "loja"

database :sqlite             # driver padrão dos projetos (sqlite, postgres)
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

O Botofile também declara o fuso da solution, com `time_zone "America/Sao_Paulo"`, que
é opcional. Veja [Datas e fusos]({{ '/guide/time-zones/' | relative_url }}).

## Estrutura de pastas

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
│       ├── db/migrations/    # migrations do projeto
│       ├── src/              # o código do projeto
│       │   ├── endpoints/       # um endpoint por classe
│       │   ├── middlewares/     # middlewares próprios do projeto
│       │   ├── schemas/         # contratos de entrada e saída
│       │   ├── operations/      # regras de negócio (casos de uso)
│       │   ├── models/          # modelos tipados
│       │   └── repositories/    # persistência
│       └── test/             # testes do projeto, espelhando o src/
└── libs/                     # projetos library: src/ (schemas/, operations/, models/) e test/
```

O código fica em `src/`; em volta dele ficam a configuração, as migrations, os
testes e o build. O `test/` espelha o `src/` sem repetir o nome:
`src/models/order.rb` é testado em `test/models/order_test.rb`.

Um projeto sem a pasta `src/`, com `endpoints/`, `models/` e as demais no topo,
segue funcionando do mesmo jeito: é o layout das solutions criadas antes da
0.32. Um projeto com `src/` e também uma pasta de código no topo (por exemplo
`src/` e `endpoints/`) faz o boot e o `boto check` falharem, com a mensagem que
manda mover a pasta para `src/`. O `src/` de um spa é o frontend e não muda nada.

## O `boto` de qualquer pasta

O `boto` procura o `Botofile` na pasta atual e nas de cima, então funciona em
qualquer pasta da solution. Dentro da pasta de um projeto, esse é o projeto
padrão dos comandos que aceitam um projeto:

```bash
cd apps/pedidos
boto test               # testa o pedidos
boto g model pedidos Invoice "number:string"
boto run                # sobe só o pedidos
```

- **Ordem:** o projeto escrito no comando vence; depois vem o da pasta atual e,
  por último, o `BOTO_PROJECT`.
- **Caminhos nos argumentos:** caminhos relativos, como o `-o` do
  `boto openapi`, partem da pasta onde o comando foi digitado.
- **A solution inteira:** na raiz, `boto run` e `boto test` sem projeto sobem e
  testam todos os projetos.
- **Versão do framework:** o `boto` instalado como gem repassa o comando ao
  `bin/boto` da raiz, que usa as gems do `Gemfile.lock` da solution.

## Namespaces e isolamento

Cada projeto tem um namespace derivado do nome. O
[Zeitwerk](https://github.com/fxn/zeitwerk) carrega o `src/` sob ele, sem
acrescentar `Src` ao nome:

| Arquivo | Constante |
|---|---|
| `apps/pedidos/src/endpoints/users/show.rb` | `Pedidos::Users::Show` |
| `apps/pedidos/src/schemas/user_schema.rb` | `Pedidos::UserSchema` |
| `libs/dominio/src/operations/search_users.rb` | `Dominio::SearchUsers` |

Isso evita colisões quando a solution roda num processo só e reforça o
isolamento: `pedidos` usa `Dominio::` porque referencia `dominio`. O
`boto check` aponta o uso do namespace de um projeto sem a referência.

## Organizando o projeto

As pastas padrão são as que o `boto add` cria: `src/endpoints/`, `src/middlewares/`,
`src/operations/`, `src/models/`, `src/repositories/`, `src/schemas/` e `db/migrations/`. Para
outra arquitetura, declare as pastas no `Botofile`, com `paths:` ou com o bloco
`paths` do projeto:

```ruby
project "pedidos", template: :webapi,
        paths: { models: "domain/models", repositories: "infra/repositories",
                 endpoints: "http/endpoints", migrations: "infra/db/migrations" }

# ou no bloco, como o generators
project "pedidos", template: :webapi do
  paths models: "domain/models", ignore: %w[scripts]
end
```
{: data-file="Botofile" }

- **Pastas declaradas:** as chaves `endpoints`, `middlewares`, `operations`,
  `models`, `repositories`, `schemas` e `migrations` aceitam uma pasta
  relativa ao projeto, inclusive num projeto com `src/` (escreva
  `src/domain/models`). A pasta declarada ocupa o lugar da padrão e é raiz:
  `domain/models/order.rb` vira `Pedidos::Order`.
- **Middlewares:** a pasta de middlewares (a padrão ou a declarada) é a
  exceção: carrega sob `Pedidos::Middlewares`. `src/middlewares/request_id.rb`
  vira `Pedidos::Middlewares::RequestId`, e `src/middlewares/auth/user_token.rb`
  vira `Pedidos::Middlewares::Auth::UserToken`.
- **Pastas extras:** qualquer outra pasta do `src/` (ou do projeto, no layout
  sem `src/`) com `.rb` é carregada sob o namespace do projeto, com o nome da
  pasta. `src/utils/money.rb` vira `Pedidos::Utils::Money`, e
  `src/domain/services/pricing.rb` vira
  `Pedidos::Domain::Services::Pricing`.
- **Nunca carregadas:** as pastas reservadas (`config`, `db`, `test`, `bin`,
  `tmp`, `log`, `vendor`, `public`, `node_modules`, `script` e `scripts`), as
  que começam com ponto, os `.rb` soltos na raiz do projeto ou do `src/` e as
  de `ignore:`. Num projeto com `src/`, nada fora dele é carregado.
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

## Gems de cada projeto

Cada projeto declara as gems que usa no próprio `Gemfile`. As referências
entre projetos ficam no Botofile, nunca no Gemfile.

```ruby
source "https://rubygems.org"

gem "boto-rb-security"   # gems do Boto sem versão: vale a da solution
gem "boto-rb-data"
gem "stripe", "~> 12.0"

source "https://gems.empresa.com.br" do
  gem "auth-interno", "~> 2.0"
end
```
{: data-file="apps/pedidos/Gemfile" }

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

## Estilo de código (RuboCop)

O `boto new` põe o RuboCop no `Gemfile` da raiz, nos grupos `development` e `test`,
e grava um `.rubocop.yml` que herda a configuração do Boto da `boto-rb-cli`:

```yaml
# .rubocop.yml
inherit_gem:
  boto-rb-cli: config/rubocop.yml   # o estilo do Boto e as exclusões do layout da solution

# Suas regras aqui.
```
{: data-file=".rubocop.yml" }

```bash
bundle exec rubocop                  # a solution inteira, da raiz
bundle exec rubocop apps/pedidos     # um projeto
```

O arquivo compartilhado vem com a `boto-rb-cli`, então muda com a versão do Boto: aspas
duplas, linhas de até 120 colunas, `# frozen_string_literal: true` em todo arquivo, o
grupo `Metrics` desligado, e exclusões para `Gemfile.projects`, `tmp/`, `storage/`,
`node_modules/`, `vendor/`, `dist/` e o `src/api/` que os spas geram. Suas regras vão
abaixo da linha `inherit_gem` e valem no lugar das herdadas para o mesmo cop.

O `Style/NilComparison` está desligado de propósito: o `Boto::Orm` sobrecarrega `==` nas
colunas, então `query[:deleted_at] == nil` vira `IS NULL`, e `.nil?` montaria outra
consulta. Se o seu código compara colunas com `nil`, deixe o cop desligado.

Para adotar o RuboCop numa solution criada antes disso:

1. Copie o `.rubocop.yml` acima para a raiz da solution.
2. Acrescente o grupo ao `Gemfile` da raiz (ele precisa da `boto-rb-cli`, que o `boto new`
   já põe lá):

   ```ruby
   group :development, :test do
     gem "rubocop", "~> 1.93", require: false
     gem "rubocop-minitest", "~> 0.41", require: false
     gem "rubocop-performance", "~> 1.27", require: false
   end
   ```

3. Rode `bundle install` na raiz e depois `bundle exec rubocop`. O `boto bundle` regenera o
   `Gemfile.projects` e também roda o Bundler.
