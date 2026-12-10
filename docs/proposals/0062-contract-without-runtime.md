# 0062: o contrato da API sem segredos nem banco (`boto openapi`, `client` e `check`)

Status: aprovada

## Problema

`boto openapi`, `boto client` e `boto check` (que confere o client dos spas)
precisam só do contrato da API: rotas, params e schemas. Para tê-lo, sobem o
app inteiro (`Boot#app`, que chama `app.start`), e isso exige o ambiente de
execução:

- **Banco:** o `:database` confere no `start` se as tabelas existem. Sem o
  banco de desenvolvimento migrado, o boot para com
  `table memberships does not exist`.
- **Segredos:** as estratégias do `:auth` resolvem o lambda do segredo ao
  configurar o plugin (`secret: -> { plugin.env.fetch("JWT_SECRET") }`).
  Sem a variável, o comando morre com um `KeyError` cru.

O `taskboard` dos exemplos (proposta 0056) revelou isso: o `boto check`
passa na máquina de quem rodou o `bin/setup` e falha na CI, que não tem
`.env.development.local` nem banco migrado. Qualquer solution com spa, banco
e segredo cai no mesmo na CI. O documento gerado sem o `start` é idêntico ao
de hoje (conferido no `taskboard`).

## API pública

Para quem usa o CLI, nada muda na escrita; os comandos passam a rodar sem
segredo e sem banco:

```bash
# na CI, sem .env e sem boto db migrate
bin/boto check          # confere o client do spa
bin/boto client --check
bin/boto openapi tasks
```

No core, o `Boot#app` ganha `start:`:

```ruby
boot = Boto::Boot.new(solution, root:)
app = boot.app("tasks", env_name: "development", start: false)  # montado, plugins sem start
Boto::OpenAPI.generate(app, title: "tasks", version: "0.1.0")
```

- `start: true` (padrão) continua igual.
- `start: false` monta o app (rotas, endpoints, schemas, plugins
  configurados) sem chamar `start` nos plugins. Não serve requests.
- O cache é separado: um `app(..., start: false)` depois de um app iniciado
  devolve o iniciado; o contrário monta e inicia um novo.

Nas estratégias do `:auth`, um segredo dado como lambda passa a ser lido no
`start` do plugin, ou no primeiro uso, o que vier antes, e não mais ao
configurar:

```ruby
plugin.use :auth, strategy: :jwt, algorithms: %w[HS256], secret: -> { plugin.env.fetch("JWT_SECRET") }
```

- **Sobe igual:** um `boto run`, um `boto deploy` e um teste (que sobem o app
  com `start`) continuam parando no boot quando falta o segredo, com o
  `BootError` do plugin (`plugin :auth failed to start: KeyError: ...`), em
  vez do `KeyError` cru de hoje.
- **Valor literal:** um segredo dado como valor (não lambda) continua
  validado ao configurar.
- **Uso direto:** uma estratégia montada à mão (`MyJwt.new(secret: -> {})`)
  e chamada sem plugin lê o segredo no primeiro uso.

## Estrutura

- `gems/boto-rb/lib/boto/solution/boot.rb`: `app(name, start: true, ...)`.
- `gems/boto-rb-security/lib/boto/authentication/{jwt,basic,bearer,api_key,signature}.rb`:
  o lambda fica guardado ao configurar e é resolvido e validado por um
  `load!` idempotente, chamado no `start` do `:auth`
  (`gems/boto-rb-security/lib/boto/plugins/auth.rb`) e no primeiro uso.
- `gems/boto-rb-cli/lib/boto/cli/commands/openapi.rb` e
  `lib/boto/cli/frontend/client_sync.rb`: montam com `start: false`. O
  `boto check` e o `boto deploy prepare` usam o `ClientSync` e herdam isso.

## Fase do roadmap

2.x, junto com os exemplos (proposta 0056), como correção de algo que um
exemplo revelou.

## Performance

No boot, nada muda para quem sobe o app. Por request, nada: o segredo já
foi lido no `start`. Os comandos do CLI ficam mais rápidos, sem conectar no
banco.

## Segurança

- O segredo continua lido uma vez e guardado congelado; nenhum request roda
  antes do `start`.
- Um app montado com `start: false` nunca vai para o servidor: só o CLI o
  usa, para gerar documentos.
- O documento não depende de segredo nenhum, então nada vaza por ele.

## Compatibilidade

Minor. Muda quando o lambda do segredo é lido (no `start`, não ao
configurar); um teste que conferia o `KeyError` ao montar a configuração
passa a vê-lo no `start`. No CHANGELOG (`Unreleased`):

- `Added`: `Boto::Boot#app(name, start: false)`.
- `Changed`: as estratégias do `:auth` leem o segredo dado como lambda no
  `start` do plugin (ou no primeiro uso).
- `Fixed`: `boto openapi`, `boto client` e `boto check` não precisam mais do
  banco migrado nem dos segredos.

Docs, nas duas línguas: a referência do CLI (`openapi`, `client`, `check`) e
a página de autenticação (quando o segredo é lido).

## Testes planejados

- `boto-rb`: `app(start: false)` não chama o `start` dos plugins; o cache
  devolve o app iniciado quando ele já existe.
- `boto-rb-security`, para cada estratégia: o lambda não é chamado ao
  configurar; é chamado uma vez no `start` do `:auth` ou no primeiro uso; o
  `start` com o lambda levantando para o boot com `BootError`; um valor
  literal inválido continua recusado ao configurar.
- `boto-rb-cli`: `boto openapi` e `boto client --check` num projeto com
  `:database` sem tabelas e `:auth` com lambda de variável ausente geram o
  documento.
- `examples/taskboard`: `bin/boto check` sem `.env.development.local` e sem
  banco passa (é o passo que falhou na CI).

## Alternativas descartadas

- **Migrar o banco e pôr um segredo descartável na CI do exemplo:** só o
  exemplo passa; todo usuário com spa repete o contorno.
- **Gerar o OpenAPI sem montar o app (só lendo as classes):** os endpoints
  dependem do loader, das versões e das extensões que o app monta; seria
  outro caminho para o mesmo documento.
- **Ler o segredo só no primeiro uso, sem o `start`:** um segredo faltando
  só apareceria no primeiro request, e não no boot.
