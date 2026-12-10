# 0061: transação de teste que não bloqueia o `publish` (`test_transaction`)

Status: aprovada

## Problema

O `publish` recusa rodar dentro de uma transação (`Boto::PubSub::TransactionError`):
quem assina veria um evento de um dado que ainda pode sofrer rollback. A
recusa lê a marca `Fiber[Boto::Concurrency::TRANSACTION_KEY]`, que o
`Repository#transaction` liga e, no fim, devolve ao valor anterior.

O isolamento de teste que o próprio Boto sugere é pôr o teste dentro de
`transaction(rollback: :always)`: o comentário do `transaction` diz isso, e o
teste gerado pelo `boto g repository` também. Com essa transação em volta do
teste, a marca fica ligada o tempo todo. Uma operation que faz certo (grava na
transação dela e só publica depois do commit) levanta `TransactionError` no
teste, porque a transação de fora continua aberta.

O `taskboard` dos exemplos (proposta 0056) esbarrou nisso: 8 testes de criar e
mover card quebram. Qualquer projeto que teste `publish` com o rollback sugerido
cai no mesmo erro, e a mensagem manda "publicar depois do commit", que é
exatamente o que o código já faz.

## API pública

Um método de classe novo no repository, feito para o isolamento de teste:

```ruby
# apps/tasks/test/test_helper.rb
module RollbackEachTest
  def run(...)
    Tasks::CardRepository.test_transaction { super }
  end
end
Minitest::Test.prepend(RollbackEachTest)
```

```ruby
# o que a operation já faz, e agora passa no teste
class Tasks::Cards::Move < Boto::Operation
  def call(input)
    card = Tasks::CardRepository.transaction { mover(input) }   # marca ligada só aqui dentro
    publish(Tasks::Boards::Channel.for(card.board_id), :card_moved, card)   # ok, também no teste
    success(card)
  end
end
```

Assinatura:

```ruby
Boto::Repository.test_transaction { ... }  # => o valor do bloco; tudo que foi gravado sofre rollback
```

Regras:

- **Sempre rollback:** abre `database.transaction(rollback: :always)`.
- **A marca vira `:test`, e não `true`:** o `publish` só recusa quando a marca é
  `true`. Um `transaction` aberto dentro dela volta a ligar `true` e, no fim,
  devolve `:test`. Assim, um `publish` *dentro* da transação da operation
  continua recusado no teste, como em produção.
- **O `concurrently` continua recusado** com qualquer marca: os blocos usariam
  outras conexões e não veriam o que o teste gravou.
- **Não aninha:** chamado dentro de outro `transaction` ou `test_transaction`,
  levanta `ArgumentError`. Senão a marca `:test` esconderia uma transação de
  verdade aberta em volta.

## Estrutura

- `gems/boto-rb/lib/boto/concurrency.rb`: constante `TEST_TRANSACTION = :test`
  ao lado de `TRANSACTION_KEY`.
- `gems/boto-rb/lib/boto/pub_sub/helpers.rb`: o `publish` recusa só com
  `Fiber[TRANSACTION_KEY] == true`.
- `gems/boto-rb-data/lib/boto/repository/writing.rb`: `test_transaction`; o
  comentário do `transaction` deixa de sugerir o `rollback: :always` para
  testes e aponta o método novo.
- `gems/boto-rb-cli/templates/generate/repository/test.rb.erb`: o `flunk`
  sugere `test_transaction`.
- `examples/taskboard`: o `test_helper` passa a usar `test_transaction` (depois
  da release que traz o método).

O `transaction(rollback: :always)` continua funcionando como hoje. Os testes do
tutorial (`site/_tutorial/`) não publicam e só mudam no próximo replay depois
da release.

## Fase do roadmap

2.x, junto com os exemplos (proposta 0056), como correção de algo que um
exemplo revelou.

## Performance

Nada no boot nem por request: o `publish` troca um teste de verdade por uma
comparação com `true`.

## Segurança

O risco é um evento sair antes do commit em produção. A marca `:test` só
existe dentro de `test_transaction`, que sempre faz rollback e não pode
envolver uma transação de verdade (não aninha). Um `publish` dentro de um
`transaction` continua recusado em qualquer lugar. Um código de produção que
chamasse `test_transaction` nunca gravaria nada, então o erro aparece logo.

## Compatibilidade

Só adição, minor. O `boto-rb-data` já exige o `boto-rb` da mesma versão. No
CHANGELOG (`Unreleased`):

- `Added`: `Boto::Repository.test_transaction` para isolar testes que
  publicam eventos.
- `Fixed`: o `publish` depois do commit de uma operation levantava
  `TransactionError` dentro do rollback de um teste.

Docs, nas duas línguas: a seção de testes do guia de banco
(`guide/database.md`) e a nota do `publish` em `guide/real-time.md`.

## Testes planejados

- `boto-rb`, `pub_sub`: o `publish` levanta com a marca `true` e publica com
  a marca `:test`.
- `boto-rb-data`, `writing_test.rb`:
  - o `test_transaction` faz rollback do que foi gravado e devolve o valor do
    bloco;
  - dentro dele a marca é `:test`, um `transaction` dentro dele marca `true` e
    devolve `:test`, e depois de sair a marca volta ao valor anterior (também
    quando o bloco levanta);
  - dentro de um `transaction` ou de outro `test_transaction`, levanta
    `ArgumentError`;
  - o `concurrently` continua recusado dentro dele;
  - um repository com `publish` depois do commit, dentro do `test_transaction`,
    entrega o evento ao `MemoryStore`.
- `boto-rb-cli`: o teste do gerador de repository confere a sugestão nova.

## Alternativas descartadas

- **Tratar `rollback: :always` como isolamento de teste:** um dry run em
  produção também usa essa opção, e um `publish` dentro dele mandaria evento
  de algo que nunca foi gravado.
- **Limpar as tabelas depois de cada teste no exemplo:** contorna só o
  `taskboard` e deixa a armadilha para quem segue a sugestão do framework.
- **Desligar a recusa do `publish` em `BOTO_ENV=test`:** os testes deixariam
  de pegar um `publish` dentro da transação da operation, que é o erro que a
  recusa existe para pegar.
- **Uma opção no `transaction` (`isolation:`):** o Sequel já usa `isolation:`
  para o nível de isolamento; um nome próprio deixa a intenção clara.
