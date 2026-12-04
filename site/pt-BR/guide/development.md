---
title: Ambiente de desenvolvimento
parent: Guia
lang: pt-BR
permalink: /guide/development/
nav_order: 1
---

# Ambiente de desenvolvimento

Como preparar o ambiente de uma solution: o dev container e os scripts `bin/` gerados pelo `boto new`.

## Dev container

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

## Scripts `bin/`

| Script | O que faz |
|---|---|
| `bin/boto` | O `boto` da solution, na versão do `Gemfile.lock`, sem `bundle exec`. |
| `bin/setup` | Prepara um clone novo: `bundle install`, cria cada `.env` a partir do `.env.example` (sem sobrescrever) e roda as migrations. Pode rodar de novo. |
| `bin/dev` | `bin/boto run`, repassando os argumentos. |
| `bin/console` | IRB com a solution inteira carregada. |

O `boto` também funciona na pasta de um projeto, já com o projeto nos comandos
(veja [O `boto` de qualquer pasta]({{ '/guide/solutions/' | relative_url }})):

```bash
cd apps/pedidos
boto test                      # = boto test pedidos
boto db migrate                # = boto db migrate pedidos
boto generate model order "total:decimal{10,2}"
boto console                   # IRB só com pedidos e suas refs
```

As pastas `apps/`, `libs/` e `workers/` não vêm vazias no `boto new`: cada
uma nasce no primeiro `boto add` de um projeto daquele tipo.
{: .note }
