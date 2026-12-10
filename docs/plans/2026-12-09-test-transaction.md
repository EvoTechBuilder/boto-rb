# Plano: transação de teste (`test_transaction`)

Proposta: [0061](../proposals/0061-test-transaction.md). Status: em revisão.

## Objetivo

`Boto::Repository.test_transaction { }` isola um teste com rollback sem
bloquear o `publish` feito depois do commit de uma operation; o `taskboard`
passa a usá-lo e destrava a task 4 dos exemplos.

## Fora de escopo

- Liberar o `concurrently` dentro do isolamento de teste.
- Mudar os testes do tutorial (`site/_tutorial/`): eles não publicam e só
  mudam no próximo replay depois da release.
- A release em si (fica com a skill `release`).

## Tasks

### 1. Core: o `publish` recusa só a marca `true`

- **Arquivos:** `gems/boto-rb/lib/boto/concurrency.rb` (constante
  `TEST_TRANSACTION = :test`), `gems/boto-rb/lib/boto/pub_sub/helpers.rb`
  (recusa com `Fiber[TRANSACTION_KEY] == true`),
  `gems/boto-rb/test/boto/pub_sub/helpers_test.rb`,
  `gems/boto-rb/test/boto/concurrency_test.rb`.
- **Testes:** `publish` com a marca `:test` publica; com `true` levanta;
  `Concurrency.run` com a marca `:test` continua levantando.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 2. Data: `Repository.test_transaction`

- **Arquivos:** `gems/boto-rb-data/lib/boto/repository/writing.rb`,
  `gems/boto-rb-data/test/boto/repository/writing_test.rb`.
- **Comportamento:** levanta `ArgumentError` se a marca já está ligada; senão
  marca `:test`, roda `database.transaction(rollback: :always)` e restaura a
  marca anterior no `ensure`. O comentário do `transaction` aponta o método
  novo para testes.
- **Testes:** rollback do que foi gravado e valor do bloco devolvido; marca
  `:test` dentro; `transaction` dentro marca `true` e devolve `:test`; marca
  restaurada depois (também quando o bloco levanta); `ArgumentError` dentro de
  `transaction` e de `test_transaction`; `Boto.concurrently` recusado dentro.
- **Depende de:** 1 (a constante).
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### 3. CLI: o teste gerado de repository sugere `test_transaction`

- **Arquivos:** `gems/boto-rb-cli/templates/generate/repository/test.rb.erb`,
  `gems/boto-rb-cli/test/boto/cli/commands/generate/repository_test.rb`.
- **Testes:** o arquivo gerado cita `<Constante>.test_transaction { ... }`.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-cli && bundle exec ruby -Ilib -Itest test/boto/cli/commands/generate/repository_test.rb`.

### 4. CHANGELOG e site

- **Arquivos:** `CHANGELOG.md` (`Added` e `Fixed` no Unreleased),
  `site/guide/database.md` e `site/pt-BR/guide/database.md` (o
  `test_transaction` na lista de métodos e como isolar testes),
  `site/guide/real-time.md` e `site/pt-BR/guide/real-time.md` (a nota do
  `publish` cita o `test_transaction`).
- **Prova:** build do site, htmlproofer e `check_coverage.rb`.
- **Depende de:** 2.

### 5. Exemplo: o `taskboard` usa `test_transaction`

- **Arquivos:** `examples/taskboard/apps/tasks/test/test_helper.rb`.
- **Prova:** com as gems do repositório instaladas
  (`examples/script/install_gems`), `bin/boto check` e `bin/boto test` no
  `examples/taskboard` sem falhas, com YJIT ligado e desligado. Fecha a
  task 4 do plano dos exemplos.
- **Depende de:** 2.

Tasks 1 e 3 rodam em paralelo; 2 depois da 1; 4 e 5 depois da 2.
