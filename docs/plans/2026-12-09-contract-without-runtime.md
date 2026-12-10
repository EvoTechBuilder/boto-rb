# Plano: o contrato da API sem segredos nem banco

Proposta: [0062](../proposals/0062-contract-without-runtime.md). Status: em revisão.

## Objetivo

`boto openapi`, `boto client` e `boto check` geram o contrato com o app montado
sem `start` (`Boot#app(start: false)`), e as estratégias do `:auth` leem o
segredo dado como lambda no `start` do plugin ou no primeiro uso. O passo
`Check` do `taskboard` na CI dos exemplos volta a passar.

## Fora de escopo

- `:sessions` e `:csrf` (leem a `BOTO_SECRET_KEY` ao configurar): um spa
  referencia APIs, não projetos web.
- Outros comandos do CLI que sobem o app para servir (`run`, `deploy`,
  `console`, `test`).

## Tasks

### 1. Core: `Boot#app(name, start: false)`

- **Arquivos:** `gems/boto-rb/lib/boto/solution/boot.rb`,
  `gems/boto-rb/test/boto/solution/boot_start_test.rb` (novo).
- **Comportamento:** `start:` (padrão `true`) sai de `app_options` antes do
  `App.new`. Com `false`, o `build_app` não chama `app.start` (o
  `compile_models` continua). Cache: a chave ganha o estado; `app(start:
  false)` devolve o app iniciado se ele já existe no cache; `app(start: true)`
  nunca devolve um não iniciado.
- **Testes:** um plugin de teste que conta `start`: `start: false` não chama,
  `start: true` chama uma vez; o cache nas duas ordens; o `shutdown` não
  chama `stop` de um plugin que não começou (o `PluginLifecycle#stop` já
  ignora sem `start`).
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 2. Security: o lambda do segredo lido no `start` ou no primeiro uso

- **Arquivos:** `gems/boto-rb-security/lib/boto/authentication.rb`,
  `lib/boto/authentication/{jwt,basic,bearer,api_key,signature}.rb`,
  `lib/boto/plugins/auth.rb` e os testes de cada um em
  `gems/boto-rb-security/test/boto/authentication/` e
  `test/boto/plugins/auth_test.rb`.
- **Comportamento:**
  - Base: `load!` público e idempotente chama o hook privado `load_secrets`
    uma vez. O `initialize` chama `load!` logo depois do `configure` quando
    nenhuma opção é chamável (valor literal: falha ao configurar, como hoje).
  - Cada estratégia guarda a opção crua no `configure` e resolve e valida no
    `load_secrets`; o `call` (e o `issue` do jwt) chama `load!` antes de usar.
  - `Boto::Plugins::Auth#start` chama `strategy.load!`.
- **Testes:** por estratégia, o lambda não é chamado no `new`, é chamado uma
  vez no `load!` e uma vez no primeiro `call` sem `load!`; valor literal
  inválido levanta no `new`; o `:auth` com lambda que levanta faz o `start`
  do app levantar `Boto::BootError` com `plugin :auth failed to start`.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 3. CLI: o contrato sem `start`

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/openapi.rb`,
  `lib/boto/cli/frontend/client_sync.rb`, os testes de `openapi` e
  `client` em `gems/boto-rb-cli/test/boto/cli/commands/`.
- **Comportamento:** o `boot.app` do `openapi` e do `ClientSync#openapi_document`
  (o caminho sem `apps:`) passam `start: false`. O caminho com `apps:` (o
  `boto run`) segue com os apps já iniciados.
- **Testes:** numa solution de teste com `:database` sem migrations
  aplicadas e `:auth, strategy: :jwt, secret: -> { plugin.env.fetch("X") }`
  sem `X`, `boto openapi` escreve o documento e `boto client --check` de um
  spa que a referencia sai com 0.
- **Depende de:** 1 e 2.
- **Comando:** `cd gems/boto-rb-cli && bundle exec ruby -Ilib -Itest test/boto/cli/commands/openapi_test.rb` e o do `client_test.rb`.

### 4. CHANGELOG e site

- **Arquivos:** `CHANGELOG.md`; `site/reference/cli.md` e
  `site/pt-BR/reference/cli.md` (`openapi`, `client` e `check` não sobem
  plugins); a página de autenticação nas duas línguas (quando o segredo em
  lambda é lido).
- **Prova:** build do site, htmlproofer e `check_coverage.rb`.
- **Depende de:** 3.

### 5. Exemplo: o `taskboard` na CI

- **Prova:** com as gems do repositório, `bin/boto check` e `bin/boto client
  --check` no `examples/taskboard` sem `apps/tasks/.env.development.local` e
  sem `apps/tasks/db/development.sqlite3`; suítes das gems tocadas com YJIT
  ligado e desligado; push e o job `taskboard` verde.
- **Depende de:** 3.

Tasks 1 e 2 rodam em paralelo; 3 depois das duas; 4 e 5 depois da 3.
