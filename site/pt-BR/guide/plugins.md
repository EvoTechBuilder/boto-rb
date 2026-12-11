---
title: Plugins
parent: Guia
lang: pt-BR
permalink: /guide/plugins/
nav_order: 11
---

# Plugins

Recursos transversais são plugins ligados no projeto, em `config/plugins.rb`, e
nunca dentro dos endpoints. O núcleo é mínimo, e o `plugin.use :nome` acha o
plugin de qualquer gem do Gemfile, sem `require` manual.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts, allow: %w[api.loja.com]
  plugin.use :cors, origins: %w[https://painel.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
  plugin.use :openapi, title: "Pedidos API", description: "Pedidos e pagamentos da Loja.", version: "1.4.0"
end
```
{: data-file="apps/pedidos/config/plugins.rb" }

Dentro do bloco, `plugin.use` declara um plugin, `plugin.remove` tira um (só
faz sentido nos ambientes), `plugin.env` é o `Boto::Env` do projeto e
`plugin.env_name` diz o ambiente (`"development"`, `"production"`...).

O `app.use :nome` dentro de `Boto.configure` saiu na 1.0: o boot falha e
aponta a linha. Mova cada uma para `config/plugins.rb` como `plugin.use`.
{: .note }

Um endpoint pode abrir mão de um plugin de endpoint (`skip :auth`,
`skip :rate_limit`) ou trocar a autenticação do projeto pela sua
(`authenticate`), como num webhook assinado:

```ruby
class Pedidos::Webhooks::Pagamento < Boto::Endpoint
  post "/webhooks/pagamento"
  authenticate :signature, secret: -> { ENV.fetch("WEBHOOK_SECRET") }, header: "X-Signature"

  def call = nil
end
```

Segredos entram como lambdas (`-> { plugin.env.fetch(...) }`), lidas uma vez no
boot. Opções inválidas e segredos ausentes fazem o boot falhar com uma
mensagem clara, não o primeiro request.
{: .note }

A lista dos plugins disponíveis, com o que cada um faz e as opções de cada um,
está na [referência de plugins]({{ '/reference/plugins/' | relative_url }}).

## Configuração por ambiente

Os plugins são declarados em `config/plugins.rb`, que vale para todos os
ambientes. O que muda por ambiente fica na pasta `config/environments/<env>/`
(`<env>` é o `BOTO_ENV`), com dois arquivos opcionais:

- `app.rb`: os ajustes do `config/app.rb` (`api_version`, `middleware`,
  `uploads`...), mesclados com os gerais;
- `plugins.rb`: as mudanças nos plugins.

A ordem de carga é: `config/app.rb`, `config/plugins.rb`,
`config/environments/<env>/app.rb` e `config/environments/<env>/plugins.rb`.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :hosts, allow: %w[api.loja.com]
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
end
```
{: data-file="config/plugins.rb" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.remove :hosts                         # em development, aceita qualquer host
  plugin.use :auth, tokens: %w[dev-token]      # só troca os tokens; strategy continua :bearer
end
```
{: data-file="config/environments/development/plugins.rb" }

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :rate_limit, limit: 100, period: 60   # só muda a opção; a posição não muda
end
```
{: data-file="config/environments/production/plugins.rb" }

- **Posição:** redeclarar um plugin no `plugins.rb` do ambiente mescla as
  opções e mantém a posição dele. Um plugin que só existe no ambiente entra
  depois dos outros. `plugin.remove :nome` tira um plugin.
- **Padrão recomendado:** declare todos os plugins em `config/plugins.rb` e,
  nos ambientes, só mude opções ou remova. Assim a ordem fica em um lugar só.
- **Lambdas:** os plugins são criados no fim do boot, já com as opções finais.
  Quando o ambiente redeclara uma opção, a lambda geral dela não roda nesse
  ambiente.

O arquivo `config/environments/<env>.rb` (sem pasta) saiu na 1.0: com ele,
o boot falha. Mova para `config/environments/<env>/app.rb` e `plugins.rb`.

## Variáveis e arquivos `.env`

O Boto lê os arquivos `.env` sozinho. Vence o primeiro que tiver a chave:

1. as variáveis já exportadas no processo (shell, CI, orquestrador);
2. `.env.<env>.local`;
3. `.env.local` (não é lido no `test`);
4. `.env.<env>`;
5. `.env`.

- **`.env` da solution (raiz):** compartilhados, também vão para o `ENV`, sem
  sobrescrever.
- **`.env` de cada projeto (`apps/<projeto>/`):** ficam só no `app.env`
  daquele projeto. Assim `catalogo` e `pedidos` podem ter cada um o seu
  `DATABASE_URL`, mesmo no mesmo `boto run`.
- **`app.env` em qualquer lugar do projeto** (nos blocos de `config/plugins.rb`,
  o `plugin.env`, que é o mesmo `Boto::Env`):
  ```ruby
  Boto::Plugin.configure do |plugin|
    plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  end
  def call = { url: app.env.fetch("FRONTEND_URL") }              # endpoint ou operation
  Catalogo.app.env.fetch("FRONTEND_URL")                         # qualquer código do projeto
  ```
- **Formato:** `CHAVE=valor`, `export`, comentários, aspas simples (literal)
  e duplas (`\n`, `\t`). Não há interpolação nem `$(comando)`: ler um `.env`
  nunca executa nada.
- **Git:** o `.gitignore` do `boto new` ignora todos os `.env*`, exceto o
  `.env.example`.

## Ordem de execução

Os plugins rodam na ordem das linhas em `config/plugins.rb`. Num ambiente,
redeclarar um plugin mantém a posição dele (veja a configuração por ambiente).
A ordem vale dentro de cada grupo:

- **Plugins globais** (`:health`, `:hosts`, `:cors`, `:secure_headers`,
  `:sessions`, `:csrf`, `:openapi`, `:swagger_ui`, `:scalar`, `:telemetry`, `:gateway`)
  rodam antes do roteamento e valem também para `404`, `405` e preflight.
- **Plugins de endpoint** (`:auth` e `:rate_limit`) rodam depois do roteamento
  e aceitam `skip`. Ficam sempre depois dos globais, mesmo que a linha esteja
  antes.
- Por isso o CORS responde o preflight antes do `:auth`, em qualquer ordem de
  linhas, e os probes de `:health` não exigem credencial.
- O `authenticate` de um endpoint entra na posição do `:auth` do projeto. Se o
  projeto não tem `:auth`, entra antes dos outros plugins de endpoint.
- Recomendação: declare `:health` antes de `:hosts`. O probe do Kubernetes
  chama pelo IP, e um `:hosts` antes dele poderia recusá-lo.

No template `webapi`, a ordem resultante é `:health`, `:cors`, `:auth` e
`:rate_limit`.

## Middlewares Rack

O `plugin.rack` põe qualquer middleware Rack 3 na pilha de plugins, na linha
dele em `config/plugins.rb`, junto dos plugins do Boto:

```ruby
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :hosts
  plugin.rack Rack::Deflater,
              if: ->(_env, _status, headers, _body) { headers["content-type"] != "text/event-stream" }
  plugin.rack Rack::ETag
  plugin.use :cors, origins: %w[https://painel.loja.com]
  plugin.use :auth, strategy: :jwt
end
```
{: data-file="apps/pedidos/config/plugins.rb" }

- **Como um middleware Rack comum:** o Boto chama `middleware_class.new(app, *args, **options, &block)`
  uma vez, no boot, e depois só `#call(env)` a cada request. Vale qualquer
  classe que siga o Rack 3, de gem ou do próprio projeto.
- **Sempre global:** roda antes do roteamento, então também vale para `404`,
  `405` e preflight. Não existe `skip` no endpoint, porque antes do roteamento
  o Boto não sabe qual endpoint vem depois. Declarado depois de um plugin de
  endpoint (`:auth`, `:rate_limit`), continua global.
- **Ambientes:** em `config/environments/<env>/plugins.rb`, o `plugin.rack` com a
  mesma classe troca todos os argumentos e mantém a posição. Uma classe que só o
  ambiente declara entra no fim. `plugin.remove Rack::ETag` tira uma, e o
  `plugin.remove` aceita a classe ou o nome de um plugin. A mesma classe duas
  vezes no mesmo arquivo faz o boot falhar, com o arquivo e a linha.

```ruby
Boto::Plugin.configure do |plugin|
  plugin.rack Rack::Deflater                   # troca os argumentos (o if: some aqui); a posição continua
  plugin.remove Rack::ETag                     # tira em development
  plugin.rack Rack::MiniProfiler               # só aqui: entra no fim dos globais
end
```
{: data-file="config/environments/development/plugins.rb" }

- **Erros:** uma exceção levantada pelo middleware passa pela fronteira de erro,
  como nos plugins, e vira a resposta JSON de erro do projeto (500, logado uma
  vez). Quem está antes dele na pilha sempre recebe a tripla de resposta.
- **Telemetria:** com o `:telemetry` antes dele, o middleware ganha um span `plugin`
  com o próprio tempo (sem o resto da cadeia), com o nome da classe (`Rack::Deflater`).
- **Classe inválida:** se o `new(app, ...)` falha ou o objeto não responde a
  `#call`, o boot falha com a mensagem, o arquivo e a linha do `plugin.rack`.

Coisas para saber:

- Declare depois do `:health` e do `:hosts`, como os outros plugins globais. O
  middleware vê o request cru, então um declarado antes do `:hosts` roda antes da
  checagem de host. Nada vem ligado por padrão.
- **Compressão e SSE:** o `Rack::Deflater` segura no buffer os eventos de um
  `text/event-stream`, por isso o exemplo pula o stream com o `if:`.
- **BREACH:** comprimir uma página que tem segredo e entrada refletida vaza o
  segredo pelo tamanho. O token do `:csrf` é mascarado a cada request, o que corta
  esse ataque; os outros segredos da página são responsabilidade sua.
- **IO bloqueante:** um middleware com IO síncrono bloqueia a fiber e o processo
  inteiro. O Boto não consegue impedir isso; o aviso de reactor bloqueado do
  `boto run` em development aponta o caso. Prefira middlewares sem IO ou com um
  cliente que cede a vez.
- **Conexões e fork:** o middleware é construído quando o app é montado. Um que
  abre conexão no `new` deve abri-la na primeira chamada, para os workers do fork
  não compartilharem a mesma.

O `app.middleware` e o `middleware` do endpoint continuam aceitando só
subclasses de `Boto::Middleware`; veja o [guia de middlewares]({{ '/guide/middlewares/' | relative_url }}).
{: .note }
