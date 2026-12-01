# Benchmarks do Boto

Compara o Boto com Roda e Sinatra em dois cenários: `hello` (`GET /` com JSON fixo) e `db` (`GET /users/:id` lendo um SQLite em memória via Sequel). Cada app roda num falcon próprio, com 50 conexões. Também mede alocações por request.

`db_schema` é o `db` com `returns` de um schema (`id` e `name`), e mede o custo do `returns`. Só existe para o Boto: Roda e Sinatra não têm equivalente, então não serve para comparar frameworks.

`db_repository` é o `db_schema` com a leitura feita pelo `Boto::Repository` da boto-rb-data (sobre o mesmo Sequel), e mede o custo do Repository em cima do Sequel puro. Só para o Boto; sem a pasta `gems/boto-rb-data` (bases antigas) o cenário é pulado com um aviso.

`db_auth` é o `db` com os plugins `:auth` (bearer) e `:rate_limit` do boto-rb-security, e mede o custo deles (o limite é alto, então nada é bloqueado). Só para o Boto; as requisições mandam `Authorization: Bearer bench-token`.

`db_auth_redis` é o `db_auth` com o rate limit contando no Redis (`Boto::Redis::RateLimitStore`, banco 15 ou `REDIS_URL`), e mede o custo do round trip ao Redis comparado ao contador em memória do `db_auth`. Só para o Boto e precisa de um Redis acessível; sem ele o cenário é pulado com um aviso.

`io` é o `hello` com duas esperas de 20 ms em sequência (`sleep`, que sob o Falcon cede ao reactor como um IO). Só para o Boto. Mede a espera em si: não entra na contagem de alocações.

`hello_telemetry` é o `hello` com o plugin `:telemetry` da boto-rb-telemetry ligado, com `log: false` e um `transport` que descarta cada lote: o agente coleta as séries, os traces amostrados e os erros de cada request, e a montagem do lote entra na medida; o envio e a rede, não. Não lê o `BOTO_MONITOR_*` da máquina. `hello_telemetry_plugins` é o mesmo com dois plugins que só repassam o request depois do `:telemetry` (um global e um de endpoint), para medir o custo dos spans de plugin. Os dois são só para o Boto; sem `gems/boto-rb-telemetry` (bases antigas) são pulados com um aviso. Entram na contagem de alocações.

`io_concurrently` é o `io` com as duas esperas dentro de `concurrently`, que roda os blocos em fibers paralelas com o fiber scheduler. Espera-se ~2x o req/s do `io`. Só para o Boto; sem `gems/boto-rb/lib/boto/concurrency.rb` (bases antigas) o cenário é pulado com um aviso. Também fica fora das alocações.

## Instalação

```sh
cd benchmarks
bundle install
```

Para medir outra cópia do repo (por exemplo a branch base, no CI), aponte `BOTO_ROOT` para a raiz dela antes do `bundle install`.

A carga usa `wrk` se estiver no PATH; senão usa `ab` (vem com o macOS e o Apache).

## Rodar

```sh
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb            # 3 rodadas por combinação
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --quick    # 1 rodada, carga menor, para teste local
bundle exec ruby allocations.rb                       # só alocações por request
```

Os resultados saem em `results/latest.json`.

## Baseline e comparação

```sh
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --save-baseline   # grava results/baseline.json
RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --compare         # compara o boto com o baseline
```

Regressão: req/s caiu mais de 10% (as rodadas num runner compartilhado do CI variam ~7%), p99 subiu mais de 5%, ou alocações por request aumentaram. Nesse caso o script sai com código 1. Sem baseline, avisa e sai com 0. `--compare` e `--save-baseline` podem vir juntos: a comparação roda antes de gravar.

Compare sempre com o mesmo `RUBY_YJIT_ENABLE` com que gravou o baseline: o YJIT muda as alocações por request.

## Testes

```sh
bundle exec ruby -Itest -e 'Dir["test/**/*_test.rb"].sort.each { |f| require File.expand_path(f) }'
```

## Atenção

Números de máquinas diferentes não são comparáveis. Compare só resultados gerados na mesma máquina, com o mesmo Ruby e o mesmo YJIT.
