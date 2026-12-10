# 0063: estratégias de autenticação com nome, declaradas no `config/plugins.rb`

Status: aprovada

## Problema

Um projeto com dois tipos de cliente precisa de duas autenticações. A
`clinic-api` dos exemplos (proposta 0056) usa a chave de parceiro no `:auth` do
projeto e um JWT de administrador nos endpoints de `/admin`. O endpoint troca
a estratégia com `authenticate`:

```ruby
class Scheduling::Admin::Partners::Index < Boto::Endpoint
  get "/admin/partners"
  authenticate :jwt, algorithms: %w[HS256], secret: -> { ??? }
end
```

O segredo não tem de onde vir. As opções do `authenticate` ficam na classe
do endpoint, e o lambda não alcança o env do projeto: os arquivos `.env`,
`plugin.env` e `plugin.credentials` só existem no `config/plugins.rb`. Sobra
o `ENV` do processo, que ignora os `.env` do projeto, as credentials e o env
que os testes passam ao `Boot`. Qualquer segunda estratégia com segredo
(JWT, bearer, signature de webhook) cai no mesmo problema.

## API pública

O `:auth` do projeto ganha `strategies:`, estratégias com nome, configuradas
onde o env existe:

```ruby
# apps/scheduling/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :auth, strategy: Scheduling::Middlewares::Auth::PartnerKey,
                    strategies: {
                      admin: { strategy: :jwt, algorithms: %w[HS256],
                               secret: -> { plugin.env.fetch("ADMIN_JWT_SECRET") } }
                    }
end
```

O endpoint usa a estratégia pelo nome, sem opções:

```ruby
class Scheduling::Admin::Partners::Index < Boto::Endpoint
  get "/admin/partners"
  authenticate :admin
  authorize { |admin| admin[:role] == "admin" }

  def call = Scheduling::PartnerRepository.all
end
```

E o login assina com ela:

```ruby
token = app.plugin(:auth).issue_token({ sub: admin.id }, expires_in: 3600, strategy: :admin)
```

- **Resolução do nome:** `authenticate :nome` procura primeiro em
  `strategies:` do `:auth` do projeto; senão vale o que vale hoje (`:jwt`,
  `:signature`, uma subclasse). Um nome de `strategies:` igual ao de um
  esquema embutido (`:basic`, `:bearer`, `:api_key`, `:jwt`, `:signature`)
  para o boot, porque o endpoint ficaria ambíguo.
- **Sem opções:** `authenticate :admin, header: "X"` com um nome de
  `strategies:` para o boot; as opções ficam todas no `config/plugins.rb`.
- **Por ambiente:** o `config/environments/<env>/plugins.rb` mescla
  `strategies:` como qualquer opção do `:auth` (por exemplo, um segredo fixo
  em test).
- **Segredos:** cada estratégia com nome lê o lambda no `start` do `:auth`
  (proposta 0062), junto com a principal, então um `ADMIN_JWT_SECRET` que
  falta para o boot com `plugin :auth failed to start`.
- **Uma instância:** a estratégia é montada uma vez no boot e compartilhada
  pelos endpoints que a usam.
- **`issue_token(..., strategy: :nome)`:** assina com a estratégia nomeada
  (precisa ser `:jwt` ou subclasse); sem `strategy:`, a principal, como hoje.
- **OpenAPI:** cada estratégia nomeada vira um `securityScheme` com o nome
  dela (`admin`), e os endpoints que a usam a citam no `security`.

## Estrutura

- `gems/boto-rb-security/lib/boto/plugins/auth.rb`: `strategies:` no
  `configure` (monta cada uma com o mesmo `build_strategy`), `strategy(name)`
  e `named?(name)`, o `start` carrega todas (`load!`), `issue_token` com
  `strategy:` e a recusa de nome embutido.
- `gems/boto-rb/lib/boto/http/app/endpoint_catalog.rb`: `endpoint_auth`
  usa a estratégia nomeada do `:auth` do projeto quando ele a tem; a
  recusa de opções junto com um nome de `strategies:`.
- `gems/boto-rb/lib/boto/openapi.rb`: o nome do esquema é o da estratégia
  nomeada.

## Fase do roadmap

2.x, junto com os exemplos (proposta 0056), como correção de algo que um
exemplo revelou.

## Performance

No boot, uma estratégia a mais por nome, montada uma vez. Por request, nada
muda: o endpoint já tem o plugin de auth dele montado no boot.

## Segurança

- O segredo sai do código do endpoint e volta para o `config/plugins.rb`,
  com o env e as credentials do projeto, e é lido no boot.
- Um nome errado no `authenticate` para o boot, não o primeiro request.
- A ambiguidade com os esquemas embutidos é recusada no boot.
- Testes de ataque: sem token, com a chave de parceiro num endpoint `:admin`,
  com o JWT de admin num endpoint de parceiro, token expirado e assinado com
  outro segredo.

## Compatibilidade

Minor, só aditiva: sem `strategies:`, nada muda. No CHANGELOG (`Unreleased`):

- `Added`: `boto-rb-security`: `:auth, strategies:` e `authenticate :nome`
  no endpoint; `issue_token(..., strategy:)`.

Docs, nas duas línguas: o guia de autenticação (duas autenticações num
projeto) e a referência do `:auth` (`strategies:`).

## Testes planejados

- `boto-rb-security`: `strategies:` monta cada uma; nome embutido recusado;
  `start` lê os segredos de todas; `issue_token(strategy:)` assina com a
  nomeada e recusa uma que não é JWT.
- `boto-rb`: endpoint com `authenticate :admin` usa a estratégia nomeada (a
  mesma instância em dois endpoints); nome inexistente e nome com opções
  param o boot (`skip :auth` com `authenticate` já é recusado pelo DSL); o OpenAPI
  tem o esquema `admin` e o `security` do endpoint.
- `examples/clinic-api`: parceiro e admin no mesmo projeto, com os testes de
  ataque acima.

## Alternativas descartadas

- **Lambda com o env (`secret: ->(env) { }`) no endpoint:** o segredo fica
  espalhado pelos endpoints, cada um com sua cópia das opções.
- **Uma estratégia própria que aceita os dois formatos:** funciona hoje, mas
  o OpenAPI mostra um esquema só e cada projeto reescreve o despacho.
- **Projeto separado para o admin:** o admin precisa dos dados dos parceiros,
  que ficam no projeto que guarda a tabela.
