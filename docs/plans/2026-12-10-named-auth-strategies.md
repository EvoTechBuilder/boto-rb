# Plano: estratégias de autenticação com nome

Proposta: [0063](../proposals/0063-named-auth-strategies.md). Status: em revisão.

## Objetivo

`plugin.use :auth, strategies: { admin: { strategy: :jwt, ... } }` declara
estratégias com nome no `config/plugins.rb`; o endpoint usa
`authenticate :admin`; o login assina com `issue_token(..., strategy: :admin)`;
o OpenAPI mostra o esquema `admin`.

## Fora de escopo

- Opções no `authenticate` junto com um nome de `strategies:` (recusado no boot).
- Estratégias com nome fora do `:auth` (outros plugins).

## Tasks

### 1. Security: `strategies:` no `:auth`

- **Arquivos:** `gems/boto-rb-security/lib/boto/plugins/auth.rb`,
  `gems/boto-rb-security/test/boto/plugins/auth_strategies_test.rb` (novo).
- **Comportamento:**
  - `configure(strategy:, strategies: {}, **options)`: cada valor é um Hash
    com `strategy:` e as opções, montado pelo `build_strategy` de hoje; a
    chave é Symbol no formato `STRATEGY_FORMAT`; um nome igual ao de um
    esquema embutido (`basic bearer api_key jwt signature`) levanta
    `ArgumentError` com mensagem clara.
  - `named_strategy?(name)` e `for_strategy(name)`: devolve um `:auth` que
    usa a estratégia nomeada (a mesma instância, sem montar outra), com
    `scheme_name` igual ao nome.
  - `scheme_name`: nil no `:auth` do projeto (o OpenAPI segue usando o nome
    da classe), o nome na cópia de `for_strategy`.
  - `start`: `load!` na principal e em todas as nomeadas.
  - `issue_token(claims, expires_in:, strategy: nil)`: com `strategy:`,
    assina com a nomeada; nome inexistente ou que não é `Jwt` levanta
    `ArgumentError`.
- **Testes:** os comportamentos acima, inclusive que o lambda de uma
  nomeada é lido no `start`, e que `for_strategy` devolve o mesmo objeto de
  estratégia em duas chamadas.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 2. Core: `authenticate :nome` usa a estratégia do projeto

- **Arquivos:** `gems/boto-rb/lib/boto/http/app/endpoint_catalog.rb`,
  `gems/boto-rb/lib/boto/openapi.rb`,
  `gems/boto-rb-security/test/integration/named_strategies_test.rb` (novo;
  o core não depende da gem de segurança, então o teste de ponta a ponta
  fica nela, como o `openapi_security_test.rb`).
- **Comportamento:**
  - `endpoint_auth`: se o `:auth` do projeto (em `@endpoint_plugins`, mesmo
    que o endpoint dê `skip :auth`) responde a `named_strategy?` e tem o
    nome, usa `project_auth.for_strategy(name)`; com opções no
    `authenticate` junto, levanta `ArgumentError` no boot. Senão, o caminho
    de hoje.
  - `OpenAPI.security_schemes` e o `security` do endpoint: usam
    `auth.scheme_name` quando ele responde e não é nil; senão o nome da
    classe, como hoje.
- **Testes (integração):** um app com `:auth` de bearer (parceiro) e
  `strategies: { admin: jwt }`; endpoint `authenticate :admin` aceita o JWT
  e recusa o bearer (401); endpoint comum aceita o bearer e recusa o JWT;
  token expirado e assinado com outro segredo dão 401; `skip :auth` com
  `authenticate :admin` funciona; nome inexistente e nome com opções param o
  boot; dois endpoints compartilham a mesma estratégia; o OpenAPI tem os
  esquemas `bearer` e `admin` e o `security` certo em cada endpoint.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` e
  `cd gems/boto-rb-security && bundle exec rake test`.

### 3. CHANGELOG e site

- **Arquivos:** `CHANGELOG.md`; `site/guide/authentication.md` e
  `site/pt-BR/guide/authentication.md` (seção "duas autenticações num
  projeto"); `site/reference/plugins.md` e `site/pt-BR/reference/plugins.md`
  (`strategies:` do `:auth` e `issue_token(strategy:)`).
- **Prova:** build do site, htmlproofer e `check_coverage.rb`.
- **Depende de:** 2.

### 4. Fechar

- Suítes de `boto-rb`, `boto-rb-security` e `boto-rb-cli` com YJIT ligado e
  desligado; plano concluído; `CLAUDE.md` (peças de autenticação); push
  quando o usuário pedir; depois, a task 7 dos exemplos retoma com
  `authenticate :admin`.
