---
paths:
  - "**/test/**/*.rb"
---

# Testes

- Use Minitest e siga o estilo já presente na gem.
- `test/` espelha a estrutura do código testado (`lib/boto/router.rb` ->
  `test/boto/router_test.rb`).
- Teste o endpoint chamando `call` direto, com os params como keyword args e
  sem subir servidor.
- Para testar a pilha Rack (roteador, plugins, ordem de middlewares), use
  `Rack::MockRequest`, sem adicionar gem de teste.
- Não use rede real, `sleep` nem dependência de ordem entre testes.
  Exceção: testes de concorrência (fibers dentro de `Async`/`Sync`) podem usar
  `sleep` curto (até 0,2 s) para provar paralelismo ou timeout.
- Teste com `fork` real colhe todos os filhos no `ensure` e pula sem
  `Process.respond_to?(:fork)`; nenhum processo pode sobrar.
- Comando do CLI que chama processo externo (`bundle`, `git`, servidor) recebe
  um executor injetável (`process_runner:`, `server_factory:`, `repl:`) e o
  ambiente por `env:`; nos testes use dublês. Nunca rode `bundle install` de
  verdade num teste.
- A suíte precisa passar com YJIT ligado e desligado
  (`RUBY_YJIT_ENABLE=1` e sem a variável).
