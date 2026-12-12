# Linha de base com o Sequel (2026-12-11)

Medição antes da troca do Sequel pela gem própria do Boto (proposta 0071). O
objetivo é provar depois que a troca não regrediu em alocações nem em tempo.

## Ambiente

- Data: 2026-12-11
- Ruby: `ruby 4.0.10 (2026-11-19 revision a704b7cd95) +PRISM [arm64-darwin23]`
- Máquina: macOS (Darwin 27.2.0), arm64
- Gems: as do `benchmarks/Gemfile.lock` (Sequel e SQLite3 de lá), boto-rb-data
  por path a partir de `gems/boto-rb-data`

## Comandos

Repository direto, sem servidor (`benchmarks/repository_allocations.rb`):

```sh
cd /Users/caio/Projects/boto/benchmarks
bundle exec ruby repository_allocations.rb
RUBY_YJIT_ENABLE=1 bundle exec ruby repository_allocations.rb
```

Alocações por request dos cenários `db`, `db_repository` e `db_schema`
(`allocations.rb`, função `BenchAllocations.measure` com a matriz filtrada
por cenário; o `run.rb` não tem filtro de cenário, então o tempo com `wrk`
não foi medido aqui):

```sh
cd /Users/caio/Projects/boto/benchmarks
bundle exec ruby <script que filtra BenchScenarios.matrix pelos três cenários>
RUBY_YJIT_ENABLE=1 bundle exec ruby <mesmo script>
```

O script de filtro ficou no scratchpad da sessão, fora do repositório, porque
é só uma chamada de `BenchScenarios.matrix(only:)` seguida de
`BenchAllocations.print_table`.

## Repository (Sequel, SQLite em memória)

Entidade `Account` (`id` Integer, `name` String, `created_at` Time), tabela
com 1000 linhas; `where` filtra por `name` e devolve 20 linhas. N = 2000
chamadas, aquecimento de 200 chamadas.

### Sem YJIT

| operação | alocações/chamada | µs/chamada |
| --- | --- | --- |
| find(id) | 128.01 | 35.79 |
| where(...) com 20 linhas | 1306.02 | 279.48 |
| create(...) | 168.0 | 54.44 |

### Com `RUBY_YJIT_ENABLE=1`

| operação | alocações/chamada | µs/chamada |
| --- | --- | --- |
| find(id) | 128.01 | 26.89 |
| where(...) com 20 linhas | 1306.02 | 266.42 |
| create(...) | 168.0 | 35.34 |

## Alocações por request (cenários de banco)

Sem YJIT e com YJIT, mesmo script. Só alocações; tempo com `wrk` não medido
(ver os comandos acima).

### Sem YJIT

| framework | cenário | alocações/request |
| --- | --- | --- |
| boto | db | 76.0 |
| boto | db_schema | 77.0 |
| boto | db_repository | 83.0 |
| roda | db | 79.0 |
| sinatra | db | 222.01 |

### Com `RUBY_YJIT_ENABLE=1`

| framework | cenário | alocações/request |
| --- | --- | --- |
| boto | db | 76.0 |
| boto | db_schema | 77.0 |
| boto | db_repository | 83.0 |
| roda | db | 80.0 |
| sinatra | db | 223.01 |

## Observações

- `db_auth_redis` foi pulado (sem Redis em 127.0.0.1:6379); não entra na medição.
- Roda e Sinatra variam 1 alocação entre as duas rodadas; o Boto ficou igual.
- YJIT não mudou alocações (o que é esperado); mudou o tempo do Repository
  (`find` de 35.79 para 26.89 µs, `create` de 54.44 para 35.34 µs).
