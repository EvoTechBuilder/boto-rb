# 0046: geradores entre projetos e banco fora da library

Status: implementada

## Problema

O tutorial do site (proposta 0045) roda o Boto de verdade. No capítulo 4
ele monta uma library `catalog` com o model `Product` e uma webapi `sales`
que guarda produtos e pedidos. Isso esbarrou em cinco lacunas, todas
achadas no código:

1. **Model numa library.** O `boto g model catalog product ...` gera
   repository e migration quando o `boto-rb-data` está no Gemfile.
   - O gerador olha só a gem e nunca o template do projeto
     (`generators/model_builder.rb:33`).
   - O `boto db` ignora a library sem avisar (`commands/db.rb:91`).
   - O `boto db migrate catalog` manda criar um `config/database.yml`,
     mas uma library nunca sobe app (`run_plan.rb:75`) e o repository
     dela não teria conexão.
   - O desenho já diz que library não tem banco: no CLAUDE.md, a library
     tem só `schemas/`, `operations/` e `models/`, e o
     `commands/add.rb:144` diz que só os templates HTTP falam com um
     banco. Só os geradores e o `db` não seguem essa regra.
2. **`references` entre projetos.** `product:references` só procura
   `models/product.rb` no próprio projeto (`model_checker.rb:24`). O
   runtime já aceita `belongs_to :product, model: "Catalog::Product"`.
3. **Repository de um model de outro projeto.** O
   `boto g repository sales product` escreve sempre `entity Sales::Product`
   (`repository_blueprint.rb:28`), e não há opção para apontar
   `Catalog::Product`.
4. **Migration com campos.** O `boto g migration` recusa campos
   (`blueprint_builder.rb:13`), embora o template de `create_table` com
   colunas já exista e seja usado pelo `boto g model`.
5. **Saída do servidor presa no buffer.** Com a saída indo para um arquivo
   ou pipe, o `$stdout` do Ruby guarda tudo em buffer, e o
   `Boto running on ...` só aparece quando o processo encerra (nenhum
   `sync` em `boto-rb-cli/lib` nem em `boto-rb/lib`). Em produção isso
   também atrasa o log JSON do `:telemetry` no `docker logs`.

## API pública

### Model numa library: só o model

```
$ bin/boto g model catalog product "name:string{120}" "price:decimal{10,2}"
create libs/catalog/models/product.rb
create libs/catalog/test/models/product_test.rb
note: catalog is a library, so its models have no table. Store them in the
      project that owns the data:
        bin/boto g repository sales product --model catalog/product
```

- **Projetos sem banco:** vale para todo projeto que não é HTTP
  (`Boto::Templates.http?` falso: library, worker e spa), com ou sem
  `boto-rb-data` no Gemfile.
- **Por que a nota:** ela mostra o próximo passo certo, em vez de gerar
  arquivos que nunca rodam.

### Repository de um model referenciado

```
$ bin/boto g repository sales product --model catalog/product
create apps/sales/repositories/product_repository.rb    # entity Catalog::Product, table :products
create apps/sales/test/repositories/product_repository_test.rb
```

- **Formato de `--model`:** `<projeto>/<model>`. O projeto precisa ser o
  próprio ou uma ref. Senão, o comando falha com
  `catalog is not referenced by sales (bin/boto ref sales catalog)`.
- **Model que não existe:** falha com
  `unknown model "catalog/product" (generate it first)`.
- **Tabela:** o `--table` continua valendo. Sem ele, a tabela vem do
  model (`products`).

### Migration com campos

```
$ bin/boto g migration sales create_products "name:string{120}" "price:decimal{10,2}"
create apps/sales/db/migrations/20261204120000_create_products.rb
```

- **Com campos:** o nome precisa ser `create_<tabela>`, ou o comando
  recebe `--table`. A migration usa o mesmo template de colunas do
  `boto g model`, com a mesma sintaxe de campos (`string{n}`,
  `decimal{p,s}`, `references`).
- **Sem campos:** continua gerando a casca de hoje.
- **Nome que não é `create_` e sem `--table`:** com campos, falha com
  `migration with fields needs a create_<table> name or --table`.

### `references` procura nas refs

```
$ bin/boto g model sales order "product:references" "quantity:integer"
```

- **Ordem da busca:** primeiro o próprio projeto, depois as refs, na
  ordem do Botofile.
- **Achado numa ref:** o model gerado recebe
  `belongs_to :product, model: "Catalog::Product"` e a coluna
  `product_id`. A chave estrangeira entra só quando alguma migration do
  próprio projeto cria a tabela `products`; senão, a coluna fica com
  índice e sem FK, e o gerador avisa.
- **No runtime** (acrescentado na implementação, pelo tutorial): a busca
  do repository de um `belongs_to` era só por convenção
  (`Catalog::ProductRepository`), que não existe numa library. Quando a
  convenção não acha, o `boto-rb-data` procura no projeto de quem declara o
  `belongs_to` o repository de mesmo nome (`Sales::ProductRepository`) com
  `entity Catalog::Product`. A nota `add has_many` não sai para um model de
  uma ref, que não pode apontar de volta.
- **Nome ambíguo** (existe em duas refs): falha pedindo a forma explícita
  `catalog/product:references`, que também é aceita sempre.

### `boto db` avisa em vez de ignorar

```
$ bin/boto db status
note: libs/catalog has 1 migration but no :database; it is never applied.
      Libraries do not own tables: move it to the project that owns the data.
sales  up    20261204120000_create_products
```

- **Projeto citado no comando:** `boto db migrate catalog` numa library
  falha com essa mesma explicação, sem mandar criar um
  `config/database.yml`.
- **`boto check`:** passa a avisar, sem falhar, sobre `db/migrations/` ou
  `config/database.yml` num projeto que não é HTTP.

### Saída sem buffer

- **Comandos:** o `boto run` e o `boto deploy` ligam `sync` no IO de
  saída antes de subir o servidor (`out.sync = true`, quando o IO
  aceita).
- **O que passa a sair na hora:** o `Boto running on ...`, os avisos do
  run e as linhas de log que vão para o `$stdout`. É o que se espera num
  container, onde o log vai para um pipe.

## Estrutura

Tudo em `boto-rb-cli`, menos a leitura das refs, que já existe no
`Boto::Solution::Project`.

| Arquivo | Mudança |
| --- | --- |
| `generators/model_builder.rb` e `model_blueprint.rb` | sem repository e migration fora de HTTP, com a nota |
| `generators/model_checker.rb` e `model_field.rb` | busca nas refs e `model:` no `belongs_to` |
| `generators/repository_blueprint.rb`, `blueprint_builder.rb`, `commands/generate.rb` | opção `--model` |
| `generators/blueprint_builder.rb` e `migration_blueprint.rb` | campos na migration |
| `commands/db.rb` | aviso e mensagem nova |
| `warnings/` (um aviso novo) | `boto check` sobre banco fora de HTTP |
| `commands/run.rb` e `commands/deploy.rb` | `out.sync = true` |
| ajuda do `boto generate` | `--model` e os campos da migration |

## Fase do roadmap

Fase 4: é pré-requisito do tutorial do site (proposta 0045).

## Performance

- **No caminho do request:** nada muda.
- **`out.sync`:** cada linha de log passa a ser uma escrita, em vez de um
  bloco de 8 KiB. Isso é o normal de servidor em container. Meço o
  cenário `hello_telemetry` (que loga por request) antes e depois, e uma
  piora acima do limite do benchmark volta para discussão.

## Segurança

Nada exposto. O `--model` só aceita o próprio projeto ou uma ref, a mesma
regra do isolamento, então o gerador não escreve uma dependência que o
`boto check` recusaria.

## Compatibilidade

Versão minor.

- **Mudança de comportamento:** o `boto g model` numa library deixa de
  gerar repository e migration. Era um arquivo que nunca funcionava, então
  entra no CHANGELOG como `Fixed`.
- **`Added`:** `--model` no `boto g repository`, campos no
  `boto g migration`, `references` entre projetos, os avisos do `boto db` e
  do `boto check`.
- **`Fixed`:** a saída sem buffer do `boto run` e do `boto deploy`.

## Testes planejados

- **`generate`:**
  - model numa library, com e sem `boto-rb-data`: só model e teste, mais
    a nota;
  - `--model` com ref, com projeto não referenciado e com model que não
    existe;
  - migration `create_x` com campos, com `--table`, com nome inválido e
    sem campos (como hoje);
  - `references` local, numa ref, ambíguo e explícito, com e sem a tabela
    criada no próprio projeto (FK ou só índice).
- **`db`:** aviso no `status` com migration numa library e a mensagem nova
  do `migrate catalog`.
- **`check`:** aviso de banco num projeto que não é HTTP.
- **`run` e `deploy`:** o `out` recebido tem `sync` ligado, testado com um
  `StringIO` dublê, já que o servidor é injetado.
- **Ponta a ponta:** o tutorial roda de novo (task 5a do plano do site).

## Alternativas descartadas

- **Library com banco próprio, migrado por quem a referencia:** dois
  serviços migrariam a mesma tabela. O isolamento por serviço some e não
  fica claro quem é o dono dos dados.
- **`--model` gerar a migration a partir dos campos do model:** é mágica
  escondida; o leitor não vê de onde vieram as colunas. O
  `boto g migration` com campos deixa explícito. Pode virar atalho depois.
- **Liberar `references` para qualquer projeto da solution:** furaria o
  isolamento. Só valem as refs.
- **`$stdout.sync = true` global no `exe/boto`:** também afetaria comandos
  que imprimem muito, como o `boto graph` e o `boto openapi`, sem ganho.
  Só os comandos que sobem servidor precisam.
