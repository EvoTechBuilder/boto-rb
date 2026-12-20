---
title: Autenticação
parent: Guia
lang: pt-BR
permalink: /guide/authentication/
nav_order: 12
---

# Autenticação

O `:auth` não faz o login por você: ele entrega as peças, e o código de quem é
o usuário, onde ele fica e o que ele pode fazer continua no projeto.

**Estratégia do projeto.** Cada esquema é uma classe em `Boto::Authentication`
(`Bearer`, `Basic`, `ApiKey`, `Jwt` e `Signature`). O esquema lê o header,
valida o formato e a assinatura e compara em tempo constante. O projeto herda
do esquema e escreve só a regra, em `authenticate`, que já recebe o dado
extraído. O retorno vira o `principal` do endpoint, e `nil` responde `401`.

```ruby
class Pedidos::Middlewares::Auth::UserToken < Boto::Authentication::Jwt
  # O Jwt já conferiu assinatura, exp, iss e aud.
  def authenticate(claims)
    Pedidos::UserRepository.find(claims["sub"])   # usuário apagado: nil, 401
  end
end
```
{: data-file="apps/pedidos/src/middlewares/auth/user_token.rb" }

```ruby
plugin.use :auth, strategy: Pedidos::Middlewares::Auth::UserToken,
                  algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```
{: data-file="apps/pedidos/config/plugins.rb" }

O segredo do `:jwt` tem um tamanho mínimo: 32 bytes para `HS256`, 48 para `HS384` e 64 para `HS512`, e o boot recusa um menor. Informe também `issuer:` e `audience:`: sem `audience:`, um token emitido para outro serviço, assinado com a mesma chave, passa, e o `boto check` avisa quando algum dos dois falta.

Um segredo dado como lambda (`secret:`, `public_key:`, `tokens:`, `credentials:`, `keys:`) é lido uma vez, quando o app sobe: uma variável que falta para o boot com `plugin :auth failed to start`. Os comandos que só leem o contrato da API (`boto openapi`, `boto client`, `boto check`) não sobem os plugins, então rodam sem o segredo. Um valor dado direto, sem lambda, é conferido quando o plugin é configurado.

| Esquema | `authenticate` recebe | Sem sobrescrever |
|---|---|---|
| `Bearer` | o token | confere contra `tokens:` |
| `Basic` | `username, password` | confere contra `credentials:` |
| `ApiKey` | a chave do `header:` | confere contra `keys:` |
| `Jwt` | as claims verificadas | devolve as claims |
| `Signature` | o corpo assinado | devolve o principal padrão |

- `strategy: :jwt` é o atalho de `Boto::Authentication::Jwt`. Uma subclasse
  entra pelo nome da classe, também no `authenticate` do endpoint.
- Ao sobrescrever `authenticate`, `tokens:`, `credentials:` e `keys:` deixam de
  ser obrigatórios. Opções próprias vão no `configure` privado, chamando
  `super` com as do esquema.
- A pasta recomendada é `src/middlewares/auth/`. A estratégia não é um
  `Boto::Middleware`: não entra no `app.middleware`, só no `strategy:` e no
  `authenticate`.
- Os nomes antigos (`Boto::Plugins::Auth::Jwt` e os outros) saíram na 1.0.

**Duas autenticações num projeto.** Quando alguns endpoints recebem outro
tipo de cliente (parceiros com chave, administradores com JWT), declare a
estratégia extra com nome em `strategies:` do `:auth`, onde o env do projeto
existe, e use-a no endpoint com `authenticate`:

```ruby
plugin.use :auth, strategy: Scheduling::Middlewares::Auth::PartnerKey,
                  strategies: {
                    admin: { strategy: :jwt, algorithms: %w[HS256],
                             secret: -> { plugin.env.fetch("ADMIN_JWT_SECRET") } }
                  }
```
{: data-file="apps/scheduling/config/plugins.rb" }

```ruby
class Scheduling::Admin::Partners::Index < Boto::Endpoint
  get "/admin/partners"
  authenticate :admin

  def call = Scheduling::PartnerRepository.all
end
```
{: data-file="apps/scheduling/src/endpoints/admin/partners/index.rb" }

- As opções ficam no `config/plugins.rb`: `authenticate :admin, header: "X"`
  para o boot, assim como um nome que não existe. Um nome igual ao de um
  esquema embutido (`:basic`, `:bearer`, `:api_key`, `:jwt`, `:signature`) é
  recusado, porque o endpoint ficaria ambíguo.
- Cada estratégia com nome é montada uma vez e lê os segredos quando o
  `:auth` sobe, como a principal. O `config/environments/<env>/plugins.rb`
  muda a estratégia como qualquer outra opção.
- O login assina com ela: `app.plugin(:auth).issue_token(claims, expires_in: 3600, strategy: :admin)`.
- O OpenAPI a documenta como um esquema de segurança com o nome dela (`admin`).

O [exemplo clinic-api](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/clinic-api) usa as duas: os parceiros mandam um `X-API-Key`, e as rotas de administração recebem o JWT `admin`.

**Autorização.** `authorize` roda depois do `:auth`, com o principal e os
params que o bloco pedir:

```ruby
class Pedidos::Orders::Destroy < Boto::Endpoint
  delete "/orders/:id"
  param :id, Integer
  authorize { |user, id:| user.admin? || user.owns_order?(id) }   # falso: 403

  def call(id:) = Pedidos::OrderRepository.delete(id)
end
```

Um `authorize` com `skip :auth`, sem `:auth` no projeto ou pedindo um param que
não existe faz o boot falhar.

**Login.** As partes fáceis de errar vêm prontas:

```ruby
class Pedidos::Sessions::Create < Boto::Endpoint
  post "/sessions"
  skip :auth
  rate_limit limit: 5, period: 60, key: :email
  body Pedidos::LoginSchema

  def call(body:)
    user = Pedidos::UserRepository.find_by(:email, body.email)
    unauthorized unless user && Boto::Security::Password.verify(body.password, user.password_hash)

    { token: app.plugin(:auth).issue_token({ sub: user.id }, expires_in: 3600) }
  end
end
```
{: data-file="apps/pedidos/src/endpoints/sessions/create.rb" }

- `Boto::Security::Password.hash(senha)` e `.verify(senha, hash)`: scrypt do
  OpenSSL, com sal aleatório e os custos gravados no hash. `verify` compara em
  tempo constante e devolve `false` para um hash inválido. O hash custa ~50 ms
  de CPU, então use `rate_limit` na rota de login.
- `app.plugin(:auth).issue_token(claims, expires_in:)` assina com o mesmo `:jwt`
  que verifica os requests, e acrescenta `iat`, `exp`, `iss` e `aud`. Com outra
  estratégia, ou com um `:jwt` que só tem `public_key:`, é erro.
  `Boto::Security::Token.issue(claims, expires_in:, algorithm:, secret:)` (ou
  `private_key:`) serve sem o plugin.
- `Boto::Security::Token.random` gera um token opaco, para quem guarda sessões
  no banco.
- `rate_limit` do endpoint usa o store do `:rate_limit` do projeto (memória ou
  Redis), conta antes do `authorize` e grava a chave como digest, sem o email
  em texto. O limite por IP do projeto continua valendo antes.

Para login com um provedor (Google, Microsoft Entra ID, Keycloak) e tokens bearer de um provedor OpenID Connect, veja [OpenID Connect e OAuth 2.0]({{ '/guide/oidc/' | relative_url }}).
