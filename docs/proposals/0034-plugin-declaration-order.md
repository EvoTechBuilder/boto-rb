# 0034: `config/plugins.rb`, plugins na ordem de declaração e ambientes em pastas

Status: **implementada**

## Problema

- A ordem dos plugins é fixa no core (`Boto::Plugin::ORDER`), e a ordem das
  linhas é ignorada. Quem lê a configuração não vê a ordem real; ela só está
  no README.
- Não dá para escolher outra ordem quando ela faz sentido (limitar por IP
  antes de autenticar, para frear tentativas de adivinhar o token).
- Cada plugin novo (`:telemetry`, os de gems de terceiros) precisa de uma
  posição decidida no core, e plugin de terceiro cai sempre no fim.
- O `config/app.rb` mistura plugins com o resto (`api_version`,
  `middleware`, `uploads`, `file_type`), e o `config/environments/<env>.rb`
  também. Com vários plugins, os dois ficam difíceis de ler.

## API pública

### Estrutura

```
apps/pedidos/config/
├── app.rb                  # Boto.configure: api_version, middleware, uploads, file_type
├── plugins.rb              # Boto::Plugin.configure: os plugins, na ordem em que rodam
├── database.yml
└── environments/
    ├── development/
    │   ├── app.rb          # opcional: o que muda do app.rb neste ambiente
    │   └── plugins.rb      # opcional: o que muda do plugins.rb neste ambiente
    ├── test/
    │   └── plugins.rb
    └── production/
        └── plugins.rb
```

Ordem de carga: `config/app.rb`, `config/plugins.rb`,
`config/environments/<env>/app.rb`, `config/environments/<env>/plugins.rb`.
Todos são opcionais.

### `config/plugins.rb`: todos os plugins, na ordem em que rodam

```ruby
# Plugins of pedidos, in the order they run. config/environments/<env>/plugins.rb changes options or removes them.
Boto::Plugin.configure do |plugin|
  # Probes: GET /health/live and GET /health/ready. No token needed.
  plugin.use :health
  # Before cors and auth: requests to an unknown host stop here.
  plugin.use :hosts, allow: -> { plugin.env.fetch("ALLOWED_HOSTS").split(",") }
  plugin.use :telemetry
  plugin.use :cors, origins: plugin.env.fetch("CORS_ORIGINS", "").split(",")
  plugin.use :auth, strategy: :bearer, tokens: -> { plugin.env.fetch("API_TOKENS").split(",") }
  plugin.use :rate_limit, limit: 300, period: 60
end
```

### Por ambiente: só muda opções ou tira plugins

```ruby
# config/environments/development/plugins.rb
# Development: any host, a fixed token, no rate limit.
Boto::Plugin.configure do |plugin|
  plugin.remove :hosts
  plugin.remove :rate_limit
  plugin.use :auth, tokens: %w[dev-token]
end
```

```ruby
# config/environments/test/plugins.rb
# Tests: a fixed token (see test/test_helper.rb) and no request log in the test output.
Boto::Plugin.configure do |plugin|
  plugin.remove :hosts
  plugin.use :auth, tokens: %w[test-token]
  plugin.use :telemetry, log: false
end
```

```ruby
# config/environments/production/plugins.rb
# Production: stricter limit. Secrets come from the environment (ALLOWED_HOSTS, API_TOKENS, OTEL_*).
Boto::Plugin.configure do |plugin|
  plugin.use :rate_limit, limit: 100, period: 60, store: :redis
end
```

O resultado:

| Ambiente | Ordem |
|---|---|
| development | health → telemetry → cors → *(roteamento)* → auth (`dev-token`) |
| test | health → telemetry (sem log) → cors → *(roteamento)* → auth (`test-token`) → rate_limit |
| production | health → hosts → telemetry → cors → *(roteamento)* → auth → rate_limit (100/min, Redis) |

### `config/app.rb` e o `app.rb` do ambiente

```ruby
# config/app.rb
Boto.configure do |app|
  app.api_version :v1
  app.middleware [Pedidos::RequestId]
  app.uploads max_size: 20 * 1024 * 1024
end

# config/environments/production/app.rb
Boto.configure do |app|
  app.uploads max_size: 50 * 1024 * 1024
end
```

### `Boto::Plugin.configure`

O bloco recebe um objeto só com o que diz respeito a plugins:

```ruby
plugin.use(name, **options)   # declara; redeclarado num ambiente, mescla as opções e mantém a posição
plugin.remove(name)           # tira um plugin (num ambiente)
plugin.env                    # o Boto::Env do projeto (.env e processo)
plugin.env_name               # "development", "production"...
```

### Regras de ordem

1. **Dentro de cada grupo, vale a ordem das linhas.** Os grupos continuam:
   - **globais** (health, hosts, cors, secure_headers, sessions, csrf,
     openapi, swagger_ui, scalar, telemetry, gateway) rodam antes do
     roteamento, e por isso valem para 404, 405 e preflight;
   - **de endpoint** (auth, rate_limit) rodam depois do roteamento, porque
     dependem do endpoint (`skip`, `authenticate`).

   Um plugin de endpoint declarado antes de um global continua rodando
   depois dele. Por isso o CORS sempre responde o preflight antes do
   `:auth`, em qualquer ordem de linhas.
2. **Ambientes:** redeclarar um plugin no `plugins.rb` do ambiente mescla as
   opções e mantém a posição; um plugin que só existe no ambiente entra
   depois dos outros. Para um plugin ter posição certa só num ambiente, o
   padrão é declará-lo no `config/plugins.rb` e tirá-lo (`remove`) nos
   outros, como o `:hosts` acima.
3. **`authenticate` no endpoint** troca o `:auth` do projeto na mesma
   posição; sem `:auth` no projeto, entra antes dos outros plugins de
   endpoint (como hoje).
4. **Plugins automáticos** (o `:database`, ligado pelo
   `config/database.yml`) só têm ciclo de vida (`start`/`stop`) e não entram
   na pilha; a posição deles não importa.

### Transição

- `app.use` (no `config/app.rb` ou no `app.rb` de um ambiente) continua
  funcionando nesta versão, com um aviso no boot pedindo para mover para o
  `plugins.rb`; sai na 1.0. Enquanto existir, os plugins do `app.use` contam
  como declarados antes dos do `plugins.rb` do mesmo nível.
- `config/environments/<env>.rb` (arquivo, formato antigo) continua sendo
  carregado nesta versão, logo antes da pasta do ambiente, com um aviso
  pedindo para mover para `config/environments/<env>/`; sai na 1.0.

## Estrutura

`boto-rb` (core):

- `plugin.rb`: `Boto::Plugin.configure`, que entrega uma
  `Boto::Plugin::Declarations` (nova, em `plugin/declarations.rb`) ligada à
  `Configuration` do projeto em boot. Remove `ORDER` e `order_index`.
- `configuration.rb`: `build_plugins` deixa de ordenar e usa a ordem das
  declarações (o `Hash` já guarda a ordem de inserção, e redeclarar mantém a
  posição); `use` e `remove` ficam acessíveis à `Declarations`; o `app.use`
  passa a avisar.
- `solution/boot.rb`: carrega os arquivos na ordem acima, mais o
  `environments/<env>.rb` antigo com aviso.
- `http/app.rb`: `ordered` sai; `endpoint_plugins_for` põe o `authenticate`
  na posição do `:auth` do projeto (ou no início).

`boto-rb-cli` e `boto-rb-gateway`:

- Templates `webapi`, `gateway` e o do `boto plugin new`: geram
  `config/plugins.rb` e `config/environments/<env>/plugins.rb` (os de
  hoje, convertidos); o `config/app.rb` vem só com comentários de exemplo
  (`api_version`, `middleware`, `uploads`). O `app.rb` de ambiente não é
  gerado: o dev cria quando precisar.
- O `AGENTS.md` da solution e as mensagens que citam `app.use` e
  `config/app.rb` para plugins (`support/gem_check.rb`, `boto db`, o
  `:database`) passam a citar o `config/plugins.rb`.
- `boto check`: avisa (sem falhar) quando um projeto ainda usa `app.use`,
  quando ainda tem `config/environments/<env>.rb`, e quando a ordem
  declarada é diferente da `ORDER` antiga (para quem atualizar conferir).
  Os três avisos saem na 1.0.

Docs: README (configuração por ambiente, "Ordem de execução" e os exemplos de
`app.use`), CLAUDE.md e `.claude/` (rules e a skill `new-plugin`).

## Fase do roadmap

Fase 2, antes da telemetria (proposta 0033), que deixa de precisar de uma
posição na `ORDER` e passa a ser declarada no `config/plugins.rb`.

## Performance

Só no boot: até dois arquivos a mais por projeto e uma ordenação a menos.
Nada muda por request.

## Segurança

- A separação global/endpoint continua, então o preflight do CORS e os
  probes do `:health` nunca passam pelo `:auth`.
- Dentro dos globais, a ordem agora é de quem escreve o `plugins.rb`. O
  caso que importa: `:health` antes de `:hosts`, senão o probe do
  Kubernetes (que chama pelo IP) recebe 403. O template já vem assim, com
  um comentário, e o README explica.
- Os segredos continuam vindo do `plugin.env` (processo e `.env`), lidos
  no boot, como no `app.env`.

## Compatibilidade

- Minor antes da 1.0 (0.26.0), com mudança de comportamento: um projeto que
  declara os plugins numa ordem diferente da `ORDER` antiga passa a rodar
  na ordem das linhas. Os templates sempre geraram na ordem da `ORDER`,
  então só muda quem reordenou à mão; o `boto check` aponta esses casos.
- Projetos existentes continuam funcionando sem mudança de arquivo
  (`app.use` e `environments/<env>.rb` com aviso).
- `Boto::Plugin::ORDER` e `order_index` saem (um plugin de terceiro que os
  lia precisa parar de ler).
- CHANGELOG: Added (`config/plugins.rb`, `Boto::Plugin.configure`,
  `config/environments/<env>/`); Changed (ordem pela declaração);
  Deprecated (`app.use`, `config/environments/<env>.rb`).

## Testes planejados

- `Boto::Plugin.configure` fora do boot levanta erro, como o
  `Boto.configure`.
- Ordem de carga: `app.rb`, `plugins.rb`, `<env>/app.rb`,
  `<env>/plugins.rb`; arquivos ausentes são pulados.
- Globais na ordem das linhas (duas ordens, duas pilhas diferentes).
- `:rate_limit` antes de `:auth` roda antes; e o contrário.
- Plugin de endpoint declarado antes de um global continua depois dele.
- No ambiente: redeclarar mescla e mantém a posição; plugin só do ambiente
  entra no fim; `remove` tira.
- `authenticate` no endpoint na posição do `:auth`; sem `:auth`, no início.
- `app.use` funciona e avisa; `environments/<env>.rb` carrega e avisa.
- `plugin.env` e `plugin.env_name` iguais aos do `app`.
- Templates geram os arquivos novos, válidos (`ruby -c`), e o projeto
  gerado sobe nos três ambientes; `boto check` dá os três avisos.

## Alternativas descartadas

- **Ordem das linhas no próprio `config/app.rb`, sem arquivo novo:** mais
  simples, mas o `app.rb` continua misturando plugins com o resto e cresce
  rápido num projeto com muitos plugins.
- **Um arquivo por ambiente com os dois blocos
  (`environments/<env>.rb`):** volta a misturar plugins com o resto, que é
  o que o `plugins.rb` separa.
- **Erro no boot quando um global vem depois de um de endpoint:** quebraria
  o caso de um plugin global declarado só num ambiente.
- **Manter a `ORDER` e aceitar `before:`/`after:` no `use`:** mais API para
  aprender, e a ordem continuaria longe do arquivo.
- **Remover o `app.use` e o `environments/<env>.rb` já nesta versão:**
  quebraria toda solution existente; o aviso dá uma versão de transição até
  a 1.0.
