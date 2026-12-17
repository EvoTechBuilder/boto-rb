# Benchmark de ORMs: boto-rb-data, Sequel e ActiveRecord

Suíte separada dos benchmarks HTTP de `benchmarks/` e dos testes das gems: mede
a camada de dados (`Boto::Model` + `Boto::Repository` sobre o `Boto::Orm`) e a
compara com Sequel e ActiveRecord fazendo o mesmo trabalho, no mesmo
PostgreSQL, com o mesmo schema, os mesmos índices e os mesmos dados. Nada daqui
roda na CI nem no `rake test`.

## Como rodar

Tudo em containers (PostgreSQL 17 e o runner com Ruby 4.0, libpq e
`sequel_pg`; é o jeito de reproduzir os resultados publicados):

```bash
cd benchmarks/orm
docker compose run --build --rm bench --profile all
```

A imagem copia o repositório no build: sem `--build`, a rodada mede o código da
última build.

Só o banco no container e o runner na máquina:

```bash
cd benchmarks/orm
docker compose up -d postgres
bundle install
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --profile micro
```

Na máquina, o `sequel_pg` só entra com `BUNDLE_WITH=sequel_pg bundle install`
(precisa dos headers da libpq); sem ele o Sequel fica bem mais lento e aloca
muito mais, e o relatório avisa (`sequel_pg ausente`). Outro servidor:
`--database-url` ou `BOTO_BENCH_DATABASE_URL`.

Perfis:

```bash
bundle exec ruby run.rb --profile micro         # custo de cada operação
bundle exec ruby run.rb --profile concurrency   # 10, 25, 50 e 100 workers
bundle exec ruby run.rb --profile scalability   # 1 mil a 1 milhão de linhas
bundle exec ruby run.rb --profile sustained     # carga contínua, 1 minuto por padrão
bundle exec ruby run.rb --profile all
```

Os passos de 5, 15 e 30 minutos do sustentado são o mesmo perfil com
`--duration 300`, `900` e `1800`. Exemplo com tudo trocado:

```bash
bundle exec ruby run.rb --profile concurrency --workers 50 --duration 300 --dataset 100000
```

`--help` lista as opções (`--orms`, `--operations`, `--iterations`,
`--warmup`, `--rounds`, `--pool`, `--concurrency fiber|thread`, `--mixes`,
`--interval`, `--keep-schema`...). Cada execução grava `report.json` (tudo o
que foi medido) e `report.md` (as tabelas) em `reports/<data-hora>/`
(ignorada pelo git) ou em `--out`. Os testes da própria suíte:
`bundle exec ruby test/orm_bench/stats_test.rb`.

## Estrutura

```
benchmarks/orm/
├── run.rb               # processo pai: prepara o banco, abre um filho por ORM e ponto de medição, escreve os relatórios
├── worker.rb            # processo filho: um ORM, um perfil
├── compose.yaml         # postgres (porta 55433 no loopback) e o runner (perfil "runner")
├── Dockerfile           # Ruby 4.0 + libpq + sequel_pg
├── Gemfile              # próprio: ActiveRecord nunca entra no benchmarks/Gemfile da CI
├── lib/orm_bench/
│   ├── options.rb       # linha de comando e padrões
│   ├── runner.rb        # orquestra perfis, seeds e filhos
│   ├── child.rb         # conexão (setup, primeira query, query aquecida) e o perfil
│   ├── database.rb      # schema e seed só com a gem pg
│   ├── operations.rb    # catálogo: entradas, mixes e conferência dos resultados
│   ├── adapters/        # base, boto, sequel, active_record: a mesma interface
│   ├── profiles/        # micro (A e C) e load (B e D)
│   ├── workers.rb       # N workers em fibers (Async) ou threads
│   ├── probe.rb         # GC.stat, ObjectSpace, RSS
│   ├── stats.rb         # percentis, outliers, variação entre rodadas (puro, testado)
│   ├── environment.rb   # Ruby, SO, CPU, memória, PostgreSQL, versões das gems
│   └── report.rb        # report.json e report.md
└── test/orm_bench/stats_test.rb
```

## Metodologia

**Isolamento.** O pai nunca carrega ORM. Cada ORM roda num processo próprio,
um de cada vez, com o banco recém-preparado: nada aquecido, carregado ou
alocado por um ORM aparece nos números de outro.

**Dados.** `bench_users` (leitura) e `bench_writes` (escrita) têm as mesmas
colunas: `id bigserial`, `name`, `email` (único), `score`, `g20`, `g100`,
`g1000` (com índice) e os timestamps. A linha `i` cai no grupo `(i - 1) / 20`
(e 100, e 1000), então cada grupo tem exatamente 20, 100 ou 1000 linhas; por
isso o dataset é múltiplo de 1000. O seed é um `INSERT ... SELECT
generate_series` seguido de `VACUUM ANALYZE`, pela gem `pg`, determinístico, e
seu tempo sai no relatório separado de qualquer medição. `bench_writes` é
recriada antes de cada filho (10 mil linhas para o `update`); o `delete` cria,
antes de cada passada e fora dela, as linhas que vai apagar.

**Operações equivalentes.** Os adaptadores usam a API que um projeto usaria,
com os padrões de cada ORM (sem desligar validação, callback, transação ou
prepared statement):

| operação | boto-rb-data | Sequel | ActiveRecord |
| --- | --- | --- | --- |
| find | `Repo.find(id)` | `Model[id]` | `find_by(id:)` |
| where_1/20/100/1000 | `Repo.where(col: v)` | `where(col: v).all` | `where(col: v).to_a` |
| first | método do repository: `query.where(g100:).order(:id).first` | `where(g100:).order(:id).first` | idem |
| count | `Repo.count(g1000:)` | `where(g1000:).count` | idem |
| create | `Repo.create(**attrs)` | `Model.create(attrs)` | `create!(attrs)` |
| update | `Repo.update(id, score:)` | `Model[id].update(score:)` | `find_by(id:).update!(score:)` |
| delete | `Repo.delete(id)` | `where(id:).delete` | `where(id:).delete_all` |
| values | `query.where(g100:).values(:id)` (método do repository) | `where(g100:).select_map(:id)` | `where(g100:).pluck(:id)` |
| sum | `query.where(g1000:).sum(:score)` (método do repository) | `where(g1000:).sum(:score)` | idem |
| insert_many (100 linhas) | `Repo.insert_many(rows)` | `multi_insert(rows)` | `insert_all(rows)` |
| upsert_many (100 linhas) | `Repo.upsert_many(rows, unique_by: :email, update: [:score])` | `insert_conflict(target: :email, update: {score:}).multi_insert(rows)` | `upsert_all(rows, unique_by: :email, update_only: [:score])` |
| update_many (100 linhas) | `Repo.update_many(rows)` (um UPDATE por lote) | `update` por linha numa transação | `update!` por linha numa transação |

As diferenças que sobram estão nos números, não escondidas: Sequel e
ActiveRecord salvam dentro de uma transação (BEGIN/INSERT/COMMIT = 3
statements; o `boto-rb-data` faz 1), o `update` dos três lê o registro antes
de gravar, e o `score` novo sempre difere do gravado, porque Sequel e
ActiveRecord pulam o UPDATE de um registro sem mudança e o `boto-rb-data`
sempre grava. A coluna "Queries por operação" conta os statements (BEGIN e
COMMIT incluídos). `values` é o `pluck` de uma coluna: o Repository não aceita
`select` parcial de registros, mas devolve os valores de uma coluna.

As operações de lote (insert_many, upsert_many, update_many) gravam 100 linhas
por chamada. Elas são conferidas lendo as linhas de volta pelo `pg`, porque
cada ORM devolve coisa diferente de um lote (nil, um `Result`, uma contagem).
O insert_many acrescenta linhas a `bench_writes` (como o create, só se apaga
na recriação entre filhos); o upsert_many e o update_many só mudam o `score`
de linhas semeadas, então a tabela não cresce por eles. O update_many não tem
lote equivalente no Sequel nem no ActiveRecord: o equivalente é um `update`
por linha dentro de uma transação, e a coluna de queries mostra a diferença.

**Materialização.** A mesma consulta de 100 linhas em quatro profundidades:
`driver` (gem `pg` pura, linhas como Strings, sem conversão de tipo: o piso,
igual para todos), `rows` (a API de linhas mais baixa e pública de cada ORM:
`Pool#select`, dataset puro do Sequel, `pluck` do ActiveRecord), `models`
(registros) e `attributes` (registros, iterados, com todos os atributos
lidos; é aqui que o ActiveRecord paga a conversão preguiçosa). A diferença
entre duas etapas é o custo da camada.

**Perfil A (micro), por operação:** uma chamada a frio (primeira do processo),
50 chamadas conferidas (resultado certo ou o filho para) mais uma com contagem
de statements, aquecimento, uma passada de alocação
(`GC.stat(:total_allocated_objects)` / chamadas), uma passada de bytes e as
rodadas cronometradas (`Process.clock_gettime(CLOCK_MONOTONIC)` por chamada,
GC ligado). As entradas de cada passada são montadas antes dela. Throughput é
a mediana das rodadas, com o coeficiente de variação; a marca ≈ diz que as
faixas das rodadas de um ORM e do `boto-rb-data` se sobrepõem, ou seja, a
diferença está dentro do ruído. Outliers: amostras acima de Q3 + 1,5 IQR.

**Bytes alocados.** O Ruby não conta bytes alocados; a passada de bytes liga
`ObjectSpace.trace_object_allocations`, desliga o GC só durante ela (para
nada ser coletado antes de contado) e soma `ObjectSpace.memsize_of` dos objetos
criados. É o tamanho que o Ruby atribui ao objeto (slot e buffers próprios),
não o `malloc` da libpq.

**Perfis B (concorrência) e D (sustentado).** N workers (fibers do Async por
padrão, o modelo do `boto-rb-data`; `--concurrency thread` usa threads) rodam
um mix até o prazo, depois de um aquecimento descartado. Cada ORM é
configurado para o modelo: `fiber_concurrency` no Sequel e
`isolation_level = :fiber` no ActiveRecord. Mixes: `reads` (find, where_20),
`writes` (create, update) e `mixed` (80% leitura, 20% escrita). O pool tem o
mesmo tamanho nos três (`--pool`, 10) e o mesmo timeout de checkout (5 s). O
concorrente guarda toda latência e mostra p50, p99, p99.9, máximo e as
operações por worker (mín/mediana/máx: um pool que entrega conexões fora de
ordem deixa workers sem vez). O sustentado resume uma janela por vez
(`--interval`): throughput, p50/p99, RSS, GCs, slots vivos e erros, e no fim a
deriva do throughput, o p99 da primeira e da última janela e a inclinação do
RSS (KiB/min).

**Perfil C (escalabilidade).** O micro, só com leituras, para cada tamanho de
`--datasets`, com o banco semeado de novo entre os tamanhos.

## Limitações conhecidas

- Um só host roda o banco e o Ruby: a rede é o loopback (ou a rede do
  Docker), sem a latência de um banco remoto, que dilui as diferenças da
  camada Ruby.
- No Docker do macOS tudo roda numa VM; vale para comparar ORMs entre si, não
  como número absoluto de produção.
- Na passada de bytes o GC fica desligado; os outros números são com GC
  ligado. `memsize_of` não vê memória de C fora dos objetos Ruby.
- Com threads, uma amostra gravada durante a troca de janela do sustentado
  pode cair na janela seguinte. Em fibers não acontece.
- O RSS vem de `/proc` no Linux e de `ps` no macOS, lido fora das passadas
  medidas (no sustentado, uma vez por janela).
- A inclinação do RSS só diz algo em corridas longas (5 minutos ou mais).
- `delete` fica fora dos mixes de carga: ele consome as linhas que apaga.

## Resultados

Primeira rodada (reduzida): `../results/2026-12-15-orm-suite.md`.
