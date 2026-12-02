# 0039: peças para montar a autenticação da API

Status: **implementada**

## Problema

O `:auth` (gem `boto-rb-security`) só **confere** credenciais, com as
estratégias embutidas (`basic`, `bearer`, `jwt`, `api_key`, `signature`). Para
montar a autenticação de uma API de verdade, o dev esbarra em quatro limites:

- **Estratégia própria:** só os nomes embutidos são aceitos. Um token guardado
  no banco, por exemplo, não tem por onde entrar (`unknown auth strategy`).
- **Do principal ao usuário:** o endpoint recebe a credencial crua (as claims
  do JWT, o nome do basic). Carregar o usuário fica repetido em cada `call`.
- **Autorização:** não há como declarar "só admin" e responder 403; a checagem
  vai à mão dentro do `call`.
- **Login:** para escrever o endpoint de login, o dev precisa escolher o hash de
  senha e assinar o token por conta própria. São as partes mais fáceis de errar.

A ideia não é o plugin fazer o login: é dar peças pequenas e explícitas. O
código de quem é o usuário, onde ele fica e o que pode fazer continua do dev.

## API pública

### 1. Estratégia do projeto: herdar do esquema

Cada esquema de autenticação é uma classe em `Boto::Authentication`:
`::Bearer`, `::Basic`, `::ApiKey`, `::Jwt` e `::Signature`. O esquema cuida
do protocolo: lê o header, valida o formato, compara em tempo constante e monta
o `WWW-Authenticate` do 401. O dev herda do esquema certo e escreve só a regra,
num método que já recebe o dado extraído:

```ruby
# apps/pedidos/middlewares/auth/session.rb: token opaco guardado no banco
class Pedidos::Middlewares::Auth::Session < Boto::Authentication::Bearer
  # O Bearer já leu "Authorization: Bearer <token>"; sem header, nem chega aqui.
  def authenticate(token)
    Pedidos::SessionRepository.active(token)&.user   # nil responde 401
  end
end

# apps/pedidos/middlewares/auth/user_token.rb: JWT emitido pelo login do projeto
class Pedidos::Middlewares::Auth::UserToken < Boto::Authentication::Jwt
  # O Jwt já conferiu assinatura, exp, iss e aud; recebe as claims válidas.
  def authenticate(claims)
    Pedidos::UserRepository.find(claims["sub"])     # usuário apagado: nil, 401
  end
end

# apps/pedidos/middlewares/auth/partner_key.rb
class Pedidos::Middlewares::Auth::PartnerKey < Boto::Authentication::ApiKey
  def authenticate(key)
    Pedidos::PartnerRepository.find_by(:key_digest, Boto::Security::Secrets.digest(key))
  end
end
```

```ruby
# apps/pedidos/config/plugins.rb: as opções do esquema continuam no plugin.use
plugin.use :auth, strategy: Pedidos::Middlewares::Auth::UserToken,
                  algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }

# ou só num endpoint (no corpo da classe, o env do projeto é Pedidos.app.env)
authenticate Pedidos::Middlewares::Auth::PartnerKey, header: "X-Partner-Key"
authenticate :jwt, algorithms: %w[HS256], secret: -> { Pedidos.app.env.fetch("JWT_SECRET") }
```

- **Uma estratégia por endpoint na v1:** o `authenticate` do endpoint troca o
  `:auth` do projeto naquele endpoint, na mesma posição, e só pode ser
  declarado uma vez. Aceitar alternativas ("o JWT do app ou a chave do
  parceiro") fica para depois da 1.0.
- **O `authenticate` do endpoint enxerga o env do projeto,** como o
  `config/plugins.rb`: o `:auth` dele é montado com o mesmo env (corrigido antes
  desta proposta, no Unreleased).

O método que o dev sobrescreve, por esquema:

| Esquema | `authenticate` recebe | Sem sobrescrever (o uso de hoje) |
|---|---|---|
| `Bearer` | o token | confere contra `tokens:` |
| `Basic` | `username, password` | confere contra `credentials:` |
| `ApiKey` | a chave (do `header:`) | confere contra `keys:` |
| `Jwt` | as claims já verificadas | devolve as claims |
| `Signature` | o corpo e a assinatura conferidos | devolve `{ signed: true }` |

- **O uso de hoje não muda:** `strategy: :bearer, tokens: [...]` é o próprio
  `Boto::Authentication::Bearer`, com a implementação padrão.
- **Ao sobrescrever,** as opções da implementação padrão (`tokens:`,
  `credentials:`, `keys:`) deixam de ser obrigatórias. As do protocolo
  (`header:`, `realm:`, as do JWT) continuam, validadas no boot.
- **O retorno é o principal:** o endpoint o vê em `principal`. É o lugar de
  carregar o usuário, uma vez por request. `nil` responde 401.
- **Opções próprias:** a subclasse pode aceitar opções a mais no `configure`
  privado, chamando `super` com as do esquema; opção desconhecida é erro no
  boot.
- **Uma instância por app**, criada no boot, serve todos os requests
  concorrentes: nada de estado por request em variável de instância.
- **O símbolo é o atalho do nome:** `strategy: :jwt` é
  `Boto::Authentication::Jwt`. Uma gem que define `Boto::Authentication::Oidc`
  já funciona com `strategy: :oidc`, sem registro.
- **`strategy:`** aceita o símbolo ou uma subclasse de um esquema. Outra
  classe, ou um símbolo sem classe correspondente, é erro no boot.
- **Esquema novo** (um cookie, um header de outro formato): herda de
  `Boto::Authentication`, a base dos esquemas, e implementa
  `authenticate(env)` e o `challenge`. É o caso raro; os helpers
  `bearer_token`, `header` e `secure_compare` ficam disponíveis.
- **Os nomes antigos** (`Boto::Plugins::Auth::Jwt` e os outros) ficam como
  aliases com aviso de depreciação até a 1.0.
- **Pasta recomendada: `middlewares/auth/`.**
  - `middlewares/auth/user_token.rb` é `Pedidos::Middlewares::Auth::UserToken`
    (ver [5](#5-middlewares-sob-pedidosmiddlewares)).
  - O template não cria a pasta; ela nasce com a primeira estratégia.
  - A estratégia não é um `Boto::Middleware`: não entra no `app.middleware`
    nem no `middleware` do endpoint, só no `strategy:` e no `authenticate`.

### Emitir o token no login

O endpoint de login tem `skip :auth`, e em development vários projetos rodam
no mesmo processo. Por isso o token sai do `:auth` do próprio projeto, pelo
`app`:

```ruby
app.plugin(:auth).issue_token({ sub: user.id }, expires_in: 3600)
```

- **`app.plugin(name)`** (core) devolve a instância do plugin do projeto, ou
  `nil`.
- **`issue_token`** só existe quando a estratégia é um `Jwt` ou uma subclasse
  dele; com outra estratégia, o erro é claro.
- **Sem o plugin,** `Boto::Security::Token.issue` recebe a configuração
  explícita (`secret:` ou `private_key:`, `algorithm:`).

### 2. `authorize` no endpoint

```ruby
class Pedidos::Orders::Destroy < Boto::Endpoint
  delete "/orders/:id"
  param :id, Integer
  authorize { |user| user.admin? }

  def call(id:) = Pedidos::OrderRepository.delete(id)
end
```

- O bloco recebe o `principal` e devolve verdadeiro para seguir; falso responde
  403 (`Boto::Error::Forbidden`), pelo mecanismo central de erros.
- Roda depois do `:auth` e antes do `call`.
- Num endpoint com `skip :auth`, o `authorize` é erro no boot, porque não haveria
  principal.
- **Regra que depende dos params:** o bloco pode pedir os params validados como
  keyword args, como no `call`: `authorize { |user, id:| user.owns_order?(id) }`.

### 3. Peças para o login

```ruby
# apps/pedidos/endpoints/sessions/create.rb
class Pedidos::Sessions::Create < Boto::Endpoint
  post "/sessions"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body LoginSchema
  returns TokenSchema

  def call(body:)
    user = Pedidos::UserRepository.find_by(:email, body.email)
    unauthorized unless user && Boto::Security::Password.verify(body.password, user.password_hash)

    { token: app.plugin(:auth).issue_token({ sub: user.id }, expires_in: 3600) }
  end
end
```

- **`Boto::Security::Password.hash(password)` e `.verify(password, hash)`:**
  - usam scrypt do OpenSSL, que já vem com o Ruby, sem gem nova;
  - o sal é aleatório e os custos ficam no próprio hash, num formato com
    versão (`$scrypt$v1$...`), para poder subir os custos depois;
  - a verificação compara em tempo constante e devolve `false` para um hash
    inválido, em vez de levantar erro.
- **`app.plugin(:auth).issue_token(claims, expires_in:)`:**
  - assina um JWT com o algoritmo e o segredo (ou a chave privada) do `:jwt`
    do projeto, e acrescenta `exp`, `iat` e o `iss`/`aud` configurados. O que é
    emitido no login é exatamente o que o `:auth` aceita depois;
  - vale para o `:jwt` e para uma subclasse dele (`strategy:
    Pedidos::Middlewares::Auth::UserToken`); com outra estratégia, é erro claro;
  - `Boto::Security::Token.issue(claims, expires_in:, secret:, algorithm:)`
    recebe a configuração explícita, para quem não usa o plugin.
- **`Boto::Security::Token.random(bytes = 32)`:** o token opaco para quem
  guarda sessões no banco (permite revogar no logout).
- **`unauthorized` no endpoint:** levanta o 401 padrão, como já existem
  `not_found` e afins.

### 4. Rate limit por conta: `rate_limit` no endpoint

```ruby
rate_limit limit: 5, period: 60, key: :email
```

- O endpoint declara um limite próprio, além do `:rate_limit` do projeto.
- **`key:`** pode ser:
  - um Symbol: o nome de um param ou de um campo do body já validado (`:email`);
  - um bloco: `key: ->(params) { params[:body].email.downcase }`.
- Usa o mesmo store do `:rate_limit` do projeto (memória ou Redis), com um
  prefixo por endpoint. Sem `:rate_limit` no projeto, usa um store em memória
  próprio.
- Passou do limite: 429 (`Boto::Error::TooManyRequests`) com `Retry-After`.
- Roda depois dos params validados, porque a chave vem deles. O limite por IP
  do projeto continua valendo antes.

### 5. `middlewares/` sob `Pedidos::Middlewares`

Hoje `middlewares/` é raiz do namespace, como `models/`:
`middlewares/request_id.rb` é `Pedidos::RequestId`. Passa a carregar sob
`Pedidos::Middlewares`:

```ruby
# apps/pedidos/middlewares/request_id.rb
class Pedidos::Middlewares::RequestId < Boto::Middleware
end

# apps/pedidos/config/app.rb
app.middleware [Pedidos::Middlewares::RequestId]
```

- **Só `middlewares/` muda.** `endpoints/`, `models/`, `operations/`,
  `repositories/` e `schemas/` continuam raiz, como na 0038.
- **`paths: { middlewares: "infra/http" }`** também carrega sob
  `Pedidos::Middlewares`: o namespace vem do tipo da pasta, não do nome dela.
- **O nome antigo segue até a 1.0:** `Pedidos::RequestId` resolve para
  `Pedidos::Middlewares::RequestId`, com um aviso por nome. Se outra constante
  do projeto já tem o nome antigo, ela vence e não há aviso.
- **`boto check`** avisa sobre cada uso do nome antigo no código do projeto.

## Estrutura

**`boto-rb` (core)**

- `solution/project_loader.rb` e `solution/project_layout.rb`: a pasta de
  `middlewares` entra com `namespace: Pedidos::Middlewares`, e o alias
  depreciado do nome antigo fica num `const_missing` do namespace do projeto.
- `project_context.rb`: `app.plugin(name)`.
- `endpoint/endpoint.rb`: as declarações `authorize` e `rate_limit` (só guardam
  a configuração; validam no `compile!`), e o helper `unauthorized`.
- `http/app.rb`: no `run` do endpoint, depois dos params, chama o `authorize` e
  o limitador do endpoint, quando declarados. Endpoints sem as declarações não
  mudam.

**`boto-rb-security`**

- `authentication.rb` (novo): `Boto::Authentication`, a base dos esquemas,
  com os helpers. Fica na gem dos plugins de segurança, onde o `:auth` a usa;
  o core só guarda a declaração `authenticate` do endpoint, como hoje.
- `authentication/{bearer,basic,api_key,jwt,signature}.rb`: os esquemas,
  movidos de `plugins/auth/`. Cada um separa o protocolo (extrair e validar)
  do `authenticate` com a implementação padrão de hoje, que a subclasse
  sobrescreve.
- `plugins/auth.rb`:
  - acha a estratégia em `Boto::Authentication` pelo símbolo;
  - aceita uma subclasse de um esquema;
  - aliases depreciados `Boto::Plugins::Auth::*`.
- `security/password.rb` e `security/token.rb` (novos).
- `plugins/rate_limit/endpoint_limiter.rb` (novo): o limite por endpoint, com o
  store do plugin. O core só conhece a interface; a implementação fica na gem.

## Fase do roadmap

Fase 2 (segurança de APIs), antes da Fase 3. Versão 0.29.0.

## Performance

- **No boot:** a estratégia, o `authorize` e o limitador são montados uma vez.
- **Por request, sem as declarações novas:** nada muda.
- **Com um `authenticate` do projeto:** uma chamada ao código do dev, em geral
  uma consulta. É o custo que o dev já tinha no `call`, só que feito uma vez.
- **Com `authorize` ou `rate_limit` no endpoint:** uma chamada de bloco, e um
  incremento no store (no Redis, uma ida à rede).
- **`Password`:** o scrypt é caro de propósito e é CPU, então segura o
  reactor do worker enquanto roda (os outros requests daquele processo
  esperam). Só roda no login e no cadastro. Os custos padrão ficam em ~50 ms
  por hash, o que basta contra força bruta offline. O `rate_limit` na rota de
  login evita que alguém use o hash para travar os workers. Com
  `--processes`, os outros workers seguem atendendo.

## Segurança

- **Senha:**
  - scrypt com sal aleatório de 16 bytes e custos (N=2^15, r=8, p=1) gravados
    no hash;
  - comparação em tempo constante (`Secrets.equal?`);
  - a senha nunca vai para log nem para a telemetria (o filtro de parâmetros já
    cobre `password`).
- **Token:**
  - `issue` exige `expires_in` (sem token eterno) e usa só os algoritmos
    aceitos pelo `:jwt` do projeto;
  - `none` nunca é aceito;
  - `Token.random` usa `SecureRandom`.
- **O `authenticate` do projeto devolvendo `nil` responde 401**, então um
  token de um usuário apagado não passa. Ele só roda depois que o esquema
  validou o protocolo (assinatura e validade, no caso do JWT).
- **`authorize` falso responde 403** com a mesma resposta JSON de sempre, sem
  dizer qual regra falhou.
- **Rate limit por conta:** a chave vem do valor já validado e é normalizada
  pelo bloco do dev. No store, a chave vai como digest (`Secrets.digest`), para
  o email não ficar em texto no Redis.
- **Estratégia do projeto:** o Boto não pode garantir a regra do dev, mas a
  parte perigosa fica no esquema: ler o header, validar a assinatura e a
  validade do JWT, comparar em tempo constante. O dev só recebe o dado já
  extraído e validado.

## Compatibilidade

- Minor (0.29.0), sem quebra: tudo é opcional, e as estratégias de hoje mudam
  de nome mas não de comportamento (os nomes antigos seguem como aliases).
  Os middlewares do projeto também mudam de nome, com o nome antigo valendo até
  a 1.0.
- **CHANGELOG:**
  - os esquemas em `Boto::Authentication::*`, para herdar e escrever só o
    `authenticate`; `strategy:` aceita a subclasse;
  - `authorize`, `rate_limit` e `unauthorized` no endpoint;
  - `Boto::Security::Password` e `Boto::Security::Token`;
  - Deprecated: `Boto::Plugins::Auth::Basic`, `Bearer`, `Jwt`, `ApiKey` e
    `Signature`, que viram `Boto::Authentication::*` (saem na 1.0);
  - Changed: `middlewares/` carrega sob `<Projeto>::Middlewares`;
    Deprecated: o nome sem `Middlewares` (sai na 1.0). Migrar: trocar o nome
    da classe e as referências no `config/app.rb` e nos endpoints.

## Testes planejados

- **Esquemas:**
  - subclasse de cada esquema recebe o dado certo (token, usuário e senha,
    chave, claims verificadas, corpo assinado) e o retorno vira o `principal`;
  - `nil` responde 401; o `authenticate` não roda quando o protocolo falhou
    (header ausente, JWT expirado ou com assinatura errada);
  - sem sobrescrever, as opções de hoje (`tokens:`...) continuam obrigatórias;
    ao sobrescrever, deixam de ser;
  - opções próprias no `configure` com `super`; opção desconhecida e classe
    que não herda de um esquema são erro no boot;
  - esquema novo herdando de `Boto::Authentication` direto, com os helpers;
  - também no `authenticate` do endpoint;
  - as estratégias embutidas passam nos testes de hoje sem mudança;
  - `strategy: :foo` acha `Boto::Authentication::Foo` definida fora da gem;
  - o nome antigo `Boto::Plugins::Auth::Jwt` funciona e avisa uma vez.
- **`authorize`:**
  - verdadeiro segue, falso responde 403;
  - com params (`id:`);
  - com `skip :auth` é erro no boot;
  - não roda sem principal.
- **`Password`:**
  - verifica a senha certa e recusa a errada;
  - hash inválido devolve `false`;
  - dois hashes da mesma senha são diferentes;
  - o formato traz versão e custos.
- **`Token`:**
  - `issue_token` emite um token que o mesmo `:auth` aceita;
  - expira;
  - sem `:jwt`, erro claro;
  - `random` tem o tamanho certo.
- **`rate_limit` no endpoint:**
  - por `key: :email` e por bloco;
  - 429 com `Retry-After`;
  - o limite de um endpoint não conta no de outro;
  - com o store Redis (nos testes da `boto-rb-redis`).
- **`middlewares/`:**
  - `middlewares/request_id.rb` é `Pedidos::Middlewares::RequestId`, também
    com `paths: { middlewares: }`;
  - `Pedidos::RequestId` funciona e avisa uma vez;
  - uma constante do projeto com o nome antigo vence, sem aviso;
  - o reload e o isolamento seguem valendo;
  - o `boto check` aponta o nome antigo.
- **E2E:** cadastro, login, chamada autenticada, `authorize` negando, e
  bloqueio por excesso de tentativas no login.

## Fora desta proposta

- Refresh token (depois).
- Mais de uma estratégia por endpoint (depois da 1.0).
- JWKS (validar tokens de provedores como Auth0 e Keycloak): proposta própria.
- `boto generate auth` (gerar login, estratégia e testes no projeto): depois que
  as peças estiverem estáveis.
- OAuth2/OIDC e sessões com cookie (template `web`, Fase 3).

## Alternativas descartadas

- **Login pronto no plugin (`plugin.use :auth, login: true`):** decide pelo dev
  onde fica o usuário e qual a resposta; é a mágica que a ideia evita.
- **`bcrypt` ou `argon2` como dependência:** o scrypt do OpenSSL tem a mesma
  segurança para este uso e não traz gem nativa nova.
- **Manter as estratégias em `Boto::Plugins::Auth::*`:** a base e as
  estratégias ficariam em lugares diferentes, e uma gem de terceiro teria de
  escrever dentro do namespace do plugin. Em `Boto::Authentication::*`, o
  símbolo é o atalho do nome.
- **Herdar sempre da base (`< Boto::Authentication` com `authenticate(env)`):**
  cada estratégia do projeto reescreveria a leitura do header, a validação do
  JWT e a comparação de segredos, justamente o que é fácil de errar. Herdando
  do esquema, o dev só escreve a regra.
- **`resolve:` no `plugin.use`:** um bloco a mais para o que o `authenticate`
  da subclasse já faz, e sem lugar para opções nem testes próprios.
- **Contrato solto (qualquer objeto com `authenticate`):** sem helpers nem
  validação de opções no boot.
- **`current_user` no endpoint:** o nome supõe que o principal é um usuário; um
  webhook ou uma API key não são. O `principal` devolvido pelo `authenticate`
  do esquema cobre os três.
- **Rate limit por conta como plugin:** o plugin roda antes dos params, então a
  chave teria de ler o corpo cru; no endpoint, ela vem já validada.
