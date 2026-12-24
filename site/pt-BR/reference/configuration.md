---
title: config/app.rb
parent: Referência
lang: pt-BR
permalink: /reference/configuration/
nav_order: 3
---

# config/app.rb

`config/app.rb` declara a configuração do projeto que vale em todos os ambientes, dentro de `Boto.configure`. O bloco recebe o objeto `app`, com os métodos desta página. Cada método só existe nesse bloco.

```ruby
# apps/pedidos/config/app.rb
Boto.configure do |app|
  app.api_version :v1, deprecated: true, sunset: "2027-06-30"
  app.api_version :v2
  app.middleware [Pedidos::Middlewares::RequestId, Pedidos::Middlewares::Timing]
  app.uploads max_size: 20 * 1024 * 1024
  app.streams heartbeat: 15, max_connections: 1_000
end
```

O `config/environments/<env>/app.rb` carrega depois e pode trocar as opções do ambiente. Um método que só aceita uma declaração (`api_version`, `file_type`, `file_types`) recusa uma segunda com o mesmo nome. `uploads`, `streams` e `sockets` substituem ou mesclam o que já foi declarado.

## `app.api_version`

```ruby
app.api_version(name, deprecated: false, sunset: nil)
```

Declara uma versão da API. Os endpoints de `src/endpoints/vN/` respondem em `/vN/...`, e cada versão ganha o seu `/openapi/vN.json`.

| Opção | Padrão | Descrição |
|---|---|---|
| `name` | obrigatório | Nome no formato `vN`, com N inteiro maior ou igual a 1 (`v1`, `v2`). |
| `deprecated:` | `false` | Marca a versão como obsoleta, com os headers `Deprecation` e `Sunset`. |
| `sunset:` | `nil` | Data ISO 8601 (`"AAAA-MM-DD"`) em que a versão sai do ar. Só vale com `deprecated: true`. |

Cada versão é declarada uma vez: repetir o nome levanta erro.

## `app.middleware`

```ruby
app.middleware(classes)
```

Registra middlewares do projeto. `classes` é um Array não vazio de classes que herdam de `Boto::Middleware`, e a mesma classe não pode aparecer duas vezes. Roda na ordem do array (a primeira é a mais externa), depois dos plugins globais e antes do roteamento.

| Opção | Padrão | Descrição |
|---|---|---|
| `classes` | nenhum | Array de subclasses de `Boto::Middleware`. |

Um middleware só de um endpoint não entra aqui: é `middleware A, **opções` dentro do endpoint.

## `app.uploads`

```ruby
app.uploads(max_size:)
```

Define o maior corpo aceito, em bytes, para os endpoints com `Boto::FormFile`. Declarações posteriores (o `environments/<env>/app.rb`) substituem a anterior.

| Opção | Padrão | Descrição |
|---|---|---|
| `max_size:` | `10 * 1024 * 1024` (10 MiB) | Tamanho máximo do corpo, em bytes. Inteiro positivo, e não pode passar do limite de multipart do Rack. |

## `app.file_type`

```ruby
app.file_type(mime, signature: nil, offset: 0, check: nil, extensions: [])
```

Declara um tipo MIME que o `marcel` não conhece. A detecção usa os bytes do arquivo, e a declaração precisa de exatamente uma das duas formas de conferir: `signature:` ou `check:`.

| Opção | Padrão | Descrição |
|---|---|---|
| `mime` | obrigatório | Tipo no formato `tipo/subtipo`, por exemplo `application/x-legacy`. |
| `signature:` | `nil` | String não vazia que tem de estar nos bytes do arquivo, a partir de `offset:`. |
| `offset:` | `0` | Posição, em bytes, onde a `signature:` começa. Inteiro maior ou igual a zero. |
| `check:` | `nil` | Callable que recebe o IO do arquivo e devolve verdadeiro ou falso. |
| `extensions:` | `[]` | Extensões aceitas para o tipo, sem o ponto. |

Repetir o mesmo `mime` levanta erro.

```ruby
app.file_type "application/x-rh-export", signature: "RHX1", extensions: %w[rhx]
app.file_type "application/x-legacy", check: ->(io) { io.read(4) == "LGC1" }
```

## `app.file_types`

```ruby
app.file_types(name, types)
```

Declara um conjunto nomeado de tipos, usado no campo de upload. Os tipos podem ser Strings ou curingas, como `image/*`, e são conferidos quando o registro de tipos é montado: um conjunto com tipo desconhecido falha no boot.

| Opção | Padrão | Descrição |
|---|---|---|
| `name` | obrigatório | Símbolo com o nome do conjunto. Repetir o nome levanta erro. |
| `types` | obrigatório | Array de tipos MIME, com ou sem curinga. |

```ruby
app.file_types :gallery, app.env.fetch("GALLERY_TYPES", "image/png,image/jpeg").split(",")
```

## `app.streams`

```ruby
app.streams(**options)
```

Ajusta o server-sent events do projeto e os limites que os WebSockets dividem com ele. Sem opções, devolve as configurações atuais. Com opções, muda só as que você nomeia; as outras mantêm o valor que já tinham. Uma chamada recusada não muda nada.

| Opção | Padrão | Descrição |
|---|---|---|
| `heartbeat:` | `15` | Segundos entre os heartbeats de cada stream. Número positivo. |
| `max_duration:` | `3600` | Segundos de duração máxima de um stream. Número positivo. |
| `max_connections:` | `1000` | Streams abertos ao mesmo tempo no processo. Inteiro positivo. Acima disso, responde `503`. |
| `max_per_client:` | `20` | Streams abertos por principal ou IP do cliente. Inteiro positivo, que não pode passar de `max_connections:`. Acima disso, responde `429` com `Retry-After`. |
| `queue_size:` | `100` | Eventos na fila de cada cliente. Inteiro positivo. Um cliente que não lê enche a fila e é desligado. |

```ruby
app.streams heartbeat: 15, max_duration: 3600, max_connections: 1_000, max_per_client: 20, queue_size: 100
```

## `app.sockets`

```ruby
app.sockets(**options)
```

Ajusta os WebSockets do projeto. Sem opções, devolve as configurações atuais. Com opções, muda só as que você nomeia. O heartbeat, as durações e os limites de conexões vêm do `app.streams`, e os dois tipos dividem as vagas.

| Opção | Padrão | Descrição |
|---|---|---|
| `origins:` | `[]` | Origens que podem conectar além da própria API, como `esquema://host[:porta]`. `"*"` é recusado. |
| `max_message_size:` | `65536` | Maior mensagem de um cliente, em bytes. Inteiro positivo. Acima disso, fecha com `1009`. |
| `messages_per_second:` | `50` | Mensagens que um cliente pode mandar por segundo. Inteiro positivo. A mensagem que passa do limite espera o segundo seguinte; mais de 10 vezes isso em frames fecha com `1008`. |

```ruby
app.sockets origins: %w[https://painel.loja.com], max_message_size: 64 * 1024, messages_per_second: 50
```

## `app.trusted_proxies`

```ruby
app.trusted_proxies(list)
```

Declara os proxies cujo `X-Forwarded-For` conta para o IP do cliente de todo o projeto. O header só é lido quando o peer direto está na lista. O `:rate_limit`, os streams de SSE, o `:telemetry` e o throttle do `Basic` usam essa regra, a não ser que um plugin dê o seu `trusted_proxies:`, que então vence.

| Opção | Padrão | Descrição |
|---|---|---|
| `list` | as redes de loopback, privadas e link-local (`Boto::ClientIp::PRIVATE_NETWORKS`) | Array de endereços IP ou faixas CIDR, como Strings ou `IPAddr`. Qualquer outra coisa é recusada. Um Array vazio não confia em proxy algum. |

```ruby
# apps/painel/config/app.rb
Boto.configure do |app|
  app.trusted_proxies Boto::ClientIp::PRIVATE_NETWORKS + %w[100.64.0.0/10]
end
```
{: data-file="apps/painel/config/app.rb" }

Coloque aqui o CIDR exato do ingress, quando ele for conhecido: um cliente na rede privada poderia, do contrário, escolher o IP que o rate limit conta.

## `app.web`

```ruby
app.web(**options)
```

Ajusta as configurações do `boto-rb-web` do projeto (as views e os componentes). O `require "boto/web"` no topo do `config/app.rb`, que o template web escreve, carrega a gem antes das views. Sem opções, devolve as configurações atuais. Com opções, muda só as que você nomeou; as outras mantêm o valor que já tinham. As opções são conferidas no boot: uma opção desconhecida ou um valor inválido impede o projeto de subir.

| Opção | Padrão | Descrição |
|---|---|---|
| `snapshot_ttl:` | `43200` (12 horas) | Segundos em que o snapshot de uma view continua válido. Inteiro positivo. Cada resposta traz um snapshot novo, então uma página em uso não vence; só vence a que ficou parada. |
| `transport:` | `:http` | Como o navegador fala com as views: ações por `POST` e ao vivo por SSE. `:http` é o único valor por enquanto; a opção fica reservada para um transporte por WebSocket. |

```ruby
app.web snapshot_ttl: 6 * 60 * 60
```

## `app.env` e `app.env_name`

- `app.env`: as variáveis do boot do projeto (as do processo e as dos arquivos `.env*`). Use `app.env.fetch("NOME", "padrão")` para ler uma variável com valor padrão.
- `app.env_name`: o nome do ambiente em que o projeto sobe (`development`, `production` etc.).

## Fora do `config/app.rb`

- Plugins (`plugin.use`) ficam em `config/plugins.rb`, não aqui. O `app.use` saiu na 1.0.
- `app.plugin(:nome)` devolve um plugin em execução (por exemplo, `app.plugin(:auth).issue_token`). Não é uma configuração: só funciona depois do boot.

## `plugin.use`, `plugin.rack` e `plugin.remove`

Dentro do `Boto::Plugin.configure`, em `config/plugins.rb` e nos arquivos de ambiente:

```ruby
plugin.use(nome, **options)                              # => Declarations
plugin.rack(middleware_class, *args, **options, &block)  # => Declarations
plugin.remove(nome_ou_classe)                            # nome de um plugin ou classe de um middleware
```

- `plugin.rack` adiciona um middleware Rack 3 na pilha de plugins, na linha dele. O Boto chama `middleware_class.new(app, *args, **options, &block)` uma vez, no boot. Ele é sempre global (antes do roteamento). Veja [Middlewares Rack]({{ '/guide/plugins/#middlewares-rack' | relative_url }}).
- `plugin.remove` aceita o nome do plugin ou, para um `plugin.rack`, a classe do middleware.
