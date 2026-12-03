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

O formato antigo, `app.use :nome` dentro de `Boto.configure`, ainda funciona
nesta versão e avisa no boot. Ele sai na 1.0: mova cada linha para
`config/plugins.rb` como `plugin.use`.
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

O arquivo `config/environments/<env>.rb` (sem pasta) ainda carrega nesta
versão, com aviso no boot. Ele sai na 1.0: mova para `config/environments/<env>/`.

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
