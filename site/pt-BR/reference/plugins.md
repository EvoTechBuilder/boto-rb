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
| `timeout:` | `1` | Limite, em segundos, para os checks do `/health/ready`. Precisa ser positivo. |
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

Autentica cada requisição com uma estratégia e guarda o `principal` no env. Sem principal, responde `401`. A estratégia é escolhida em `strategy:`: `:basic`, `:bearer`, `:api_key`, `:jwt` e `:signature`, ou uma subclasse de `Boto::Authentication` do próprio projeto, que sobrescreve `authenticate`.

```ruby
plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
plugin.use :auth, strategy: :basic, credentials: -> { { "admin" => plugin.env.fetch("ADMIN_PASSWORD") } }
plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `strategy:` | obrigatório | `:basic`, `:bearer`, `:api_key`, `:jwt`, `:signature` ou uma subclasse de `Boto::Authentication`. |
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
| `secret:` | — | Segredo HMAC. Use `secret:` ou `public_key:`, exatamente um. |
| `public_key:` | — | Chave pública para verificar. Não emite token. |
| `issuer:` | `nil` | Se informado, o token precisa ter este `iss`. |
| `audience:` | `nil` | Se informado, o token precisa ter este `aud`. |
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

Janela fixa por chave, em memória por padrão. Com um `store:` compartilhado, como o do `boto-rb-redis`, a contagem vale entre processos.

```ruby
plugin.use :rate_limit, limit: 300, period: 60
plugin.use :rate_limit, limit: 100, period: 60, key: ->(env) { env["boto.principal"]&.id || "anon" }
```

| Opção | Padrão | Descrição |
|---|---|---|
| `limit:` | obrigatório | Requisições permitidas em cada janela. Inteiro positivo. |
| `period:` | obrigatório | Tamanho da janela, em segundos. Inteiro positivo. |
| `key:` | `nil` | Callable que recebe o env e devolve a chave. `nil` usa o IP do cliente. |
| `trusted_proxies:` | `[]` | IPs ou redes CIDR de proxies confiáveis. O `X-Forwarded-For` só conta quando o peer direto é um deles. Vazio, nenhum proxy é confiável. |
| `store:` | `nil` | Objeto que responde a `increment(key, period)`. `nil` usa o store em memória. |
| `max_keys:` | `100_000` | Número máximo de chaves no store em memória. Não combina com `store:`. |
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

**Gem:** `boto-rb-security`. **Escopo:** global. Guarda um Hash de sessão num cookie assinado e criptografado com AES-256-GCM. O app lê e escreve com `request.session`, nos endpoints e nas views. A chave vem de `BOTO_SECRET_KEY` fora de `development` (veja {{ '/reference/environment/' | relative_url }}).

```ruby
plugin.use :sessions
plugin.use :sessions, same_site: :strict, expire_after: 8 * 60 * 60
```

O cookie é `HttpOnly` e `Path=/`, e leva os atributos `SameSite` e `Secure`. Uma requisição com a sessão vazia expira o cookie. Projetos que compartilham o host ganham nomes de cookie diferentes, porque o nome padrão vem da pasta do projeto (`apps/painel` ganha `_painel_session`).

| Opção | Padrão | Descrição |
|---|---|---|
| `key:` | `_<pasta>_session`, ou `_boto_session` sem pasta de projeto | Nome do cookie. Precisa ser um nome de cookie válido. |
| `expire_after:` | `nil` | Duração do cookie, em segundos. `nil` faz um cookie de sessão do navegador. Inteiro positivo. |
| `same_site:` | `:lax` | `:lax`, `:strict` ou `:none`. `:none` exige `secure: true`. |
| `secure:` | `true` fora de `development`, `false` em `development` | `true` ou `false`. |
| `clock:` | `Time` | Relógio da expiração do cookie. Uso interno, para os testes. |

## `:csrf`

**Gem:** `boto-rb-security`. **Escopo:** endpoint. Roda depois do roteamento e aceita `skip :csrf` no endpoint. Precisa de `:sessions` declarado antes dele em `config/plugins.rb`; sem ele, a requisição levanta um erro.

Bloqueia as requisições que alteram estado (`POST`, `PUT`, `PATCH` e `DELETE`) sem o token da sessão. O token fica na sessão, e cada página mostra uma cópia mascarada dele (`Boto::Plugins::Csrf.token(env)`). A requisição leva o token no header `X-CSRF-Token`, ou no campo `authenticity_token` de um formulário. Sem um token válido, responde `403` com o detalhe `invalid CSRF token`. O formulário é lido com os mesmos limites do endpoint: um corpo urlencoded acima de 1 MiB ou multipart acima do `app.uploads max_size:` recebe `413`, e um multipart malformado recebe `400`, antes da conferência do token.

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
