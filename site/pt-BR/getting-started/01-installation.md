---
title: Instalação
parent: Primeiros passos
lang: pt-BR
permalink: /getting-started/installation/
nav_order: 1
---

# Instalação

Neste capítulo você instala a CLI do Boto e confere se o comando `boto` responde. Nada do projeto é criado ainda.

## Passo 1: conferir o Ruby

```bash
ruby -v
```

```text
ruby 4.0.10 (2026-11-19 revision a704b7cd95) +PRISM [arm64-darwin23]
```

O Boto precisa de Ruby 3.4 ou mais novo. A sua versão e a plataforma podem ser outras.

## Passo 2: instalar a CLI

```bash
gem install boto-rb-cli
```

Essa gem traz o comando `boto` e instala o núcleo do framework junto.

## Passo 3: conferir a instalação

```bash
gem list boto-rb-cli
```

```text
boto-rb-cli (3.1.0)
```

```bash
boto --version
```

```text
boto 3.1.0 (ruby 4.0.10)
```

O comando `boto help` lista os comandos da CLI:

```bash
boto help
```

```text
Boto 3.1.0 - Ruby framework for APIs and microservices organized as solutions

Usage: boto <command> [options]

Commands:
  new           Create a new solution
  add           Add a project to the solution
  ref           Add a reference between projects
  generate      Generate a schema, model, endpoint, operation, repository, migration, view, component or oidc-login with its test
  graph         Show the dependency graph of the solution
  check         Check that projects only use the projects they reference
  run           Run the solution's services in one process
  test          Run the tests of the solution's projects
  openapi       Print or write the OpenAPI document of a project
  db            Apply, undo or list the migrations of the projects with :database
  templates     List template gems and add one to the Gemfile
  plugin        Create a gem that extends Boto (plugin, template, UI kit or a mix)
  bundle        Merge the projects' Gemfiles and run bundle
  deploy        Prepare and run a service for production
  console       Open an IRB session with the solution's code loaded
  client        Write the typed API client of frontend projects into src/api/
  credentials   Edit or show the encrypted credentials of a project

Options:
  -h, --help      Show this help
  -v, --version   Show the version

Run "boto help <command>" for the options of a command.
Docs: https://github.com/EvoTechBuilder/boto-rb
```

**O que aconteceu.** A CLI é uma gem como qualquer outra. O comando `boto` cria solutions, adiciona projetos e roda tudo a partir daí. Os detalhes de ambiente estão em [Ambiente de desenvolvimento]({{ '/guide/development/' | relative_url }}).
{: .note }

**Próximo capítulo:** [Criar a solution]({{ '/getting-started/create-the-solution/' | relative_url }}).
