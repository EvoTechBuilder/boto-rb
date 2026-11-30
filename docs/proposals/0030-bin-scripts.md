# 0030 — Pasta `bin/` na solution e em cada projeto

Status: **implementada**

## Problema

- Todo comando precisa de `bundle exec boto ...` na raiz da solution. Sem o
  `bundle exec`, roda a versão do Boto instalada no sistema, não a do
  `Gemfile.lock` (o que já causou o `DuplicateTemplateError` corrigido na
  0.23.1).
- Um clone novo não tem um passo único de preparação: o dev precisa saber que
  deve rodar `bundle install`, criar os `.env` a partir dos `.env.example` e
  rodar as migrations.
- Não há console para explorar models, operations e repositories com a
  solution carregada.
- Quem trabalha num projeto precisa repetir o nome dele em todo comando
  (`boto test pedidos`, `boto db migrate pedidos`) e voltar para a raiz para
  rodá-los.

## API pública

### `bin/` da solution

Gerada pelo `boto new`:

```
loja/
└── bin/
    ├── boto       # o boto da solution, na versão do Gemfile.lock
    ├── setup      # prepara um clone novo
    ├── console    # IRB com a solution inteira carregada
    └── dev        # sobe a solution em desenvolvimento
```

```bash
bin/setup                # bundle install, .env a partir dos .env.example, boto db migrate
bin/dev                  # = bin/boto run (repassa argumentos: bin/dev --port 4000)
bin/console              # = bin/boto console
bin/boto test --affected # qualquer comando, sem bundle exec
```

**`bin/boto`** carrega o bundle da solution e roda o executável do
`boto-rb-cli`, de qualquer pasta da solution:

```ruby
#!/usr/bin/env ruby
# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)
require "bundler/setup"
load Gem.bin_path("boto-rb-cli", "boto")
```

**`bin/setup`** é idempotente (rodar de novo não estraga nada):

1. `bundle check || bundle install`;
2. para cada projeto com `.env.example` e sem `.env`, copia o exemplo e avisa
   quais variáveis faltam preencher;
3. `bin/boto db migrate` se algum projeto tem `config/database.yml`;
4. termina com "Done. Run bin/dev to start the solution."

**`bin/console`** chama o comando novo `boto console`.

### `bin/` de cada projeto

Gerada pelo `boto add` em todos os templates:

```
apps/pedidos/
└── bin/
    ├── boto       # o boto da solution, já com este projeto
    └── console    # IRB com este projeto e suas refs
```

```bash
cd apps/pedidos
bin/boto run                       # = boto run pedidos
bin/boto test                      # = boto test pedidos
bin/boto check                     # = boto check pedidos
bin/boto db migrate                # = boto db migrate pedidos
bin/boto db status
bin/boto generate model order "total:decimal{10,2}"   # = boto generate model pedidos order ...
bin/boto openapi -o openapi.json   # = boto openapi pedidos -o openapi.json
bin/console                        # = boto console pedidos
```

O `bin/boto` do projeto define `BOTO_PROJECT` e roda o `bin/boto` da
solution a partir da raiz (os comandos leem o Botofile da pasta atual):

```ruby
#!/usr/bin/env ruby
# frozen_string_literal: true

ENV["BOTO_PROJECT"] = "pedidos"
root = File.expand_path("../../..", __dir__)
Dir.chdir(root) { exec(File.join(root, "bin/boto"), *ARGV) }
```

### `BOTO_PROJECT`

Variável que os comandos que recebem projeto usam como padrão quando o
projeto não é passado: `run`, `test`, `check`, `openapi`, `db`, `generate`,
`console` e `deploy prepare`. Um projeto passado explicitamente vence a
variável. Comandos da solution (`new`, `add`, `ref`, `graph`, `bundle`,
`templates`, `plugin`) ignoram a variável.

Com ela, `bin/boto run` dentro de `apps/pedidos` sobe só `pedidos`, enquanto
`bin/dev` na raiz continua subindo a solution inteira.

### `boto console [projeto]`

```bash
bin/boto console           # a solution inteira, como no bin/dev
bin/boto console pedidos   # só pedidos e suas refs
```

- Carrega o código como o `boto run` (Zeitwerk, configuração, plugins com
  `start`) em `development`, sem subir servidor, e abre o IRB.
- Com projeto, carrega só ele e as refs, respeitando o isolamento: no
  console de `pedidos`, `Clientes::` não existe.
- `BOTO_ENV=test bin/boto console` abre no ambiente de teste.
- Ao sair, para os plugins (`stop`), como no shutdown do `boto run`.

## Estrutura

**boto-rb-cli**
- `commands/console.rb` (novo).
- `command.rb`: leitura de `BOTO_PROJECT` como projeto padrão, usada pelos
  comandos listados.
- `commands/run.rb`, `test.rb`, `check.rb`, `openapi.rb`, `db.rb`,
  `generate.rb`, `deploy.rb`: projeto opcional quando há `BOTO_PROJECT`
  (no `generate`, o projeto deixa de ser posicional obrigatório quando a
  variável existe).
- `support/generator.rb`: arquivos em `bin/` saem executáveis (`0755`).
- Templates: `solution/bin/boto`, `solution/bin/setup`,
  `solution/bin/console`, `solution/bin/dev`; `project/bin/boto.erb` e
  `project/bin/console.erb`, compartilhados por todos os templates de
  projeto e copiados pelo `boto add` além dos arquivos do template.

## Fase do roadmap

Fase 2, junto da proposta 0029: o `bin/setup` e o `bin/boto` fazem parte do
fluxo de um clone novo e do CI.

## Performance

Nada muda por request. O `bin/boto` do projeto custa um `exec` a mais na
partida de um comando.

## Segurança

- `bin/setup` só copia `.env.example` para `.env` quando o `.env` não existe:
  nunca sobrescreve segredos locais. O `.env` segue fora do git.
- O console de um projeto respeita o isolamento, como o `boto check`.
- O `bin/` do projeto vai para a imagem junto com a pasta do projeto, mas o
  `boto deploy` não o usa. O `bin/setup` não vai (a raiz da imagem é a
  solution reduzida do `boto deploy prepare`).

## Compatibilidade

- Minor (pré-1.0). Solutions e projetos novos ganham `bin/`; os existentes
  não (migração na 1.0).
- `BOTO_PROJECT` e `boto console` são adições.
- CHANGELOG: `Added`.

## Testes planejados

- `boto new` gera os quatro scripts da raiz, executáveis.
- `boto add` gera `bin/boto` e `bin/console` no projeto, executáveis, com o
  nome do projeto.
- `bin/boto` da raiz roda um comando com o bundle da solution (teste com
  subprocesso numa solution gerada).
- `bin/boto` do projeto: roda a partir da pasta do projeto e chega ao
  comando com `BOTO_PROJECT`.
- `BOTO_PROJECT`: padrão para cada comando listado; projeto explícito vence;
  comandos da solution ignoram; projeto inexistente na variável dá erro
  claro.
- `boto generate` com `BOTO_PROJECT` e sem o projeto posicional.
- `boto console`: carrega a solution; com projeto, só o fecho de refs (outro
  namespace não existe); plugins param ao sair (IRB substituído por dublê).
- `bin/setup`: copia só `.env` ausentes; não sobrescreve; migra quando há
  banco; segunda execução não muda nada.

## Alternativas descartadas

- **Binstubs do Bundler (`bundle binstubs boto-rb-cli`)**: geram `bin/boto`
  na raiz, mas não o do projeto, nem `setup`, `console` e `dev`.
- **`bin/db` no projeto**: o `bin/boto db ...` já cobre `migrate`,
  `rollback` e `status` com o projeto preenchido; um script a mais não traz
  nada.
- **Procurar o Botofile subindo pastas (como o git)**: resolveria rodar
  comandos de dentro de um projeto, mas não preencheria o projeto; o
  `BOTO_PROJECT` resolve os dois.
- **`bin/boto` do projeto com a lógica do CLI**: duplicaria código; ele só
  define a variável e delega ao da raiz.
