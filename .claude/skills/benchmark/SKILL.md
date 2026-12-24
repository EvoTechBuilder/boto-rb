---
name: benchmark
description: Use ao mexer no caminho quente do core do Boto (roteador, dispatch de endpoint, params, schemas, middlewares) ou ao comparar o Boto com Roda e Sinatra. Mede antes e depois e reporta a diferença.
---

# Benchmark

Os cenários ficam em `benchmarks/` (lista e descrição no
`benchmarks/README.md`). `hello` e `db` têm um app equivalente em Boto, Roda e
Sinatra; os outros (`db_schema`, `db_auth`, `db_auth_redis`, `db_repository`,
`io`, `io_concurrently`, `hello_telemetry`, `hello_telemetry_plugins`, `web_page`, `web_action` e `web_layout`
(página de 50 itens, uma ação e um componente no layout, da `boto-rb-web`), e `db_repository_postgres`
(o `db_repository` num PostgreSQL, só com `BOTO_TEST_POSTGRES_URL`; no macOS,
com `?gssencmode=disable`)) medem só o Boto; o Boto lê pela camada `Boto::Orm` da
`boto-rb-data` e Roda e Sinatra pelo Sequel. O `repository_allocations.rb` mede `find`, `where` e `create`
direto no Repository, sem servidor; o `sse`
é um script próprio (`benchmarks/sse.rb`: memória por stream, latência de entrega), como o `benchmarks/jobs.rb` (roda da raiz: custo do enfileiramento, jobs por segundo, memória por processo), e o `websocket`
também (`benchmarks/websocket.rb`: memória por socket, ecos por segundo, entrega). Mudança no caminho quente da
`boto-rb-data` (Repository, Model, `Boto::Orm`) se mede também na suíte
`benchmarks/orm/` (veja o `README.md` dela): no container, sempre `docker compose run --build`
(a imagem copia o código no build); no host, o Sequel só tem o `sequel_pg` com `BUNDLE_WITH=sequel_pg`, então
antes/depois do boto vale no host, e a comparação com o Sequel, no container. Cenário que depende de código novo
é pulado com aviso quando a base medida (`BOTO_ROOT`) não o tem.

## Regras de medição

- O mesmo servidor (Falcon), a mesma versão do Ruby e YJIT ligado para os
  três frameworks.
- Aquecimento antes de medir e pelo menos 3 rodadas por cenário. Reporte a
  mediana.
- Métricas: req/s, latência p99 e objetos alocados por request
  (diferença de `GC.stat(:total_allocated_objects)` em N requests divididos por
  N).
- Nada pesado rodando na máquina ao mesmo tempo.

## Passos

1. Antes de mudar o código, guarde os números, em `benchmarks/`:
   `RUBY_YJIT_ENABLE=1 bundle exec ruby run.rb --save-baseline`.
2. Faça a mudança.
3. Rode de novo com `--compare` no lugar de `--save-baseline`.
4. Mostre uma tabela com cenário, métrica, antes, depois e variação em %.
5. Os limites de regressão estão em `benchmarks/support/comparison.rb`: req/s
   10% menor, p99 5% e 1 ms maior, ou meio objeto a mais por request. Passou
   de um deles, reporte e pergunte antes de seguir.
