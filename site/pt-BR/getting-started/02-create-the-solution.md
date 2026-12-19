---
title: Criar a solution
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/create-the-solution/
nav_order: 2
---

# Criar a solution

Neste capítulo você cria a solution `store` com `boto new`, instala as gems da raiz com `bin/setup` e confere os arquivos que o comando gerou. Nenhum projeto existe ainda: eles entram no capítulo 3.

## Passo 1: ver as opções do comando

```bash
boto help new
```

```text
Usage: boto new <name>

Create a new solution

Options:
  --database DRIVER   Database driver, default sqlite: postgres or sqlite
  --dev-container     Add a dev container (.devcontainer/) with Ruby and the database
```

O banco padrão é SQLite, então você não precisa instalar nada além da CLI.

## Passo 2: criar a solution

```bash
boto new store
```

```text
create store/.dockerignore
create store/.gitignore
create store/.rubocop.yml
create store/.ruby-version
create store/AGENTS.md
create store/Botofile
create store/Gemfile
create store/Gemfile.projects
create store/bin/boto
create store/bin/console
create store/bin/dev
create store/bin/setup
Next: cd store && boto add webapi api
```

A dica do CLI sugere o nome `api`. O tutorial usa `sales` para o projeto da API, então use esse nome no capítulo 3.
{: .note }

O `AGENTS.md` também é gerado pelo `boto new`. O tutorial não mexe nele.

## Passo 3: entrar na pasta e ler o Botofile

```bash
cd store
cat Botofile
```

O Botofile é a descrição da solution, em Ruby. Hoje ele só tem o nome e o banco; as linhas com `#` são exemplos que o `boto new` deixa comentados:

```ruby
solution "store"
database :sqlite

# project "domain", template: :library
# project "api",    template: :webapi, refs: %w[domain]
```
{: data-file="Botofile" }

## Passo 4: conferir o Gemfile

O `Gemfile` da raiz carrega o framework e o grupo de teste, e no fim carrega o `Gemfile.projects`, que é gerado:

```ruby
# frozen_string_literal: true

source "https://rubygems.org"

gem "boto-rb", "~> 3.0.1", require: "boto"
gem "boto-rb-cli", "~> 3.0.1", require: "boto/cli"

# Style for the whole solution (.rubocop.yml): bundle exec rubocop
group :development, :test do
  gem "rubocop", "~> 1.93", require: false
  gem "rubocop-minitest", "~> 0.41", require: false
  gem "rubocop-performance", "~> 1.27", require: false
end

# Project tests run on Minitest, a bundled gem: Bundler only loads it when the Gemfile lists it.
group :test do
  gem "minitest", "~> 6.0"
end

# Gems of each project (apps/*/Gemfile, libs/*/Gemfile, workers/*/Gemfile), written by `boto bundle`.
eval_gemfile "Gemfile.projects"
```
{: data-file="Gemfile" }

## Passo 5: instalar as gems

```bash
bin/setup
```

```text
Fetching gem metadata from https://rubygems.org/.........
Resolving dependencies...
The following gems are missing
 * rubocop (1.93.0)
 * rubocop-minitest (0.41.0)
 * rubocop-performance (1.27.0)
 * minitest (6.1.0)
 * json (3.3.1)
 * language_server-protocol (3.17.0.6)
 * lint_roller (1.1.0)
 * parallel (2.3.0)
 * parser (3.3.14.0)
 * rainbow (3.1.1)
 * regexp_parser (2.13.4)
 * rubocop-ast (1.54.0)
 * ruby-progressbar (1.13.0)
 * unicode-display_width (3.3.0)
 * drb (2.3.0)
 * prism (2.3.0)
 * prism (2.3.0)
 * openssl (4.1.0)
 * ast (2.4.3)
 * racc (1.8.1)
 * unicode-emoji (4.3.0)
Install missing gems with `bundle install`
Fetching gem metadata from https://rubygems.org/.........
Resolving dependencies...
Fetching json 3.3.1
Fetching language_server-protocol 3.17.0.6
Fetching lint_roller 1.1.0
Fetching prism 2.3.0 (arm64-darwin)
Fetching minitest 6.1.0
Fetching ast 2.4.3
Fetching openssl 4.1.0
Fetching drb 2.3.0
Fetching parallel 2.3.0
Installing lint_roller 1.1.0
Fetching racc 1.8.1
Installing drb 2.3.0
Fetching parser 3.3.14.0
Installing ast 2.4.3
Fetching rainbow 3.1.1
Installing parallel 2.3.0
Fetching regexp_parser 2.13.4
Installing json 3.3.1 with native extensions
Fetching rubocop-ast 1.54.0
Installing language_server-protocol 3.17.0.6
Fetching ruby-progressbar 1.13.0
Fetching unicode-emoji 4.3.0
Installing rainbow 3.1.1
Fetching unicode-display_width 3.3.0
Fetching rubocop 1.93.0
Installing regexp_parser 2.13.4
Fetching rubocop-minitest 0.41.0
Installing minitest 6.1.0
Installing racc 1.8.1 with native extensions
Installing openssl 4.1.0 with native extensions
Fetching rubocop-performance 1.27.0
Installing ruby-progressbar 1.13.0
Installing rubocop-ast 1.54.0
Installing unicode-display_width 3.3.0
Installing rubocop-minitest 0.41.0
Installing rubocop-performance 1.27.0
Installing unicode-emoji 4.3.0
Installing parser 3.3.14.0
Installing rubocop 1.93.0
Installing prism 2.3.0 (arm64-darwin)
Bundle complete! 6 Gemfile dependencies, 53 gems now installed.
Use `bundle info [gemname]` to see where a bundled gem is installed.
Done. Run bin/dev to start the solution.
```

O `bin/setup` confere e instala as gems da raiz. Depois ele copia os `.env.example` dos projetos e roda as migrations dos projetos que têm banco. Como ainda não há projetos, ele só faz a parte das gems.

## Passo 6: conferir o Gemfile.projects e a pasta

```bash
cat Gemfile.projects
```

```text
# Generated by `boto bundle` from the Gemfile of each project. Do not edit:
# add gems to apps/<project>/Gemfile (or libs/, workers/) and run `boto bundle`.
```

Esse arquivo é gerado pelo `boto bundle`. Não edite à mão: as gems de cada projeto entram nele quando você adiciona o projeto.

```bash
ls -la
```

```text
total 88
drwxr-xr-x@ 11 user  staff    352 Dec  3 15:59 .
drwxr-xr-x@ 29 user  staff    928 Dec  3 15:59 ..
-rw-r--r--@  1 user  staff     86 Dec  3 15:59 .dockerignore
-rw-r--r--@  1 user  staff    141 Dec  3 15:59 .gitignore
-rw-r--r--@  1 user  staff      7 Dec  3 15:59 .ruby-version
-rw-r--r--@  1 user  staff  12291 Dec  3 15:59 AGENTS.md
-rw-r--r--@  1 user  staff    130 Dec  3 15:59 Botofile
-rw-r--r--@  1 user  staff    406 Dec  3 15:59 Gemfile
-rw-r--r--@  1 user  staff   6951 Dec  3 15:59 Gemfile.lock
-rw-r--r--@  1 user  staff    157 Dec  3 15:59 Gemfile.projects
drwxr-xr-x@  6 user  staff    192 Dec  3 15:59 bin
```

O `ls -la` mostra o dono e o grupo dos arquivos, que mudam de máquina para máquina.
{: .note }

**O que aconteceu.** A solution é a raiz de tudo: um Botofile descreve os projetos, e um único `Gemfile` com `Gemfile.lock` vale para a solution inteira. Veja [Solutions e projetos]({{ '/guide/solutions/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Sua primeira API]({{ '/getting-started/your-first-api/' | relative_url }}).
