# Plano: peças para montar a autenticação da API

Status: **concluído**

Proposta aprovada: [0039](../proposals/0039-auth-building-blocks.md). Versão
alvo: 0.29.0.

## Objetivo

Dar ao dev as peças para montar a autenticação da API sem mágica:
- esquemas em `Boto::Authentication::*` para herdar e escrever só a regra;
- `authorize`, `rate_limit` e `unauthorized` no endpoint;
- `Boto::Security::Password` e `Boto::Security::Token` para o login.

## Fora de escopo

- Refresh token.
- Mais de uma estratégia por endpoint (depois da 1.0).
- JWKS.
- `boto generate auth`.
- OAuth2/OIDC e sessões com cookie.

## Emissão do token e pasta das estratégias

Os dois já estão na proposta:

- **Emissão do token:** `app.plugin(:auth).issue_token(...)`, com
  `app.plugin(name)` no core. `Boto::Security::Token.issue` recebe a
  configuração explícita.
- **Pasta das estratégias:** `middlewares/auth/`, recomendada, e
  `middlewares/` passa a carregar sob `Pedidos::Middlewares` (seção 5 da
  proposta). A estratégia fica `Pedidos::Middlewares::Auth::UserToken`. O nome
  antigo dos middlewares (`Pedidos::RequestId`) vale até a 1.0, com aviso.

## Decisões de implementação

**Esquemas:**
- O plugin chama `strategy.call(env)`.
- Cada esquema implementa `call(env)`: extrai e valida o protocolo e, se der
  certo, chama `authenticate(<dado>)`.
- A base `Boto::Authentication#call(env)` só chama `authenticate(env)`. É por
  isso que um esquema novo implementa `authenticate(env)`.
- **Opções:** os esquemas seguem o padrão do `Boto::Plugin`, com
  `initialize(**options)` chamando o `configure` privado.
- **Opções da implementação padrão:**
  - `tokens:`, `credentials:` e `keys:` só são obrigatórias quando o
    `authenticate` vem do próprio esquema;
  - a checagem é `self.class.instance_method(:authenticate).owner == <Esquema>`.

**Busca da estratégia (`strategy:`):**
- Um símbolo vira `Boto::Authentication.const_get(Camelizado, false)` e precisa
  ser uma subclasse de `Boto::Authentication`.
- Uma classe precisa ser uma subclasse de `Boto::Authentication`.
- Qualquer outra coisa levanta `ArgumentError` (vira `BootError`).

**Aliases depreciados:**
- `Boto::Plugins::Auth.const_missing` resolve `Basic`, `Bearer`, `ApiKey`,
  `Jwt` e `Signature` para `Boto::Authentication::*`.
- Avisa uma vez por nome, em `warn`.

**`authorize` e `rate_limit` do endpoint:**
- Rodam em `App#run` e `#run_multipart`, depois dos args prontos e antes do
  `call`.
- Ordem: primeiro o `rate_limit`, depois o `authorize`. Assim o limite conta a
  tentativa mesmo quando o `authorize` nega.
- **No boot:** o `Entry` ganha um campo `guard`, com `nil` quando o endpoint não
  declara nenhum dos dois. Por request, o custo é um teste de `nil`.

**Limitador do endpoint:**
- O core pede ao plugin `:rate_limit` do projeto:
  `plugin.endpoint_limiter(limit:, period:, scope: endpoint.name)`.
- Sem `:rate_limit` no projeto, monta um pela `Configuration`, como o
  `endpoint_auth` já faz.
- O core só conhece o nome `:rate_limit` e o método `check!(key)`, que levanta
  `Boto::Error::TooManyRequests`.

**OpenAPI:** o endpoint documenta o 403 quando tem `authorize` e o 429 quando
tem `rate_limit`.

## Tasks

### 1. Base `Boto::Authentication` e os esquemas `Bearer`, `Basic` e `ApiKey`

- **Objetivo:**
  - criar a base com os helpers `bearer_token(env)`, `header(env, name)` e
    `secure_compare(a, b)`;
  - mover os três esquemas para `Boto::Authentication`, separando o protocolo
    (`call(env)`) do `authenticate(dado)`;
  - o plugin `:auth` acha a estratégia pelo símbolo ou pela subclasse;
  - aliases depreciados dos três.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/authentication.rb` (novo);
  - `gems/boto-rb-security/lib/boto/authentication/{bearer,basic,api_key}.rb`
    (novos, saem de `lib/boto/plugins/auth/`);
  - `gems/boto-rb-security/lib/boto/plugins/auth.rb`;
  - testes em `gems/boto-rb-security/test/boto/authentication/` (movidos de
    `test/boto/plugins/auth/`) e em `test/boto/plugins/auth_test.rb`.
- **Testes:**
  - os testes de hoje dos três passam sem mudar o comportamento;
  - uma subclasse recebe o token, `username, password` ou a chave, e o retorno
    vira o principal;
  - `nil` responde 401;
  - o `authenticate` não roda sem o header;
  - `tokens:` é obrigatório sem sobrescrever e opcional ao sobrescrever;
  - uma opção própria no `configure` com `super` funciona, e uma desconhecida
    é erro;
  - `strategy: :foo` acha `Boto::Authentication::Foo` definida no teste;
  - uma classe que não herda de `Boto::Authentication` é erro;
  - um esquema novo herdando da base direto funciona;
  - `Boto::Plugins::Auth::Bearer` funciona e avisa uma vez.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`

### 2. Esquemas `Jwt` e `Signature`

- **Objetivo:**
  - mover `Jwt` e `Signature` para `Boto::Authentication`, como na task 1;
  - `Jwt#authenticate(claims)` recebe as claims verificadas e, por padrão,
    devolve as claims;
  - `Signature#authenticate(body)` recebe o corpo conferido e, por padrão,
    devolve o principal de hoje;
  - aliases depreciados dos dois.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/authentication/{jwt,signature}.rb`;
  - remover `lib/boto/plugins/auth/{jwt,signature}.rb`;
  - `lib/boto/plugins/auth.rb` (os aliases);
  - os testes movidos para `test/boto/authentication/`.
- **Testes:**
  - os de hoje passam;
  - a subclasse recebe as claims só depois de a assinatura e o `exp` serem
    conferidos (JWT expirado ou com assinatura errada responde 401 sem chamar
    o `authenticate`);
  - a subclasse de `Signature` recebe o corpo;
  - os aliases avisam.
- **Dependências:** 1.
- **Comando:** igual ao da task 1.

### 3. `Boto::Security::Password`

- **Objetivo:**
  - `hash(password)` e `verify(password, hash)` com o scrypt do OpenSSL:
    N=2^15, r=8, p=1, sal de 16 bytes;
  - formato `$scrypt$v1$<N>$<r>$<p>$<sal b64>$<hash b64>`;
  - `verify` compara em tempo constante e devolve `false` para um hash
    inválido.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/security/password.rb`;
  - `test/boto/security/password_test.rb`.
- **Testes:**
  - a senha certa passa e a errada não;
  - um hash inválido (malformado, versão desconhecida, `nil`) devolve `false`;
  - dois hashes da mesma senha são diferentes;
  - o formato traz a versão e os custos;
  - uma senha que não é String é `ArgumentError`.
  - **Custo nos testes:** um custo menor, injetável (`cost:` privado ou uma
    constante sobrescrita no teste), para a suíte não ficar lenta.
- **Dependências:** nenhuma (roda em paralelo com a 1).
- **Comando:** `cd gems/boto-rb-security && bundle exec ruby -Itest test/boto/security/password_test.rb`

### 4. `app.plugin(name)` no core

- **Objetivo:** o `ProjectContext` ganha `plugins` (a lista congelada das
  instâncias) e `plugin(name)`, que devolve o plugin pelo `plugin_name` ou
  `nil`. O boot passa `config.plugins`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/project_context.rb`;
  - `gems/boto-rb/lib/boto/solution/boot.rb`;
  - `gems/boto-rb/test/boto/project_context_test.rb`.
- **Testes:**
  - `plugin(:auth)` acha o plugin e devolve `nil` para um nome ausente;
  - os testes de boot de hoje passam.
- **Dependências:** nenhuma (paralela à 1 e à 3).
- **Comando:** `cd gems/boto-rb && bundle exec rake test`

### 5. `Boto::Security::Token` e `issue_token`

- **Objetivo:**
  - `Token.random(bytes = 32)`: `SecureRandom.urlsafe_base64`;
  - `Token.issue(claims, expires_in:, secret: nil, private_key: nil, algorithm:, issuer: nil, audience: nil)`:
    - acrescenta `exp` e `iat`;
    - `expires_in` é obrigatório e positivo;
    - `none` é recusado;
  - `Boto::Authentication::Jwt#issue(claims, expires_in:)` usa a própria
    configuração: o primeiro algoritmo e o `iss`/`aud`. Com `public_key:` sem
    chave privada, levanta um erro claro;
  - `Plugins::Auth#issue_token(claims, expires_in:)` delega à estratégia, ou
    levanta `ArgumentError` quando ela não é um `Jwt`.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/security/token.rb`;
  - `lib/boto/authentication/jwt.rb`;
  - `lib/boto/plugins/auth.rb`;
  - `test/boto/security/token_test.rb`;
  - `test/boto/plugins/auth_test.rb`.
- **Testes:**
  - um token de `issue_token` é aceito pelo mesmo `:auth`;
  - um token expirado é recusado;
  - `issue_token` com estratégia bearer dá erro claro;
  - `random` tem o tamanho certo;
  - `issue` sem `expires_in` ou com `none` dá erro.
- **Dependências:** 2.
- **Comando:** igual ao da task 1.

### 6. `authorize` e `unauthorized` no endpoint (core)

- **Objetivo:**
  - `authorize { |principal, **params| ... }` guarda o bloco;
  - os keywords que o bloco declara são lidos de `block.parameters` no
    `compile!`, e só esses são passados;
  - o `App` monta o guard no boot e, por request:
    - sem principal, responde 401;
    - bloco falso, responde 403 (`Boto::Error::Forbidden`);
  - erros de boot:
    - `authorize` com `skip :auth`;
    - `authorize` num endpoint sem `:auth` na cadeia;
  - helper privado `unauthorized(detail = nil)`;
  - o OpenAPI documenta o 403.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/endpoint/endpoint.rb`;
  - `gems/boto-rb/lib/boto/http/app.rb` (o `Entry` com `guard`, em `run` e
    `run_multipart`);
  - o gerador de OpenAPI, se a lista de status vier de lá;
  - testes em `test/boto/endpoint/endpoint_test.rb` e num
    `test/boto/http/app_authorize_test.rb` novo.
- **Testes:**
  - verdadeiro segue e falso responde 403 em JSON;
  - o bloco recebe `id:` quando o declara;
  - `skip :auth` com `authorize` é erro de boot;
  - sem principal responde 401;
  - um endpoint sem `authorize` não muda;
  - `unauthorized` responde 401.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` (com e sem
  `RUBY_YJIT_ENABLE=1`)

### 7. Limitador por endpoint no `:rate_limit` (security)

- **Objetivo:**
  - `RateLimit#endpoint_limiter(limit:, period:, scope:)` devolve um
    `EndpointLimiter` que usa o mesmo store, com o prefixo `"endpoint:#{scope}:"`;
  - `EndpointLimiter#check!(key)` grava `Secrets.digest` da chave em hex, e
    passou do limite levanta `Boto::Error::TooManyRequests.new(reset_in)`;
  - `Secrets.digest` passa a ser público, porque a proposta o usa no exemplo
    da `PartnerKey`.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/plugins/rate_limit.rb`;
  - `lib/boto/plugins/rate_limit/endpoint_limiter.rb` (novo);
  - `lib/boto/security/secrets.rb`;
  - `test/boto/plugins/rate_limit/endpoint_limiter_test.rb`.
- **Testes:**
  - conta e bloqueia, com o `reset_in` certo;
  - dois scopes não se misturam;
  - a chave gravada no store não é o texto puro;
  - o `:rate_limit` do projeto segue igual.
- **Dependências:** nenhuma (paralela à 6).
- **Comando:** igual ao da task 1.

### 8. `rate_limit` no endpoint (core)

- **Objetivo:**
  - a DSL `rate_limit limit:, period:, key:`, com `key:` Symbol (param ou campo
    do body) ou callable sobre o Hash de args;
  - o `App` monta o limitador no boot (ver as decisões) e o chama antes do
    `authorize`;
  - o 429 sai com `Retry-After`;
  - o OpenAPI documenta o 429;
  - erros de boot: declarar duas vezes; `key:` que não é Symbol nem callable;
    um Symbol que não é param nem campo do body.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/endpoint/endpoint.rb`;
  - `gems/boto-rb/lib/boto/http/app.rb`;
  - testes em `test/boto/endpoint/endpoint_test.rb` e
    `test/boto/http/app_rate_limit_test.rb` (com um plugin `:rate_limit` falso,
    como o `Stand::Auth` de `app_plugins_for_test.rb`).
- **Testes:**
  - bloqueia na N+1ª chamada com a mesma chave;
  - outra chave passa;
  - `key: :email` lê do body;
  - funciona com o bloco;
  - sem `:rate_limit` no projeto, usa um store próprio;
  - o limite conta antes do `authorize`.
- **Dependências:** 6 e 7.
- **Comando:** igual ao da task 6.

### 9. Store Redis e E2E

- **Objetivo:**
  - um teste do `EndpointLimiter` com `Boto::Redis::RateLimitStore`, pulado sem
    Redis, como os outros dessa gem;
  - um teste de integração na `boto-rb-security`, com um app de verdade montado
    por `Rack::MockRequest`, cobrindo:
    - cadastro com `Password.hash`;
    - login com `issue_token`;
    - uma chamada autenticada com uma subclasse de `Jwt` que carrega o usuário;
    - um `authorize` que nega;
    - o 429 depois de 5 logins errados.
- **Arquivos:**
  - `gems/boto-rb-redis/test/boto/redis/endpoint_limiter_test.rb`;
  - `gems/boto-rb-security/test/integration/auth_building_blocks_test.rb`.
- **Testes:** os descritos acima.
- **Dependências:** 4, 5 e 8.
- **Comando:**
  - `cd gems/boto-rb-security && bundle exec ruby -Itest test/integration/auth_building_blocks_test.rb`;
  - `cd gems/boto-rb-redis && bundle exec rake test`.

### 10. Documentação

- **Objetivo:** documentar tudo isto.
- **Arquivos:**
  - `gems/boto-rb-security/README.md`: esquemas, herança, `authorize`,
    `rate_limit` do endpoint, `Password`, `Token` e um exemplo de login. As
    estratégias aparecem em `middlewares/auth/`, como
    `Pedidos::Middlewares::Auth::*`, com o aviso de que não são
    `Boto::Middleware` e não entram no `app.middleware`;
  - os READMEs do core e do CLI e os exemplos com middlewares do projeto
    usam `<Projeto>::Middlewares::`;
  - `CHANGELOG.md`: Added e Deprecated;
  - o README do core, nos pontos em que fala de `authenticate` e de
    `principal`.
- **Testes:** os exemplos batem com a API dos testes da task 9.
- **Dependências:** 9 e 12.

### 11. `middlewares/` sob `<Projeto>::Middlewares` (core)

- **Objetivo:**
  - o `ProjectLoader` registra a pasta do tipo `middlewares` (a padrão ou a de
    `paths:`) com `push_dir(dir, namespace: <Projeto>::Middlewares)`, e cria o
    módulo antes do `setup`;
  - as outras pastas padrão continuam raiz;
  - **alias depreciado:** um `const_missing` no namespace do projeto resolve
    `Pedidos::RequestId` para `Pedidos::Middlewares::RequestId` quando ela
    existe, com um aviso por nome (`warn`, no `error_output` do boot quando
    houver). Uma constante do projeto com o mesmo nome vence, porque o
    `const_missing` nem roda;
  - o reload e o isolamento seguem valendo: o scanner de isolamento e o
    `ProjectLayout` tratam a pasta como raiz com namespace próprio;
  - ajustar os testes e fixtures que definem middlewares do projeto sem o
    `Middlewares`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/solution/project_loader.rb`;
  - `gems/boto-rb/lib/boto/solution/project_layout.rb`, se a raiz precisar
    dizer o namespace;
  - `gems/boto-rb/lib/boto/solution/isolation/scanner.rb`, se ele derivar a
    constante do caminho;
  - os testes `test/boto/solution/project_loader_test.rb`,
    `boot_configuration_test.rb` e os de middleware que usam a pasta.
- **Testes:**
  - `middlewares/request_id.rb` vira `Pedidos::Middlewares::RequestId`;
  - com `paths: { middlewares: "infra/http" }`, idem;
  - `middlewares/auth/user_token.rb` vira
    `Pedidos::Middlewares::Auth::UserToken`;
  - `Pedidos::RequestId` funciona e avisa uma vez;
  - um `models/request_id.rb` vence o alias, sem aviso;
  - `app.middleware [Pedidos::Middlewares::RequestId]` no `config/app.rb`
    funciona;
  - o reload de um middleware alterado funciona;
  - toda a suíte do core passa.
- **Dependências:** 4 (as duas mexem no boot).
- **Comando:** `cd gems/boto-rb && bundle exec rake test` (com e sem
  `RUBY_YJIT_ENABLE=1`)

### 12. `boto check` e templates com o nome novo (cli)

- **Objetivo:**
  - o `boto check` avisa, sem falhar, sobre cada referência ao nome antigo de
    um middleware do projeto (`Pedidos::RequestId` quando o arquivo está em
    `middlewares/`), com arquivo, linha e o nome novo;
  - o `AGENTS.md.erb` da solution e qualquer template ou documentação do CLI
    que cite um middleware do projeto usam `<Projeto>::Middlewares::`.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/` (um notice novo, no padrão do
    `LoadedFoldersNotice`);
  - o comando `check`;
  - `gems/boto-rb-cli/templates/solution/AGENTS.md.erb`;
  - os testes ao lado.
- **Testes:**
  - o nome antigo é apontado com arquivo e linha;
  - o nome novo não é apontado;
  - um projeto sem middlewares não recebe aviso.
- **Dependências:** 11.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`

## Ordem

- **Em paralelo:** 1, 3, 4, 6 e 7.
- **Depois:** 2 (depois da 1), 5 (depois da 2), 8 (depois da 6 e da 7), 11
  (depois da 4) e 12 (depois da 11).
- **Por último:** 9 e 10.
- **No fechamento:**
  - a suíte completa com e sem YJIT;
  - a skill `benchmark` nos cenários `db_auth` e `hello`, porque o
    `run` do `App` ganha um teste de `nil`;
  - a skill `sync-claude-context`.
