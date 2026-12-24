---
title: Plugins e opções
parent: Referência
lang: pt-BR
permalink: /reference/plugins/
nav_order: 2
---

# Plugins e opções

Os plugins ligados no projeto, em `config/plugins.rb`, com a gem que os traz, o escopo e todas as opções que o código aceita. Um plugin de escopo **global** roda antes do roteamento, então vale também para `404`, `405` e preflight. Um de escopo **endpoint** roda depois do roteamento e pode ser pulado com `skip` no endpoint. Opções marcadas como "uso interno" existem para testes e não precisam ser usadas no projeto.

Opções inválidas falham no boot, com a mensagem do plugin.

## `:health`

**Gem:** `boto-rb` (núcleo). **Escopo:** global.

Serve `GET /health/live` e `GET /health/ready` (e `HEAD`), sem credencial. O `ready` roda os checks do projeto e os dos plugins, e responde `503` durante o shutdown.

```ruby
plugin.use :health
plugin.use :health, timeout: 2, checks: { cache: -> { Cache.ping } }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `checks:` | `{}` | Hash de nome => objeto que responde a `call`, rodado no `/health/ready`. Um check do projeto com o mesmo nome de um check de plugin vence. |
| `timeout:` | `1` | Limite, em segundos, para os checks do `/health/ready`. Precisa ser positivo. Um check ainda rodando no limite é parado e conta como `fail`. |
| `cache:` | `1` | Segundos em que o resultado do `/health/ready` é reaproveitado, para que sondagens frequentes não rodem os checks a cada vez. `0` desliga o cache. Zero ou um número positivo. |
| `error_output:` | `$stderr` | Onde saem as mensagens de check que falhou ou levantou exceção (uso interno). |

## `:openapi`

**Gem:** `boto-rb` (núcleo). **Escopo:** global.

Serve o documento OpenAPI em qualquer ambiente. Sem o plugin, `/openapi.json` só existe em `development`.

```ruby
plugin.use :openapi, title: "Pedidos API", description: "Pedidos e pagamentos da Loja.", version: "1.4.0"
plugin.use :openapi, auth: false
```

| Opção | Padrão | Descrição |
|---|---|---|
| `path:` | `"/openapi.json"` | Caminho do documento. Começa com `/` e não conflita com um endpoint `GET` no mesmo caminho. |
| `version:` | `"0.0.0"` | Valor de `info.version`. Uma String. |
| `auth:` | `true` | `true` protege o documento com o `:auth` do projeto. `false` deixa público. Precisa ser booleano. |
| `title:` | namespace do projeto | Título do documento. Texto não vazio, ou `nil`. |
| `description:` | `nil` | Descrição do documento. Texto, ou `nil`. |

## `:swagger_ui`

**Gem:** `boto-rb-swaggerui`. **Escopo:** global. Precisa do `:openapi` no projeto, porque a página carrega o documento que ele serve.

Serve o [Swagger UI](https://swagger.io/tools/swagger-ui/) com os arquivos embutidos na gem, sem CDN. Com `:auth` protegendo o documento, a estratégia precisa ser `:basic`, porque o navegador envia login e senha.

```ruby
plugin.use :openapi
plugin.use :swagger_ui
plugin.use :swagger_ui, path: "/api-docs"
```

| Opção | Padrão | Descrição |
|---|---|---|
| `path:` | `"/docs"` | Caminho da página. Começa com `/` e não termina com `/`. |

## `:scalar`

**Gem:** `boto-rb-scalar`. **Escopo:** global. Precisa do `:openapi`, e convive com o `:swagger_ui` em outro caminho.

Serve o [Scalar](https://github.com/scalar/scalar) com os arquivos embutidos na gem, sem telemetria, proxy ou IA da Scalar. Com `:auth` protegendo o documento, a estratégia precisa ser `:basic`, pelo mesmo motivo do `:swagger_ui`.

```ruby
plugin.use :openapi
plugin.use :scalar
```

| Opção | Padrão | Descrição |
|---|---|---|
| `path:` | `"/scalar"` | Caminho da página. Começa com `/` e não termina com `/`. Não pode coincidir com outro plugin de documentação. |

## `:auth`

**Gem:** `boto-rb-security`. **Escopo:** endpoint. Roda depois do roteamento e aceita `skip :auth` no endpoint. Um `authenticate` no endpoint entra na posição deste plugin.

Autentica cada requisição com uma estratégia e guarda o `principal` no env. Sem principal, responde `401`. A estratégia é escolhida em `strategy:`: `:basic`, `:bearer`, `:api_key`, `:jwt`, `:oidc` e `:signature`, ou uma subclasse de `Boto::Authentication` do próprio projeto, que sobrescreve `authenticate`.

```ruby
plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
plugin.use :auth, strategy: :basic, credentials: -> { { "admin" => plugin.env.fetch("ADMIN_PASSWORD") } }
plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `strategy:` | obrigatório | `:basic`, `:bearer`, `:api_key`, `:jwt`, `:oidc`, `:signature` ou uma subclasse de `Boto::Authentication`. |
| `strategies:` | `{}` | Estratégias com nome, `{ admin: { strategy: :jwt, ... } }`, usadas por um endpoint com `authenticate :admin`. Um nome de esquema embutido é recusado. |

As demais opções são repassadas à estratégia. Segredos aceitam um valor ou um callable, lido no boot.

### Estratégia `:basic`

| Opção | Padrão | Descrição |
|---|---|---|
| `credentials:` | obrigatório, a não ser que a subclasse sobrescreva `authenticate` | Hash `usuário => senha`, ou callable que devolve um, não vazio. |
| `realm:` | `"Boto"` | Realm do header `WWW-Authenticate`. |
| `max_failures:` | `10` | Senhas erradas que um cliente pode mandar num minuto. Passado o limite, o cliente recebe `429` com `Retry-After` até o minuto acabar, antes de o `authenticate` rodar (protege uma conferência cara, como `Boto::Security::Password.verify`). O cliente é o IP, ou o salto do `X-Forwarded-For` atrás de uma rede privada; a contagem fica em cada processo. `false` desliga. |

Uma subclasse que sobrescreve `configure` mantém o limite chamando `@throttle = build_throttle(max_failures)`.

### Estratégia `:bearer`

| Opção | Padrão | Descrição |
|---|---|---|
| `tokens:` | obrigatório, a não ser que a subclasse sobrescreva `authenticate` | Array não vazio de Strings, ou callable que devolve um. |
| `realm:` | `"Boto"` | Realm do header `WWW-Authenticate`. |

### Estratégia `:api_key`

| Opção | Padrão | Descrição |
|---|---|---|
| `keys:` | obrigatório, a não ser que a subclasse sobrescreva `authenticate` | Hash `key_id => chave`, não vazio, ou callable que devolve um. |
| `header:` | `"X-API-Key"` | Header que traz a chave. Texto não vazio. |

### Estratégia `:jwt`

Valida assinatura, `exp`, e `iss` e `aud` quando informados. O algoritmo `none` é recusado. Com `secret:`, o projeto também emite tokens com `app.plugin(:auth).issue_token` (`strategy: :nome` assina com um `:jwt` nomeado).

| Opção | Padrão | Descrição |
|---|---|---|
| `algorithms:` | obrigatório | Array não vazio de Strings, por exemplo `%w[HS256]`. |
| `secret:` | — | Segredo HMAC. Use `secret:` ou `public_key:`, exatamente um. Com pelo menos 32 bytes para `HS256`, 48 para `HS384` e 64 para `HS512`: o HMAC mais forte em `algorithms:` define o tamanho, e o boot recusa um segredo menor. |
| `public_key:` | — | Chave pública para verificar. Não emite token. |
| `issuer:` | `nil` | Se informado, o token precisa ter este `iss`. Recomendado: sem ele, o `boto check` avisa e a claim `iss` não é conferida. |
| `audience:` | `nil` | Se informado, o token precisa ter este `aud`. Recomendado: sem ele, o `boto check` avisa e a claim `aud` não é conferida. |
| `leeway:` | `0` | Tolerância, em segundos, na validade do token. Inteiro maior ou igual a zero. |
| `realm:` | `"Boto"` | Realm do header `WWW-Authenticate`. |

### Estratégia `:signature`

Para webhooks: confere a assinatura HMAC do corpo cru da requisição. Pode responder `413` quando o corpo lido passa do limite.

| Opção | Padrão | Descrição |
|---|---|---|
| `secret:` | obrigatório | Segredo HMAC, String não vazia. |
| `header:` | `"X-Signature"` | Header com a assinatura. |
| `algorithm:` | `"sha256"` | `"sha256"` ou `"sha512"`. |
| `prefix:` | `nil` | Prefixo que o header traz antes do hash, por exemplo `"sha256="`. É removido antes da comparação. |
| `timestamp_header:` | `"X-Timestamp"` | Header com o timestamp, usado quando `tolerance:` está definido. |
| `tolerance:` | `nil` | Diferença máxima, em segundos, entre o timestamp e agora. `nil` não checa o timestamp. Inteiro positivo. |
| `clock:` | `-> { Time.now.to_i }` | Relógio, em segundos (uso interno). |

### Estratégia `:oidc`

**Gem:** `boto-rb-oidc`. Lê o login de um navegador e os access tokens bearer de um provedor OpenID Connect, de uma fonte ou das duas. `login_path:` lê a sessão que o plugin [`:oidc`]({{ '/reference/plugins/' | relative_url }}#oidc) assina. `issuer:` ou `issuer_template:` confere a assinatura do token bearer com as chaves do provedor, lidas no start do JWKS. A estratégia só verifica: `issue` levanta erro, porque quem emite os tokens é o provedor.

Sem sessão e sem token bearer, um navegador (`Accept: text/html`) é redirecionado para `login_path:`, com a página em `return_to`; os outros clientes recebem `401`, com `X-Boto-Login` levando a rota de login. O challenge `Bearer` só vai quando os tokens bearer também são aceitos. O login em si está no [guia de OpenID Connect]({{ '/guide/oidc/' | relative_url }}).

```ruby
plugin.use :auth, strategy: :oidc, issuer: "https://login.corp.example", audience: "pedidos-api"
plugin.use :auth, strategy: :oidc, login_path: "/login/corp"
```

| Opção | Padrão | Descrição |
|---|---|---|
| `issuer:` | `nil` | Emissor dos tokens. Liga os tokens bearer. Não combina com `issuer_template:`. |
| `issuer_template:` | `nil` | Emissor com `{tenantid}` uma vez, para provedores multi-tenant. Precisa de `jwks_uri:` e de uma URL em `discovery:`. |
| `tenants:` | `nil` | Só com `issuer_template:`: `:any` ou uma lista não vazia de ids de tenant. `nil` aceita qualquer tenant. |
| `audience:` | obrigatória com `issuer:` ou `issuer_template:` | String ou lista de Strings: o identificador desta API, conferido em `aud`. |
| `login_path:` | `nil` | Caminho deste site com a rota de login (`"/login/corp"`), uma rota GET de um endpoint com `skip :auth`. Liga a sessão, e precisa do plugin `:oidc` declarado antes do `:auth`. |
| `discovery:` | `nil` | URL de discovery (https). `nil` usa `/.well-known/openid-configuration` do emissor. `false` pula o discovery e precisa de `jwks_uri:`. |
| `jwks_uri:` | `nil` | URL das chaves (https), usada no lugar da que o discovery anuncia. |
| `algorithms:` | `%w[RS256]` | Lista não vazia de algoritmos assimétricos (RS, PS, ES ou EdDSA). `none` e HS* são recusados. |
| `leeway:` | `30` | Tolerância de relógio, em segundos, no token. Inteiro maior ou igual a zero. |
| `require_claims:` | `{}` | Claims que o token precisa ter: nome => valor, ou uma lista de valores aceitos. |
| `scopes:` | `[]` | Scopes que o token precisa conceder, em `scope` ou `scp`. |
| `realm:` | `"Boto"` | Realm do header `WWW-Authenticate`. |
| `jwks_refresh_interval:` | `60` | Segundos entre as renovações das chaves, para um token cujo `kid` é desconhecido. |
| `timeout:` | `5` | Segundos por chamada HTTP ao provedor. |
| `allow_http:` | `nil` | `true` aceita URLs `http`. `nil` aceita só `https`, em qualquer ambiente (ao contrário do plugin `:oidc`). |
| `http:` | — | Cliente HTTP usado pelo discovery e pelas chaves (uso interno). |

## `:cors`

**Gem:** `boto-rb-security`. **Escopo:** global. Responde o preflight antes do `:auth`, em qualquer ordem de linhas.

```ruby
plugin.use :cors, origins: %w[https://painel.loja.com]
plugin.use :cors, origins: "*", max_age: 600
```

| Opção | Padrão | Descrição |
|---|---|---|
| `origins:` | `[]` | Array de origens, ou `"*"`. `"*"` não pode combinar com `credentials: true`. |
| `methods:` | `GET HEAD POST PUT PATCH DELETE QUERY` | Métodos permitidos no preflight. |
| `headers:` | `content-type authorization` | Headers permitidos no preflight. |
| `expose:` | `[]` | Headers que o navegador pode ler na resposta. |
| `credentials:` | `false` | Permite envio de cookies e credenciais. |
| `max_age:` | `nil` | Segundos que o navegador guarda o preflight. Inteiro maior ou igual a zero. |

## `:hosts`

**Gem:** `boto-rb-security`. **Escopo:** global. Recomenda-se declarar o `:health` antes do `:hosts`, porque o probe do Kubernetes chama pelo IP.

Recusa, com `403`, toda requisição cujo header `Host` não esteja na lista. Protege contra DNS rebinding.

```ruby
plugin.use :hosts, allow: %w[api.loja.com .loja.com]
```

| Opção | Padrão | Descrição |
|---|---|---|
| `allow:` | `[]` | Array de Strings com os hosts aceitos. Uma entrada que começa com `.` aceita o domínio e os subdomínios. Obrigatório fora de `development`. Em `development`, `localhost`, `127.0.0.1` e `::1` entram sempre. |

## `:rate_limit`

**Gem:** `boto-rb-security`. **Escopo:** endpoint. Responde `429` quando a chave passa do limite, com os headers `ratelimit-*`.

Janela fixa por chave, em memória por padrão. Cada período tem as suas janelas: um `limit: 5, period: 3600` num login conta à parte de um `period: 60` global, mesmo no mesmo processo. Com um `store:` compartilhado, como o do `boto-rb-redis`, a contagem vale entre processos.

```ruby
plugin.use :rate_limit, limit: 300, period: 60
plugin.use :rate_limit, limit: 100, period: 60, key: ->(env) { env["boto.principal"]&.id || "anon" }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `limit:` | obrigatório | Requisições permitidas em cada janela. Inteiro positivo. |
| `period:` | obrigatório | Tamanho da janela, em segundos. Inteiro positivo. |
| `key:` | `nil` | Callable que recebe o env e devolve a chave. `nil` usa o IP do cliente. |
| `trusted_proxies:` | `nil` | IPs ou redes CIDR de proxies confiáveis, só para este plugin. O `X-Forwarded-For` só conta quando o peer direto é um deles. `nil` usa a regra do projeto, `app.trusted_proxies`, que por padrão são as redes privadas (veja [config/app.rb]({{ '/reference/configuration/' | relative_url }})). |
| `store:` | `nil` | Objeto que responde a `increment(key, period)`. `nil` usa o store em memória. |
| `max_keys:` | `100_000` | Número máximo de chaves no store em memória, somando todos os períodos. Não combina com `store:`. |
| `clock:` | monotônico | Relógio do store em memória (uso interno). |

## `:database`

**Gem:** `boto-rb-data`. Não tem `call`: só ciclo de vida (conecta no start, fecha no stop), então não entra na pilha de requisições. Em `/health/ready`, roda um teste de conexão.

Lê `config/database.yml` do projeto, sem opções. Sem esse arquivo, o plugin não sobe; a conexão (URL, host, credenciais, SSL) fica só no arquivo, descrito no [guia de banco]({{ '/guide/database/' | relative_url }}). Com a opção `pool:`, o valor passado vence o do arquivo.

```ruby
plugin.use :database
plugin.use :database, pool: 10
```

| Opção | Padrão | Descrição |
|---|---|---|
| `pool:` | `nil`: o do `config/database.yml`, ou `5` | Conexões do pool. Inteiro positivo. |

## `:pubsub`

**Gem:** `boto-rb` (núcleo). Não tem `call`: é o store dos [server-sent events]({{ '/guide/real-time/' | relative_url }}). Entra no `/health/ready` como check `pubsub`.

```ruby
plugin.use :pubsub
plugin.use :pubsub, on_publish_error: :log
```

| Opção | Padrão | Descrição |
|---|---|---|
| `store:` | `Boto::PubSub::MemoryStore.new` | Store do canal. Em memória, vale para a solution inteira num processo. Com vários processos, use um store compartilhado, como o `Boto::Redis::PubSubStore` do `boto-rb-redis`. |
| `on_publish_error:` | `:raise` | O que fazer quando o `publish` falha: `:raise` levanta o erro, `:log` só registra. Outro valor é recusado. |
| `error_output:` | `$stderr` | Onde sai o log do `:log` (uso interno). |

## `:jobs`

**Gem:** `boto-rb-jobs`. Não tem `call`: roda os [jobs]({{ '/guide/jobs/' | relative_url }}) do projeto junto com a API. Precisa do `config/database.yml`; sem ele, o boot para.

```ruby
plugin.use :jobs, queues: { default: 5, batch: 1 }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `queues:` | `{ default: 5 }` | As filas do projeto e quantos jobs de cada uma rodam ao mesmo tempo em cada processo. |
| `processes:` | `1` | Processos de jobs fora de development. `0` roda os jobs dentro dos processos web. |
| `schedule:` | `true` | `false` desliga os horários fixos (`schedule`) dos jobs. |
| `panel_actions:` | ligado em development | Se o painel pode repetir ou apagar um job que falhou. |

## `:storage`

**Gem:** `boto-rb-storage`. **Escopo:** global. Liga sozinho quando o projeto tem `config/storage.yml`: não há `plugin.use :storage` para escrever, e as opções ficam no arquivo. Liga o projeto aos seus serviços nomeados (arquivos, mirrors, S3 e R2), monta-os no start e serve as URLs assinadas dos serviços que não têm URL própria. O health check `storage`, em `/health/ready`, pergunta a cada serviço em uso. Os serviços, o `app.storage` e os helpers estão no [guia de upload de arquivos]({{ '/guide/uploads/' | relative_url }}).

```yaml
# apps/catalogo/config/storage.yml
local:
  service: Disk
  root: storage
```
{: data-file="apps/catalogo/config/storage.yml" }

| Chave | Serviços | Padrão | Descrição |
|---|---|---|---|
| `service` | todos | obrigatória | `Disk`, `Memory`, `Mirror`, `S3`, `R2` (ou um nome que outra gem registra). |
| `root` | `Disk` | obrigatória | Pasta, relativa ao projeto ou absoluta. |
| `path` | `Disk` | `/_boto/storage` | Onde o projeto serve as URLs assinadas. |
| `bucket` | `S3`, `R2` | obrigatória | Nome do bucket. |
| `region` | `S3` | obrigatória | Região (o `R2` é sempre `auto`). |
| `account_id` | `R2` | obrigatória | Monta o endpoint `https://<account_id>.r2.cloudflarestorage.com`. |
| `endpoint` | `S3` | sem | URL de outro serviço compatível com S3 (MinIO, Spaces, B2). |
| `access_key_id`, `secret_access_key` | `S3`, `R2` | sem | Obrigatórias no `R2`; no `S3`, sem elas vale a cadeia padrão do SDK. |
| `primary`, `mirrors` | `Mirror` | obrigatórias | Nomes de outros serviços do arquivo (um `Mirror` não pode conter outro). |
| `prefix` | todos menos `Mirror` | sem | Prefixo de todas as chaves, para um bucket servir vários projetos. |
| `url_expires_in` | todos menos `Mirror` | `300` | Validade padrão das URLs assinadas, em segundos. |

O arquivo é lido com ERB, como o `database.yml`: `env`, as `credentials` do
projeto e o `env_name`. Só os serviços que o ambiente usa precisam das variáveis
e das credentials. Uma chave desconhecida ou faltando para o boot com o arquivo,
o serviço e a chave.

## `:telemetry`

**Gem:** `boto-rb-telemetry`. **Escopo:** global. De preferência logo depois do `:health`.

O agente de monitoramento: conta requisições por rota e status, operations, erros agrupados, traces amostrados, N+1 e runtime. Envia os lotes ao management UI (`BOTO_MONITOR_URL`, com `BOTO_MONITOR_TOKEN`), ou ao management UI do mesmo processo em `development`. Sem destino e sem `log:`, as requisições passam direto.

```ruby
plugin.use :health
plugin.use :telemetry
plugin.use :telemetry, sample: 0.1, slow: 1, filter: %w[cpf], browser: { sample: 0.1 }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `filter:` | `[]` | Nomes de parâmetro a mascarar na query, no log e no trace. Somam-se aos padrões (password, secret, token, authorization, api_key, cookie, session). Corpo e headers nunca entram. |
| `log:` | `true` | Escreve uma linha JSON por requisição na saída `output:`. Precisa ser booleano. |
| `sample:` | `0.05` | Fração, entre 0 e 1, dos traces sorteados. Erros e requisições lentas são guardados mesmo sem sorteio. |
| `slow:` | `0.5` | Segundos a partir dos quais uma requisição é considerada lenta. Número positivo. |
| `http:` | `true` | Cria spans para chamadas de saída feitas por `Net::HTTP` e `Async::HTTP`. Precisa ser booleano. |
| `propagate:` | `:all` | Para quais destinos enviar o `traceparent`: `:all`, `:none` ou um Array de hosts. |
| `n_plus_one:` | `5` | Quantas vezes a mesma consulta normalizada, num request, dispara o alerta de N+1. Inteiro maior ou igual a 2, ou `false` para desligar. |
| `browser:` | `nil` | Liga o lado do navegador (`POST <base>_boto/rum`). Hash com `sample:` (`1.0` em `development`, `0.1` fora dele), `trace_sample:` (`0.01`) e `routes:` (`200`, inteiro positivo). Nil ou `false` desliga. |
| `output:` | `$stdout` | Onde sai o log JSON (uso interno). |
| `transport:` | `nil` | Transporte do lote, usado nos testes (uso interno). |

## `:gateway`

**Gem:** `boto-rb-gateway`. **Escopo:** global. Um projeto `gateway` monta os serviços das refs dele, sob os prefixos, em `development`. Em `production` não monta nada: quem roteia é o ingress, e cada serviço é um deploy próprio. O painel e o monitor ficam no management UI (veja {{ '/guide/running/' | relative_url }}).

```ruby
plugin.use :health
plugin.use :gateway, prefixes: { "users" => "/contas" }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `prefixes:` | `{}` | Hash `serviço => prefixo`, com o prefixo com que cada serviço aparece no gateway. Sem entrada, vale o nome do projeto. Só se aplica em `development`. |

`GET /` responde `{"status":"up"}`, e acrescenta `panel` com o endereço do management UI quando a execução define `BOTO_MANAGEMENT_URL`. As opções `retention:`, `panel:` e `public_ingest:` foram para o management UI (`BOTO_MONITOR_RETENTION`, `BOTO_MONITOR_PUBLIC_INGEST`); passá-las ao `:gateway` falha no boot.

## `:sessions`

**Gem:** `boto-rb-security`. **Escopo:** global. Guarda um Hash de sessão num cookie assinado e criptografado com AES-256-GCM. O app lê e escreve com `request.session`, nos endpoints e nas views. A chave vem de `BOTO_SECRET_KEY` fora de `development` (veja [Variáveis de ambiente]({{ '/reference/environment/' | relative_url }})).

```ruby
plugin.use :sessions
plugin.use :sessions, same_site: :strict, expire_after: 8 * 60 * 60
plugin.use :sessions, expire_after: 2 * 3600, max_age: 12 * 3600
```

O cookie é `HttpOnly` e `Path=/`, e leva os atributos `SameSite` e `Secure`. Uma requisição com a sessão vazia expira o cookie. Projetos que compartilham o host ganham nomes de cookie diferentes, porque o nome padrão vem da pasta do projeto (`apps/painel` ganha `_painel_session`).

| Opção | Padrão | Descrição |
|---|---|---|
| `key:` | `_<pasta>_session`, ou `_boto_session` sem pasta de projeto | Nome do cookie. Precisa ser um nome de cookie válido. |
| `expire_after:` | `nil` | Validade por inatividade, em segundos: uma sessão sem visita por esse tempo expira. O cookie é regravado quando passa metade do prazo, mesmo sem mudança, então quem está ativo continua logado. `nil` não põe validade por inatividade. Inteiro positivo. |
| `max_age:` | `nil` | Idade máxima, em segundos, contada a partir do momento em que a sessão foi preenchida (o login), com ou sem visitas. Uma sessão mais velha chega ao app vazia, e a resposta expira o cookie. Inteiro positivo. |
| `verify:` | `nil` | Callable `(session, issued_at)` que roda uma vez por requisição com uma sessão não vazia, antes do app. Devolver `false` limpa a sessão. `issued_at` é o instante, em segundos desde a época Unix, em que a sessão foi emitida. |
| `same_site:` | `:lax` | `:lax`, `:strict` ou `:none`. `:none` exige `secure: true`. |
| `secure:` | `true` fora de `development`, `false` em `development` | `true` ou `false`. |
| `clock:` | `Time` | Relógio da expiração do cookie. Uso interno, para os testes. |

### Validade e revogação

`max_age:` e `expire_after:` limitam a sessão pelo tempo, mas não recusam um cookie copiado antes que esse tempo acabe. Para recusá-lo depois de um logout, ou depois de bloquear um usuário, use `verify:` com uma marca no banco do projeto. Cada marca, `valid_after`, faz deixarem de valer as sessões emitidas antes dela:

```ruby
# apps/painel/config/plugins.rb
plugin.use :sessions,
           expire_after: 2 * 3600,
           max_age: 12 * 3600,
           verify: ->(session, issued_at) {
             subject = session.dig("boto.oidc", "subject")
             subject.nil? || Painel::Logins.valid_after(subject) <= issued_at
           }
```
{: data-file="apps/painel/config/plugins.rb" }

`Painel::Logins` é código do próprio projeto: o Boto não guarda sessões no servidor. Num endpoint que sai de todos os dispositivos, `Boto::Plugins::Sessions.issued_at(env)` devolve o `issued_at` da sessão da requisição (ou `nil`), então o endpoint grava o `valid_after` sem conhecer o formato do cookie.

Um cookie gravado antes desta versão não tem `issued_at`. Ele é aceito, ganha como `issued_at` o instante da primeira leitura e é regravado na mesma resposta, então com `max_age:` ganha um prazo cheio a partir daí.

## `:csrf`

**Gem:** `boto-rb-security`. **Escopo:** endpoint. Roda depois do roteamento e aceita `skip :csrf` no endpoint. Precisa de `:sessions` declarado antes dele em `config/plugins.rb`; sem ele, a requisição levanta um erro.

Bloqueia as requisições que alteram estado (`POST`, `PUT`, `PATCH` e `DELETE`) sem o token da sessão. O token fica na sessão, e cada página mostra uma cópia mascarada dele (`Boto::Plugins::Csrf.token(env)`). A requisição leva o token no header `X-CSRF-Token`, ou no campo `authenticity_token` de um formulário. Sem um token válido, responde `403` com o detalhe `invalid CSRF token`; quando a sessão não tem token nenhum (nova, expirada ou limpa), o `403` leva também `x-boto-csrf: session`, e o runtime da `boto-rb-web` recarrega a página. O formulário é lido com os mesmos limites do endpoint: um corpo urlencoded acima de 1 MiB ou multipart acima do `app.uploads max_size:` recebe `413`, e um multipart malformado recebe `400`, antes da conferência do token.

```ruby
plugin.use :csrf
plugin.use :csrf, origin_check: false
```

| Opção | Padrão | Descrição |
|---|---|---|
| `origin_check:` | `true` | Com `true`, recusa também, com `403` e o detalhe `cross-site request`, a requisição cujo `Origin` (ou `Referer`, quando não há `Origin`) é de outro site. `true` ou `false`. |

As views com ações usam a mesma pilha: o `:csrf` do projeto da view cobre as ações dela. Um webhook que não manda o token pula o plugin no próprio endpoint: `skip :csrf`.

## `:secure_headers`

**Gem:** `boto-rb-security`. **Escopo:** global. Adiciona headers de segurança a toda resposta, inclusive `404` e erros. Um header que a resposta já define é mantido.

| Header | Valor padrão |
|---|---|
| `Content-Security-Policy` | `default-src 'self'`, `script-src 'self'`, `style-src 'self'`, `img-src 'self' data:`, `font-src 'self'`, `connect-src 'self'`, `frame-ancestors 'none'`, `base-uri 'self'`, `form-action 'self'`, `object-src 'none'`. Sem `unsafe-eval` e sem script inline, como exige o runtime das views. |
| `X-Frame-Options` | `DENY` |
| `X-Content-Type-Options` | `nosniff` |
| `Referrer-Policy` | `strict-origin-when-cross-origin` |
| `Cross-Origin-Opener-Policy` | `same-origin` |
| `Strict-Transport-Security` | Só em HTTPS (`rack.url_scheme` ou `X-Forwarded-Proto`), e não em `development`. |

```ruby
plugin.use :secure_headers
plugin.use :secure_headers, csp: { "img-src" => ["'self'", "https://cdn.loja.com"] }, frame_options: false
```

| Opção | Padrão | Descrição |
|---|---|---|
| `csp:` | a política acima | Hash de diretiva => fonte ou Array não vazio de fontes. As chaves são nomes em String ou Symbol, com `_` lido como `-`. `nil` como valor remove a diretiva. `false` deixa o header de fora. |
| `hsts:` | `{ max_age: 63_072_000, include_subdomains: true, preload: false }` | `false` deixa o header de fora. Senão, um Hash com `max_age:` (Inteiro não negativo), `include_subdomains:` e `preload:` (`true` ou `false`). Outras chaves falham no boot. |
| `frame_options:` | `"DENY"` | Valor de `X-Frame-Options`. String, ou `false` para deixar de fora. |
| `referrer_policy:` | `"strict-origin-when-cross-origin"` | Valor de `Referrer-Policy`. String, ou `false` para deixar de fora. |

## `:oidc`

**Gem:** `boto-rb-oidc`. **Escopo:** nenhum no caminho da requisição. Não tem `call`: prepara cada provedor no start, e os endpoints chegam a ele pelo helper `oidc`. Precisa de `plugin.use :sessions` declarado antes. Em `/health/ready`, aparece como o check `oidc`, pronto quando todos os provedores carregaram. Um provedor que falha no boot não para o boot: o próximo login ou health check tenta de novo, no máximo a cada 30 segundos.

O login, o logout e os tokens bearer estão no [guia de OpenID Connect]({{ '/guide/oidc/' | relative_url }}). Com `keep_tokens: true`, o `oidc.sign_out` também revoga o refresh token guardado no `revocation_endpoint` do provedor (RFC 7009), quando o discovery o anuncia, antes de limpar a sessão. Uma revogação que falha é logada pela classe do erro, e o logout segue.

```ruby
plugin.use :sessions
plugin.use :oidc, providers: {
  corp: {
    issuer: "https://login.corp.example", client_id: "pedidos",
    client_secret: -> { plugin.env.fetch("CORP_SECRET") },
    redirect_uri: "https://pedidos.loja.com/login/corp/callback"
  }
}
```

| Opção | Padrão | Descrição |
|---|---|---|
| `providers:` | `{}` | Hash de nome => opções do provedor, abaixo. O nome é o `:provider` das rotas de login e do helper `oidc`. |
| `session_key:` | `"boto.oidc"` | Chave da sessão do login assinado. String não vazia. O login pendente de cada provedor espera numa chave própria, abaixo dela. |
| `return_to_default:` | `"/"` | Para onde um login vai quando não tem `return_to`. Um caminho deste site. |
| `rotate_session:` | `true` | `true` renova a sessão quando um login entra, contra session fixation. `false` é avisado no boot. Precisa ser booleano. |
| `retry_interval:` | `30` | Segundos entre as tentativas de um provedor que falhou ao carregar (uso interno). |
| `client_factory:`, `clock:`, `log:` | cliente HTTP, `Time`, `$stderr` | Fábrica dos clientes HTTP, relógio e saída dos avisos do boot (uso interno). |

### Opções do provedor (`issuer` ou `issuer_template`)

As opções de cada provedor OIDC. Um `nil` significa o padrão. Um segredo é uma String ou um lambda, lido no start. As opções marcadas como "avisado" são aceitas, mas o boot imprime uma linha para cada uma, e o `boto check` as lista com o motivo.

| Opção | Padrão | Descrição |
|---|---|---|
| `issuer:` | `nil` | Emissor; o `iss` do id_token precisa ser este valor. Obrigatório sem `issuer_template:`, e não combina com ele. |
| `issuer_template:` | `nil` | Emissor com `{tenantid}` uma vez, para provedores multi-tenant. Precisa de uma URL em `discovery:`. |
| `tenants:` | `nil` | Só com `issuer_template:`: `:any` ou uma lista não vazia de ids de tenant. `nil` é o mesmo que `:any` e é avisado. |
| `discovery:` | `nil` | URL de discovery (https). `nil` usa `/.well-known/openid-configuration` do emissor. `false` pula o discovery, e então `authorization_endpoint`, `token_endpoint` e `jwks_uri` são obrigatórios. |
| `discovery_ttl:` | `nil` | Segundos que o documento de discovery fica guardado, inteiro positivo. `nil` usa o `max-age` da resposta, entre 5 minutos e 1 dia; um inteiro vale como está. |
| `authorization_endpoint:`, `token_endpoint:`, `userinfo_endpoint:`, `jwks_uri:`, `end_session_endpoint:`, `revocation_endpoint:` | `nil` | URL (https) usada no lugar da que o discovery anuncia. |
| `client_id:` | obrigatória | Id do cliente da aplicação no provedor. |
| `client_secret:` | `nil` | Segredo do cliente. |
| `private_key:` | `nil` | Chave da autenticação de cliente `private_key_jwt`: um `OpenSSL::PKey` ou um lambda que devolve um. |
| `private_key_id:` | `nil` | `kid` enviado com a assertion `private_key_jwt`. |
| `token_auth:` | `nil` | `:client_secret_basic`, `:client_secret_post`, `:private_key_jwt` ou `:none`. `nil` usa o que o discovery anuncia. `client_secret_*` precisam de `client_secret:`; `private_key_jwt` precisa de `private_key:`. |
| `redirect_uri:` | obrigatória | URL de callback cadastrada no provedor, por exemplo `https://pedidos.loja.com/login/corp/callback`. |
| `post_logout_redirect_uri:` | `nil` | Para onde o provedor manda o navegador depois do logout. |
| `scopes:` | `%w[openid email profile]` | Scopes pedidos. `openid` é sempre pedido. |
| `response_mode:` | `:query` | `:query` ou `:form_post`. `:form_post` é avisado: o callback é um POST, e o state é a única conferência nele. |
| `pkce:` | `:s256` | `:s256`, `:plain` ou `false`. Qualquer valor que não seja `:s256` é avisado. |
| `nonce:` | `true` | Envia e confere o nonce do id_token. `false` é avisado. |
| `state_ttl:` | `600` | Segundos em que o state do login vale. Inteiro positivo. Acima de 3600 é avisado. |
| `params:` | `{}` | Parâmetros extras da requisição de autorização. Os nomes do próprio protocolo são recusados. |
| `token_params:` | `{}` | Parâmetros extras da requisição de token. Os nomes do próprio protocolo são recusados. |
| `algorithms:` | `nil` | Algoritmos do id_token: uma lista não vazia de assimétricos (RS, PS, ES ou EdDSA). `nil` usa o que o discovery anuncia. `none` e HS* são recusados. |
| `leeway:` | `30` | Segundos de tolerância de relógio no id_token. Inteiro maior ou igual a zero. Acima de 300 é avisado. |
| `max_age:` | `nil` | Inteiro não negativo, enviado como `max_age`: o provedor pede um novo login depois de tantos segundos. |
| `check_azp:` | `true` | Confere `azp` quando o id_token tem mais de um audience. `false` é avisado. |
| `require_iss_param:` | `nil` | Exige o `iss` no callback (RFC 9207). `nil` usa o que o discovery anuncia. `false` é avisado. |
| `require_claims:` | `{}` | Claims que o id_token precisa ter: nome => valor, ou uma lista de valores aceitos. |
| `claims:` | `{}` | Campos do Identity (`subject`, `email`, `email_verified`, `name`, `roles`) ligados a um nome de claim, ou a um caminho de nomes em objetos aninhados, como `%w[realm_access roles]`. |
| `userinfo:` | `false` | `true` também lê o endpoint de userinfo. |
| `keep_tokens:` | `false` | Guarda os tokens do provedor na sessão, para `oidc.refresh` e o logout. `true` é avisado. |
| `jwks_refresh_interval:` | `60` | Segundos entre as renovações das chaves, para um id_token cujo `kid` é desconhecido. |
| `timeout:` | `5` | Segundos por chamada HTTP ao provedor. |
| `max_response_size:` | `1_048_576` | Bytes aceitos em uma resposta do provedor. |
| `allow_http:` | `nil` | `true` aceita URLs `http`, e é avisado fora de `development` e `test`. `nil` aceita `http` só para `localhost`, em `development` e `test`. |

`keep_tokens: true` põe o `access_token`, o `refresh_token` e o `id_token` no cookie de sessão, que é limitado a 4096 bytes. Os tokens de um provedor grande, como um Keycloak padrão, estouram o limite. Ligue só quando precisar dos tokens, e confira o tamanho do cookie.
{: .warning }

### Provedor OAuth 2.0 (`oauth2:`)

Um provedor com a chave `oauth2:` é um login OAuth 2.0 sem OIDC: sem id_token, sem discovery e sem userinfo. As opções do topo são as mesmas do OIDC acima, com estes padrões: `scopes: []`, `pkce: :s256`, `response_mode: :query`, `token_auth: :client_secret_basic`, `params: {}`, `token_params: {}`, `state_ttl: 600`, `timeout: 5`, `max_response_size: 1_048_576`, `allow_http: nil`. Obrigatórias: `client_id:`, `redirect_uri:` e, dentro de `oauth2:`, `authorize_url:`, `token_url:` e `profile:`.

| Opção (dentro de `oauth2:`) | Padrão | Descrição |
|---|---|---|
| `authorize_url:` | obrigatória | URL de autorização (https). |
| `token_url:` | obrigatória | URL de token (https). |
| `profile:` | obrigatória | Subclasse de `Boto::OAuth2::Profile` que lê quem entrou, pela API do provedor. |
| `revocation_url:` | `nil` | URL de revogação (https), usada no logout. |
| `scope_separator:` | `" "` | Separador dos scopes na requisição de autorização. |
| `token_response:` | `:json` | `:json` ou `:form`, o formato da resposta de token. |
| `token_headers:` | `{ "Accept" => "application/json" }` | Headers da requisição de token. |

## `:oauth2_clients`

**Gem:** `boto-rb-oauth2`. **Escopo:** nenhum no caminho da requisição. Não tem `call`: monta cada cliente no start, em cada worker, então o segredo é lido ali. `oauth2_token(name)` devolve o token de um cliente, renovado antes de expirar. Com `issuer:`, precisa da gem `boto-rb-oidc`, que lê o token endpoint do discovery.

```ruby
plugin.use :oauth2_clients, clients: {
  billing: {
    token_url: "https://auth.billing.example/oauth/token", client_id: "pedidos",
    client_secret: -> { plugin.env.fetch("BILLING_SECRET") }, scopes: %w[invoices.read]
  },
  crm: { issuer: "https://login.crm.example", client_id: "pedidos", client_secret: -> { plugin.env.fetch("CRM_SECRET") } }
}
```

| Opção | Padrão | Descrição |
|---|---|---|
| `clients:` | `{}` | Hash de nome => opções do cliente, abaixo. |

Cada cliente recebe um entre `issuer:` (o token endpoint vem do discovery dele) ou `token_url:` (usada como está, sem discovery), não os dois, e estas opções:

| Opção | Padrão | Descrição |
|---|---|---|
| `client_id:` | obrigatória | Id do cliente. |
| `client_secret:` | `nil` | Segredo do cliente: uma String ou um lambda, lido no start. |
| `private_key:` | `nil` | Chave da autenticação de cliente `private_key_jwt`: um `OpenSSL::PKey` ou um lambda que devolve um. |
| `private_key_id:` | `nil` | `kid` enviado com a assertion. |
| `token_auth:` | `:client_secret_basic` | `:client_secret_basic`, `:client_secret_post`, `:private_key_jwt` ou `:none`. |
| `scopes:` | `[]` | Scopes pedidos. |
| `params:` | `{}` | Parâmetros extras da requisição de token. |
| `refresh_before:` | `60` | Segundos antes da expiração em que o token é renovado. |
| `timeout:` | `5` | Segundos por chamada HTTP ao token endpoint. |
| `max_response_size:` | `1_048_576` | Bytes aceitos na resposta de token. |
| `allow_http:` | `nil` | Como no provedor `:oidc`. |
