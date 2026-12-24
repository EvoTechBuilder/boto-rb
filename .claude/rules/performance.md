---
paths:
  - "gems/boto-rb/lib/**/*.rb"
  - "gems/boto-rb-web/lib/**/*.rb"
  - "gems/boto-rb-data/lib/**/*.rb"
  - "gems/boto-rb-storage/lib/boto/plugins/storage.rb"
  - "gems/boto-rb-telemetry/lib/**/*.rb"
  - "gems/boto-rb-jobs/lib/**/*.rb"
  - "gems/boto-rb-oidc/lib/boto/authentication/**/*.rb"
---

# Caminho quente do core

O core está no caminho de cada request, e o benchmark no CI falha se a
performance piorar.

- Resolva no boot tudo o que puder: compilar rotas, ler a declaração dos
  params, montar a pilha de middlewares, criar os serializadores dos schemas.
- Em tempo de request, não use `define_method`, `method_missing`,
  `instance_variable_get`/`set`, `send` com nome dinâmico nem `Class.new`.
- Nada de `eval`/`instance_eval` de string nem `extend` por request: código
  gerado (templates) vira método de uma classe montada uma vez (veja
  `Boto::Web::CodeClass`); com YJIT, compilar por request custa dez vezes mais.
- Evite alocar objetos por request: congele strings e hashes constantes,
  reaproveite objetos imutáveis e não crie arrays ou hashes intermediários
  que poderiam ser evitados.
- Não use exceção para controle de fluxo no caminho normal (rota não
  encontrada, param inválido).
- Antes de mudar roteador, dispatch, params ou serialização, rode a skill
  `benchmark` antes e depois da mudança e informe a diferença.
- Na `boto-rb-data` a mesma regra vale por query: o Repository, o pool, o
  adapter do SQLite e o compilador do builder (`Boto::Orm`) têm testes de
  alocação (`*allocation_test.rb` em `gems/boto-rb-data/test/`), e uma
  mudança no caminho de leitura ou escrita se mede com
  `benchmarks/repository_allocations.rb`.
- O código roda num reactor de fibers: nada de `Thread.new`, laço pesado de
  CPU ou chamada bloqueante no caminho do request. Para IO em paralelo, use
  `Boto::Concurrency` (`concurrently`).
- Streams SSE e WebSocket pagam por conexão e por mensagem, não por request:
  meça com `benchmarks/sse.rb` e `benchmarks/websocket.rb`.
