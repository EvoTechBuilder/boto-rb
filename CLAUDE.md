# Boto

Framework Ruby open source (licença MIT) para APIs e microservices, criado pela
Evo Tech Builder. O nome vem do boto, o golfinho da Amazônia.

## Proposta de valor

Organizar projetos Ruby em *solutions*: uma solution reúne vários
projetos (frontends, APIs, workers, bibliotecas compartilhadas) com referências
explícitas entre eles. O Ruby não tem nada nativo equivalente; esse é o
diferencial do Boto. Performance alta é um requisito, mas não é o único
argumento.

**Regra:** `boto new` sempre cria uma solution. Não existe projeto avulso.

## Conceitos centrais

- **Botofile**: DSL Ruby na raiz da solution, que descreve a solution. Cada
  projeto declara o template de origem e suas referências.
  ```ruby
  solution "loja"

  project "dominio",      template: :library
  project "pedidos",      template: :microservice, refs: %w[dominio]
  project "notificacoes", template: :worker,       refs: %w[dominio]
  project "painel",       template: :spa,          refs: %w[pedidos]
  ```
- **Cada projeto tem um `Gemfile`** com as gems externas dele (gems do Boto
  sem versão: vale a da solution). Referências entre projetos ficam no
  Botofile, nunca no Gemfile. O `boto bundle` junta os Gemfiles no
  `Gemfile.projects` (gerado, um grupo `boto_project_<nome>` por projeto), que
  o `Gemfile` da raiz carrega: um `Gemfile.lock` e uma versão de cada gem para
  a solution inteira (proposta 0029).
- **Isolamento**: um projeto só enxerga o código dos projetos que referencia
  (carregamento isolado por projeto via Zeitwerk). Acesso sem referência é erro.
- **Modo dev**: a solution inteira roda num único processo (monólito modular).
  **Produção**: cada serviço roda separado, sem mudar código.
- **Build**: cada serviço gera uma imagem Docker só com seu código, as libs que
  referencia e as gems deles. O Dockerfile do projeto (gerado pelo `boto add`,
  build a partir da raiz) roda `boto deploy prepare` e `boto deploy`. Grafo de
  dependências permite build/teste/deploy incrementais.
- **Testes dentro de cada projeto** (convenção Ruby), não em projetos de teste
  separados. `boto test` roda todos.

## Templates

Escolhidos no `boto add <template>`:

- **web** (proposta 0050, gem `boto-rb-web`): views
  com estado renderizadas no servidor e atualizadas no navegador, sem Node.
  A página é um `Boto::Endpoint` comum com `returns` mais uma `Boto::View`
  (proposta 0058) em `views/`, que só recebe o retorno serializado no
  `mount(value)`; `Boto::Component` (`state`, `prop` (o `input` está
  depreciado: avisa no boot e no `boto check`, sai na 4.0), `model` (o pai
  liga com `[(model)]="state"`), `<%= content %>` (o que o pai pôs na tag),
  `computed`, `arg` + `action def`, `selector`, `subscribe`, `emit`,
  `source Endpoint, **map`, `call_endpoint`); formulários na view (proposta
  0069, `Boto::View::Form`): `form :dish, Endpoint` cria um state por campo
  escalar do `body`, `<campo>_error` e `<nome>_errors`; `submit(:dish)`
  chama o endpoint, distribui o 422 (`EndpointError#errors`) e foca o
  primeiro campo inválido, `reset(:dish)`; no template, `<%= form :dish do
  |f| %>` com `f.label`, `f.input`, `f.textarea`, `f.select`, `f.checkbox`,
  `f.error`, `f.errors` e `f.submit` (atributos do schema; `as:
  "seletor"` desenha o campo com um componente ligado por `[(model)]`, ou,
  sem `model` e com `content`, põe o elemento nativo dentro dele; Hash de
  Hashes no `f.select` vira `<optgroup>`),
  reescritos antes do parse (`compiler/form_helpers.rb`); kits de UI
  (`Boto::Web::UI`): gems com `lib/boto/ui/<nome>/ui.rb`
  (`Boto::Web::UI.define :acme, prefix: "ui"`) e, ao lado, `src/components`
  (`Boto::UI::Acme::Components`), `src/views/_components`,
  `src/assets/hooks` (`hook="acme/nome"`, em `/boto-web/hooks/acme/`) e
  `src/assets/application.css` (entra no CSS do projeto; com Tailwind, com
  `@source` da pasta do kit); só valem no projeto cujo grupo
  `boto_project_<nome>` do Bundler declara a gem (`ProjectLayout#bundle_group`),
  e seletor repetido para o boot; o kit oficial é a `boto-rb-ui` (kit `:core`, prefixo `ui`): classes CSS `ui-*` em `@layer components`, tokens `--ui-*` e dois componentes, `ui-dialog` e `ui-select` (proposta 0084: o hook desenha o botão e a lista sobre o `<select>` nativo do conteúdo, que guarda opções, valor e formulário); templates `.html.erb` compilados (Prism) para JS no subconjunto
  que o navegador roda (`/` e `%` só entre inteiros, por `R.div`/`R.mod`;
  `csrf_token` lê a `<meta name="csrf-token">`), o resto vira bloco
  renderizado no servidor; `Boto::Helper` com `client def`. Snapshot assinado (HMAC-SHA256, subchave
  HKDF de `BOTO_SECRET_KEY`), ações em `POST <base>/_boto/web`, ao vivo por
  SSE em `GET <base>/_boto/web/events` (`subscribe` + `:pubsub`), runtime em
  `/boto-web/` (orçamento de 17 KB em gzip, `scripts/size.js`), imagens e
  fontes de `src/assets/` em `/boto-web/assets/:name` (proposta 0060:
  `Boto::Web::ProjectAssets`, lidas no boot, `?v=<digest>` com `immutable`,
  `nosniff` e CSP no SVG; o `asset_path` só existe no layout, que tem o
  `SCRIPT_NAME`); componentes no layout (proposta 0067: o seletor vira o
  componente com snapshot e `data-layout`, ações pelo caminho `_layout`
  que o `ChildPath` confere no layout da view; o layout lê `cookies[:nome]`
  e `csrf_token`), CSS com
  escopo por componente e Tailwind opcional (`--css tailwind`, gem
  `tailwindcss-ruby` no Gemfile do projeto). Entra no app pela
  `Boto::Web::AppExtension` (`Boto::AppExtensions`), só em projeto com a
  pasta `views`; o template carrega a gem com `require "boto/web"` no
  `config/app.rb`. Cada template vira um método de uma classe de contexto
  montada uma vez: nada de `instance_eval` ou `extend` por request.
  `app.web snapshot_ttl:, transport:` (só `:http`, reservado para o
  WebSocket). O core (`Builder#attach_view`) faz o endpoint responder HTML
  pela view a quem prefere `text/html` (JSON ao resto; erro vira a
  `Boto::Web::ErrorPage`), e `Builder#invoke` roda um endpoint no mesmo
  processo (o `:auth`, `authorize`, `rate_limit` e params dele) para o
  `call_endpoint`, o `reload` e o `source`. A view não tem `env`, `request`
  nem `principal`: o request fica no `Boto::Web::EndpointInvoker` (um por
  request), que dá `cookies`/`set_cookie`/`delete_cookie`
  (`RequestCookies`, recusa o cookie do `:sessions`), `browser`
  (`Boto::Web::Browser`: leituras e comandos `navigate`, `replace`, `back`,
  `copy`, `focus`, `scroll_to` da ação) e `state ..., store: :local |
  :session | :cookie` (`cookie: :nome` fixa o nome do cookie); `action def nome(event)` recebe um
  `Boto::View::Event`. Ações, `refresh` (vira `reload`) e SSE passam pela
  pilha do endpoint espelhado (`ViewAction`, `EventsEndpoint`, `Mirror`);
  os params do endpoint ficam assinados no snapshot; componentes com
  `subscribe` usam o stream da página (até 32). Em development e test o
  boot levanta `Boto::View::LayerError` para view ou componente que
  referencia operation, repository ou model (`Boto::ViewLayer`, no core).
  Um filho que o render do navegador
  cria sem snapshot monta pelo envelope `mount` (classe conferida pelo
  `ChildPath`, inputs coagidos; resposta `mounted` com o HTML). Nos testes,
  `View.build(value)` (com `invoker:`) monta a view e
  `Boto::Component.render(instancia)` devolve o HTML do template, sem app.
  Com `:telemetry` (proposta 0053), cada página e cada ação, `refresh`,
  `block` e `mount` têm série própria: `POST /_boto/web/<classe>#<nome>`
  (`Boto::Web::RouteLabels`, montado no boot e escrito no `boto.route` pelo
  `Dispatcher`); a aba Serviços lista as páginas (selo `page`).
- **spa** (propostas 0040 e 0041): frontend React com Vite e TypeScript
  (`Boto::Templates.frontend?`, `t.frontend true`), com `config/plugins.rb`
  (`:health` e `:telemetry, browser: {}`) e, em solution com
  `Gemfile.projects`, `Gemfile` e grupo próprios. Só referencia projetos HTTP
  (nunca library nem gateway). `boto run` sobe o Vite com proxy para as APIs
  (sem CORS no dev; o proxy põe o prefixo da ref no `path` dos cookies,
  proposta 0068); com gateway, o spa responde em `/<nome>/` com HMR. Com
  `config/plugins.rb`, o spa bota como um `Boto::App` sem endpoints, com os
  plugins na frente e `fallback: Boto::StaticSite` (o `dist/`, com a
  `<meta name="boto-telemetry">`), e o `boto deploy` o serve como um serviço;
  um spa da 0040, sem o arquivo, segue servido como arquivos. Para cada API
  referenciada, o Boto gera um
  **cliente TypeScript tipado a partir do OpenAPI** em `src/api/<ref>/`
  (`Boto::CLI::Frontend::ClientSync`, a única peça que escreve ou compara essa
  pasta): mudança de contrato quebra o build do frontend. Vue fica de fora.
- **webapi**: API REST com rotas, schemas, OpenAPI gerado e erros JSON, com
  Dockerfile para deploy.
- **microservice** (planejado para a v2): serviço chamado por outros
  serviços, com gRPC no lugar de REST/JSON. Ainda sem arquivos
  (`boto add microservice` recusa).
- **worker** (planejado para a v2): consumidor de filas sem HTTP (só health
  check), com retry e dead letter. Hoje só declara a pasta. Job em segundo
  plano não precisa dele: roda junto da API, com a `boto-rb-jobs`.
- **library**: código compartilhado entre projetos, sem banco (só projetos
  HTTP têm tabelas; o repository fica no projeto que guarda os dados).

Templates são **distribuídos como gems**. Os oficiais vêm embutidos; terceiros
podem publicar os seus (`boto templates install boto-template-graphql`).

## CLI

- `boto new <solution>` (solution vazia, com `bin/`, Gemfiles, `.dockerignore`
  e `.rubocop.yml` que herda o estilo da `boto-rb-cli`, com o RuboCop no grupo
  `development`/`test` do Gemfile; `--dev-container` gera `.devcontainer/` com a imagem
  `ruby` e, com postgres, um `compose.yaml` com o banco)
- **De qualquer pasta (proposta 0048):** o `boto` acha o `Botofile` subindo
  as pastas (`Workspace::SolutionRoot`) e roda da raiz; dentro da pasta de um
  projeto, ele é o projeto padrão; caminhos dos argumentos (`openapi -o`,
  `deploy prepare --out`) partem da pasta digitada (`invoked_from`); `new` e
  `plugin new` ficam na pasta digitada (`USES_INVOKED_DIR`). O `boto`
  instalado como gem repassa ao `bin/boto` da raiz (`Boto::CLI::Dispatch`,
  `BOTO_DISPATCHED` evita o laço). Os projetos não têm mais `bin/`
- `boto add <template> <nome> [--refs a,b] [--css tailwind]` (em solution
  nova: `Gemfile` e, no webapi, no web e no spa, `Dockerfile` do projeto; o
  spa ganha o cliente dos refs, o agente de telemetria e pede `npm install`;
  o web ganha `boto-rb-web` e, com `--css tailwind` (só nele), a
  `tailwindcss-ruby`)
- `boto bundle [args do bundler]`: regenera o `Gemfile.projects` (junta os
  Gemfiles dos projetos, recusa conflitos com arquivo e linha) e roda
  `bundle` (padrão `install`)
- `boto ref <projeto> <referencia>`
- `boto generate <schema|model|endpoint|operation|repository|migration|view|component> <projeto> <nome> [campos]`
  (model: gera model, repository e migration, só num projeto HTTP; numa
  library, worker ou spa, só o model, com a nota do projeto que guarda os
  dados; campos com `string{n}`, `decimal{p,s}`, `references`, entre aspas
  por causa do shell; `references` procura nas refs, `ref/nome:references`
  quando ambíguo, e a FK só entra se uma migration do projeto cria a tabela)
  (schema: escreve `max:` de `string{n}` e `precision:`/`scale:` de
  `decimal{p,s}`, como o model; proposta 0049)
  (repository: `--model <projeto>/<model>` para um model de uma ref)
  (migration: campos quando o nome é `create_<tabela>` ou com `--table`;
  proposta 0046)
  (endpoint: `[<verbo> <rota>]` opcional para `index`, `show`, `create`,
  `update`, `destroy` e `search`, que deduzem rota e schemas)
  (view e component: só num projeto web; `view <feature>/<action> [get
  <rota>]` gera o endpoint (se faltar, com schema e `returns`), a
  `Boto::View` e o template em `views/` e os testes; `component <nome>
  [state:tipo ...] [--source <endpoint>]` em `src/components/`, seletor
  `boto-<nome>` com hífens, template em `views/_components/`)
  (tipo `local_time` -> `Boto::LocalTime`, coluna `time`; proposta 0072)
  (tipos `attachment` no model e na migration, coluna json, e
  `"campo:file{image/png,image/jpeg}"` no schema; `storage <projeto>
  [s3|r2]` escreve o `config/storage.yml`, as linhas `app.storage` dos
  ambientes e as gems no Gemfile do projeto)
  (`oidc-login <projeto> <provedor>`: `Sessions::Start`, `Callback` e
  `Destroy` (`POST /logout`, que um formulário manda) com testes que usam um dublê do helper `oidc`; recusa projeto sem
  `boto-rb-oidc` no Gemfile, sem `:sessions` ou sem `:oidc`; o callback tem
  `code` e `error` opcionais e volta ao login interativo num
  `Boto::Oidc::InteractionRequired`; propostas 0073 e 0077)
  (`job <projeto> <nome> [campos]` e `step`, em `src/jobs/` e `src/steps/`;
  proposta 0082)
  (atalho `boto g`): gera o arquivo e o teste; `--skip-tests`, `--force`, e
  `generators tests: false` no Botofile (por projeto: `generators: { tests: }`)
- `boto graph`
- `boto run [projeto]` (sem argumento, sobe a solution inteira). `PORT` no
  `.env` do próprio projeto fixa a porta (`0` = livre); com um projeto
  `gateway`, tudo responde na porta dele, em `/<projeto>`, e cada serviço
  segue na própria porta (o `GET /` do gateway responde
  `{"status":"up","panel":"<BOTO_MANAGEMENT_URL>"}`, sem `panel` quando a
  variável falta). `PORT` sempre existe no `app.env` do projeto servido.
  Companions (`Boto::CLI::Companion.define`, descobertos em
  `boto/companions/*.rb` das gems) sobem ao lado, só com a solution inteira,
  em development e com um processo: o `:management_ui` (gem
  `boto-rb-management-ui`) na porta de `BOTO_MANAGEMENT_PORT` (3900), com o
  `BOTO_MANAGEMENT_URL` exportado aos projetos; o `Companion::Context` traz
  `solution`, `apps`, `frontends` (a configuração dos spas do Vite),
  `ports`, `gateways`, `env_name` e `host`.
  Escuta em `127.0.0.1`; `--host` ou `BOTO_HOST` trocam (o dev container usa
  `0.0.0.0` e encaminha as portas 3000 a 3004); fora do loopback em
  development, sem `BOTO_MONITOR_TOKEN`, gera um token por execução para o
  ingest do management-ui não ficar aberto na rede.
  Fora de development, `--processes N|auto` (ou `BOTO_PROCESSES`; o `auto`
  fica no menor entre os núcleos e a cota de CPU do cgroup,
  `Server::CgroupQuota`) faz fork de
  workers que dividem a porta (um worker que cai logo volta com espera
  crescente; 10 quedas seguidas param o pool); em development avisa quando o reactor fica
  bloqueado e quando há `:telemetry` sem a gem do management-ui. Conexão
  calada por `--io-timeout` (ou `BOTO_IO_TIMEOUT`, 30 s) é cortada, e um
  `streams heartbeat:` que não é menor que ele para o boot (proposta 0079;
  o resto dos limites fica no ingress). Um spa servido
  ganha um Vite (`npm run dev`, só em development com um processo), com
  `BOTO_BASE_PATH`, `BOTO_HMR_PORT` e `BOTO_PROXY` no env (com o
  management-ui, `<base>_boto` vai a `/spas/<nome>` dele); o cliente é escrito
  antes e de novo depois de cada reload, a partir dos apps já carregados.
  Num projeto web (development, um processo), grava a `BOTO_SECRET_KEY` no
  `.env.development.local` quando falta e recarrega com `.erb`, `.css` e
  `.js`
- `boto client [projeto] [--check]`: escreve o cliente TypeScript de cada spa
  (sem projeto, o `BOTO_PROJECT` ou todos), o agente `src/api/boto/telemetry.ts`,
  o leitor de SSE `src/api/boto/events.ts`, o de WebSocket
  `src/api/boto/sockets.ts` e o `public/.boto/operations.json`; `--check` sai com 1 e lista os
  arquivos desatualizados. O Botofile recusa os projetos `boto` e
  `management-ui` (`RESERVED_PROJECTS`)
- `boto test [projeto] [--affected] [--base REF]`
- `boto openapi <projeto> [-o arquivo] [--api vN]` (proposta 0062: monta o
  app com `Boot#app(start: false)`, sem subir os plugins, então ele, o
  `boto client` e o `boto check` não precisam de banco nem de segredos)
- `boto check [projeto]` (isolamento: só usa projetos referenciados;
  `Gemfile.projects` desatualizado; plugin cuja gem o projeto e suas refs não
  declaram; avisa, sem falhar, sobre `Sequel` no código e MySQL no
  `database.yml` (proposta 0071), sobre `time_zone` sem `database:` num fuso
  com horário de verão e `Boto::LocalTime` sem `time_zone` (proposta 0072),
  sobre campo obrigatório de model em coluna que aceita `NULL` (proposta 0075) e sobre
  `:telemetry` sem `BOTO_MONITOR_URL` ou com `browser: { sample: 1.0 }` em
  produção e pastas
  extras que passam a ser carregadas, proposta 0038; falha com o cliente de um spa
  desatualizado, confere as gems dos plugins de um spa com `config/plugins.rb`
  e avisa sobre endpoint `GET /` num gateway; avisa sobre cookie de endpoint
  não declarado e sobre endpoint que altera estado lendo cookie sem `:csrf`
  nem `same_site: :strict` e sobre endpoint com `form: true` num projeto com
  `:sessions` sem `:csrf` (ou com `skip :csrf`); avisa sobre endpoint com
  `events` sem `:pubsub` e sobre `:pubsub` em memória com mais de um processo
  em produção; avisa sobre `db/migrations` ou `config/database.yml` num
  projeto que não é HTTP e sobre `Gemfile.lock` dentro de um projeto; num
  projeto web, falha com view ou componente que usa operation, repository
  ou model (`view_layer`) e avisa sobre view sem endpoint espelhado ou com
  endpoint sem `get`/`query`, template órfão em `views/`, leitura do
  template que roda no servidor (arquivo e linha), `client def` fora do
  subconjunto, classe do Tailwind montada com ERB, state com nome de segredo
  e view com `subscribe` sem `:pubsub` e arquivo de `src/assets/` que não é
  servido e `input` depreciado, lista os kits de UI ativos e falha com
  `asset_path` de um nome não servido no layout (`missing_asset`) e com
  erro do registro (seletor repetido, view sem template), um arquivo por aviso em `warnings/`;
  avisa sobre cada `weakened_options` dos provedores do `:oidc`, inclusive
  `HS*` em `algorithms` (monta o
  plugin sem `start`) e sobre `<form>` cuja action é a rota de login
  (`/login...`, barrado pelo `form-action 'self'`); a configuração de
  produção é avaliada pela `Workspace::ProductionConfig`, que completa uma
  chave do `plugin.env.fetch` ausente com os `.env` de development do
  projeto e da raiz e avisa quais chaves vieram deles (proposta 0078);
  avisa sobre `:sessions` sem `expire_after` nem `max_age`, `:rate_limit`
  em memória, `:signature` sem `tolerance:` e `:jwt` sem `issuer:` ou
  `audience:` (proposta 0079); avisa sobre job sem `plugin.use :jobs`, job de
  outro projeto enfileirado aqui e filas com mais vagas que o pool de
  produção (proposta 0082);
  avisa sobre `config/master.key` que o git não ignora e credentials que a
  chave local não abre; falha com `config/storage.yml` em library ou spa,
  estrutura ou `Mirror` inválidos, tipo de serviço sem a gem declarada e
  `app.storage` fora do arquivo, e avisa sobre `storage.yml` sem
  `app.storage`, model com `Boto::Attachment` sem storage, produção em
  `Disk`/`Memory`, `root` que o git não ignora e chave de acesso literal)
- `boto console [projeto]` (IRB com a solution, ou o projeto e suas refs)
- `boto credentials edit|show [projeto]` (proposta 0055: decifra num
  temporário 0600 fora da solution, abre `$VISUAL`/`$EDITOR`, valida o YAML
  e oferece reabrir; o primeiro `edit` cria `config/master.key` com 0600)
- `boto deploy prepare <projeto> --out DIR` (solution reduzida: fecho de
  refs, Botofile só com ele, gems só desses grupos; um gateway ou um spa vai
  sozinho, sem as refs, e o spa leva o `src/api/` fresco; nunca copia
  `*.key`, `storage/` nem o `root` de um `Disk`) e `boto deploy`
  (sobe o único projeto HTTP ou spa em produção: `0.0.0.0`, `PORT` do
  ambiente, sem reload, um processo por núcleo por padrão, proposta 0031;
  recusa um projeto web sem `BOTO_SECRET_KEY` e sem credentials);
  `deploy prepare management-ui` gera a solution sem projetos e
  `BOTO_PROJECT=management-ui boto deploy` serve o `Boto::ManagementUi::App`
- `BOTO_PROJECT`: projeto padrão de `run`, `test`, `check`, `openapi`, `db`,
  `generate`, `console` e `deploy prepare`; o explícito vence, depois o da
  pasta atual e por último a variável (propostas 0030 e 0048)
- `boto db migrate|rollback|status [projeto]` (gem `boto-rb-data`; banco em
  `config/database.yml`, o `:database` liga sozinho; `database` e `ids` no
  Botofile, SQLite por padrão; só projetos HTTP: migrations de uma library
  saem numa nota e o `migrate <library>` recusa)
- `boto job list|status|retry|run|prune [projeto]` (proposta 0082; `run <job>
  [campo=valor ...] [--again]` executa no próprio comando)
- `boto templates list | install <gem>`
- `boto plugin new <gem> [--plugin nome] [--template nome] [--ui nome
  [--prefix p]]` (gera uma gem que estende o Boto; o template vai em
  `lib/boto/templates/<nome>/template.rb`, declarado com
  `Boto::Template.define` e descoberto nas gems do bundle; `--ui` gera um
  kit de UI com um `button` de exemplo e dependência da `boto-rb-web`)

## Estrutura de pastas

### Solution (gerada pelo `boto new`)
```
loja/
├── Botofile
├── Gemfile              # do usuário: framework, ferramentas, grupo test; carrega o Gemfile.projects
├── Gemfile.projects     # gerado pelo `boto bundle`; nunca editado
├── Gemfile.lock         # um só para a solution
├── .ruby-version
├── .dockerignore
├── .rubocop.yml         # herda o estilo da boto-rb-cli
├── bin/                 # boto, setup, console, dev
├── apps/                # projetos webapi, microservice, web e spa
├── libs/                # projetos library
└── workers/             # projetos worker
```

As pastas `apps/`, `libs/` e `workers/` não vêm vazias no `boto new`: cada uma
nasce no primeiro `boto add` de um projeto daquele tipo. Não existe
`services/`; um projeto HTTP ainda em `services/` é recusado com o `git mv`
que o move para `apps/`.

### Projeto (template webapi)
```
apps/pedidos/
├── Gemfile              # gems externas do projeto; depois de mudar, `boto bundle`
├── Dockerfile           # build a partir da raiz; do usuário depois de gerado
├── config/
│   ├── storage.yml      # serviços de arquivos (proposta 0070); liga o :storage
│   ├── app.rb           # Boto.configure: api_version, middleware, uploads (todos os ambientes)
│   ├── plugins.rb       # Boto::Plugin.configure: plugins, na ordem em que rodam
│   ├── environments/    # <env>/app.rb e <env>/plugins.rb: mudam opções ou removem
│   ├── database.yml     # conexão por ambiente (ERB com env e credentials do projeto): url e/ou campos, pool, opções do PostgreSQL; liga o :database
│   ├── credentials.yml.enc # segredos criptografados (proposta 0055); vai para o git e a imagem
│   └── master.key       # a chave (ou BOTO_MASTER_KEY); fora do git e da imagem (*.key)
├── .env*                # variáveis do projeto (só no app.env dele); fora do git
├── src/                 # o código (proposta 0048); raiz do namespace
│   ├── endpoints/       # um endpoint por classe
│   ├── middlewares/     # Boto::Middleware do projeto
│   ├── schemas/         # contratos de entrada/saída
│   ├── operations/      # regras de negócio: subclasses de Boto::Operation, .call devolve Result
│   ├── models/          # Boto::Model (tipados, estritos, belongs_to/has_many)
│   ├── repositories/    # Boto::Repository (gem boto-rb-data)
│   └── jobs/            # Boto::Job (gem boto-rb-jobs); em lote, também steps/, readers/, processors/, writers/
├── db/migrations/       # Boto::Migration.define (validadas antes de rodar)
└── test/                # espelha o src/ sem o nome (test/models/...)
```

Sem `src/`, o layout plano (as pastas de código no topo) segue valendo, sem
aviso. `src/` com uma pasta de código no topo levanta `Boto::MixedLayoutError`
no boot e no CLI. O `src/` de um spa (frontend) nunca entra nessa regra.

### Variações por template
- **worker**: `jobs/` no lugar de `endpoints/`.
- **library**: só `src/schemas/`, `src/operations/` e `src/models/`.
- **web** (proposta 0058): a página é um endpoint comum,
  `src/endpoints/<feature>/<action>.rb` (`Painel::Orders::Index <
  Boto::Endpoint`, com `returns`), e a view no espelho
  `src/views/<feature>/<action>.rb` (`Painel::Views::Orders::Index <
  Boto::View`) ao lado do template `.html.erb` (e do `.css`); cadeia
  repository -> operation -> endpoint -> view, a view nunca passa do
  endpoint. Componentes em
  `src/components/` (`Painel::Components::...`, seletor `boto-<nome>`) com o
  template em `src/views/_components/`; `src/views/_layouts/` (com
  `boto_head` e `yield`). Os `.rb` de `views/` carregam sob
  `<Projeto>::Views`; view sem endpoint espelhado, sem template ou com
  endpoint em `endpoints/vN/` não sobe. `src/helpers/`,
  `src/assets/application.css`, `src/assets/hooks/` e as imagens e fontes
  no primeiro nível de `src/assets/`; o CSS gerado fica em
  `tmp/boto-web/` (ignorado pelo `.gitignore` do projeto).
- **spa**: `package.json`, `vite.config.ts`, `tsconfig.json` (com
  `tsconfig.app.json` e `tsconfig.node.json`), `index.html`,
  `src/` (com `src/api/<ref>/` e `src/api/boto/`, gerados, nunca editados à
  mão), `public/.boto/operations.json`, `config/plugins.rb`, `Gemfile` (em
  solution com `Gemfile.projects`) e `Dockerfile` (estágio Node com
  `npm ci` e `npm run build`); sem pastas Ruby de código.

### Regra de namespace
Todo projeto tem **namespace próprio derivado do nome** (`pedidos` ->
`Pedidos::`). O Zeitwerk carrega cada projeto sob seu namespace. Isso evita
colisões quando a solution roda num único processo (modo dev) e reforça o
isolamento: um projeto só enxerga o namespace dos projetos que referencia
(`pedidos` usa `Dominio::` porque referencia `dominio`).

### Pastas livres (proposta 0038)
A estrutura acima é a padrão (o `boto add` a cria), não a única:

- **Pastas padrão e as de `paths:`** são raiz do namespace (`src/models/order.rb`
  -> `Pedidos::Order`), exceto a de middlewares, que carrega sob
  `Pedidos::Middlewares` (proposta 0039; o arquivo com outro nome falha no
  boot). O Botofile declara o `paths:`, por exemplo
  `project "pedidos", template: :webapi, paths: { models: "domain/models" }`,
  com as chaves `endpoints`, `middlewares`, `operations`, `models`,
  `repositories`, `schemas`, `migrations` e `ignore`, sempre relativas à pasta
  do projeto (num projeto com `src/`, `src/domain/models`).
- **Qualquer outra pasta com `.rb`** do `source_root` (`src/`, ou o projeto
  no layout plano) vira namespace com o próprio nome
  (`src/utils/money.rb` -> `Pedidos::Utils::Money`).
- **Nunca carregadas:** as reservadas (`Boto::Project::RESERVED_DIRS`), as de
  `ignore:`, as com ponto e os `.rb` soltos na raiz (do projeto e do `src/`).
- **`Boto::ProjectLayout`** responde onde fica cada coisa (`src?`,
  `source_root`, `folder`, `test_folder`, `mixed_folders`). O loader, o
  isolamento, o `boto g`, o `boto db`, o reload e o `boto check` (que avisa
  sobre as pastas extras) a usam.

### Repositório do próprio Boto
```
boto/
├── gems/
│   ├── boto-rb/          # core (o nome `boto` já existe no RubyGems)
│   ├── boto-rb-cli/      # inclui templates/ oficiais
│   ├── boto-rb-security/ # plugins de segurança (hosts, cors, auth, rate_limit...)
│   ├── boto-rb-redis/    # stores Redis do rate_limit e do pub/sub
│   ├── boto-rb-swaggerui/ # plugin :swagger_ui (Swagger UI embutido)
│   ├── boto-rb-scalar/   # plugin :scalar (Scalar embutido, alternativa ao Swagger UI)
│   ├── boto-rb-data/     # Boto::Repository, :database, migrations e a camada de banco Boto::Orm: pool, SQLite e PostgreSQL, query builder, DDL
│   ├── boto-rb-storage/  # plugin :storage, config/storage.yml, Disk, Memory, Mirror, URLs assinadas
│   ├── boto-rb-storage-s3/ # serviços S3 e R2 do storage (aws-sdk-s3)
│   ├── boto-rb-telemetry/ # plugin :telemetry (agente do monitor e log JSON)
│   ├── boto-rb-management-ui/ # painel e monitor (companion do boto run; serviço próprio em produção)
│   ├── boto-rb-web/      # views com estado do template web (runtime JS em assets/boto-web/, e2e em test/e2e/)
│   ├── boto-rb-ui/       # kit de UI oficial: classes ui-*, ui-dialog e ui-select (sobre a boto-rb-web)
│   ├── boto-rb-oauth2/   # cliente OAuth 2.0: HttpClient (Async), autorização com PKCE, Profile, :oauth2_clients, FakeServer
│   ├── boto-rb-oidc/     # plugin :oidc e helper oidc, estratégia :oidc do :auth, discovery, JWKS, id_token, FakeProvider
│   ├── boto-rb-jobs/     # plugin :jobs, Boto::Job, fila no banco do projeto, horário fixo e lotes retomáveis
│   └── boto-rb-gateway/  # template gateway e plugin :gateway (só roteia, em development)
├── benchmarks/          # Boto x Roda x Sinatra; orm/: boto-rb-data x Sequel x ActiveRecord (suíte própria, fora da CI)
├── docs/                # proposals/ (APIs revisadas), plans/ (planos de execução) e audits/
├── examples/            # solutions completas (store, taskboard, clinic-api, kitchen, helpdesk), com smoke na CI (veja `.claude/rules/examples.md`)
└── site/                # site de documentação (Jekyll, en na raiz e pt-BR/), publicado no GitHub Pages a cada push na `main` em `site/` e a cada tag `v*`
```

## Core do framework

- **HTTP: Rack 3 é o contrato.** O Boto fala apenas Rack; o servidor é uma
  peça trocável (adaptador `Boto::Server` e Puma como alternativa: planejados).
- **Servidor padrão: Falcon** (async/fibers).
- **Async por padrão:** cada request roda numa fiber e todo IO cede a vez, sem
  `async`/`await`. `concurrently(-> { a }, -> { b })` (em endpoint, operation,
  middleware, ou `Boto.concurrently`) é o `Promise.all`: devolve na ordem,
  levanta o primeiro erro pela ordem, `timeout:`, sequencial sem scheduler
  (testes) e proibido dentro de `transaction`. Em produção, N processos por
  fork (`Boto::CLI::Server::WorkerPool`): conexões abrem no `start` de cada worker,
  nunca antes do fork. Nada pode bloquear o reactor.
- **Não construir servidor HTTP próprio** por enquanto. Só reavaliar se
  benchmarks mostrarem o Falcon como gargalo medido.
- Roteador radix compilado no boot, mínimo de alocação por request.
- Schemas declarados uma vez: validam entrada, serializam saída, geram OpenAPI.
- **Decimais** (proposta 0049): `field`/`param` `BigDecimal` com
  `precision:`/`scale:` (`Boto::Types::DecimalDigits`) dão 422 com casas ou
  dígitos a mais, sem arredondar; o OpenAPI ganha `pattern`,
  `x-boto-precision` e `x-boto-scale`. O `Boto::Model` confere as mesmas
  opções, além de moldar a coluna.
- **Fuso horário** (proposta 0072; dependência `tzinfo`):
  `time_zone "America/Sao_Paulo", database: "UTC"` no Botofile (da
  solution, nunca do projeto; sem `database:` o banco grava no fuso da
  aplicação; sem a linha, UTC). O `Boot` define `Boto::TimeZone.application`
  e `Boto.database_time_zone` antes de carregar os projetos; `Time.zone`
  (prepend no singleton do `Time`, `ConflictError` se outra gem já o define)
  devolve `Boto::TimeZone.current`, que o `Boto::TimeZone.use` troca por fiber
  nos testes. O tipo `Boto::LocalTime` (param, schema, model) aceita hora
  sem offset no fuso, converte e responde com o offset dele
  (`x-boto-time-zone` no OpenAPI; hora inexistente é 422); o `Time` segue
  estrito. `TimeZone#at`/`#local` guardam o período de offset atual e só
  chamam o `tzinfo` perto de uma transição (alocação ≤ `Time` + 1). A
  `Boto::Orm` grava no `time_zone:` do `connect` (o `:database` passa o fuso
  de gravação) e lê os `Time` em UTC; com fuso não UTC, os timestamps
  implícitos do model viram `Boto::LocalTime`.
- **Redirect** (proposta 0065): `redirects` na classe e `redirect_to(path,
  status: 303)` no `call` (`302`, `303`, `307`, `308`; só caminho do mesmo
  site, com o `SCRIPT_NAME` no `Location` e os `Set-Cookie` do endpoint; sem
  `redirects`, levanta em development e test). O OpenAPI ganha o `303` com
  `x-boto-redirect`; `call_endpoint`/`Builder#invoke` recebem um
  `Boto::Endpoint::Redirect` sem seguir; o cliente TypeScript devolve
  `{ redirect }` (`null` no navegador, que esconde o `Location`). Para fora
  do site, só um objeto com `boto_redirect_location` (o
  `Boto::OAuth2::ExternalUrl`), mandado sem o `SCRIPT_NAME`; uma String
  externa segue recusada. Num `POST`/`PUT`/`PATCH`/`DELETE` que prefere
  HTML, o redirect para fora vira a página de saída (`Boto::App::ExitPage`:
  200 com `meta refresh` e link, `no-store`), porque o `form-action 'self'`
  também confere o redirect de um formulário (proposta 0078).
- **Formulário HTML** (proposta 0066): `body Schema, form: true` aceita
  `application/x-www-form-urlencoded` além de JSON (`Boto::FormBody`, mesma
  coerção e 422, 400 malformado, 413 acima de 1 MiB), reaproveita o
  `rack.request.form_hash` que o `:csrf` já leu e é recusado com `FormFile`;
  o OpenAPI lista os dois tipos e o cliente TypeScript segue em JSON. Caixa
  de seleção: `Boto::Boolean` com `required: false`.
- **Upload**: campo `Boto::FormFile` (só no primeiro nível do schema do
  `body`) faz o endpoint aceitar `multipart/form-data`. `types:` obrigatório,
  conferido pelo tipo detectado nos bytes (gem `marcel`); `max:` em bytes;
  `app.uploads max_size:` (10 MiB), `app.file_type` e `app.file_types` no
  `config/app.rb`.
- **Armazenamento** (proposta 0070; gem `boto-rb-storage`, S3 e
  R2 na `boto-rb-storage-s3`): `config/storage.yml` declara serviços com
  nome (`Disk`, `Memory`, `Mirror`, `S3`, `R2` ou outro que uma gem
  registra com `Boto::Storage::Service.register`; ERB do
  `Boto::YamlConfig`, com `env`, `credentials` e `env_name`) e liga o
  plugin `:storage` sozinho; `app.storage :nome` (core, chega ao plugin por
  `Boto::Plugin#app_storage`) escolhe o padrão do ambiente. `storage` e
  `storage(:nome)` em endpoint, operation e middleware dão um
  `Boto::Storage::Handle` (`put` de `FormFile` ou IO, `open`, `read`,
  `exist?`, `delete`, `url(expires_in:, disposition:)`; `put`/`delete`
  recusados em `transaction`); o `put` devolve um `Boto::Attachment` (core,
  imutável, com o nome do serviço), campo de model numa coluna json, recusado
  no `Boto::Schema`. O padrão e os mirrors dele são montados no boot
  (`Registry`); os outros no primeiro uso. Serviços sem `signed_url` (Disk,
  Memory) têm URLs assinadas pelo app (`SignedUrl`, HMAC da subchave
  `:storage`) e servidas pelo `FileServer` em `/_boto/storage` (opção
  `path`), com `nosniff`, CSP `sandbox` e `inline` só para tipos seguros;
  sem eles, o plugin fica fora da pilha. Nos testes,
  `Boto::Storage.for(:projeto)`.
- **Server-sent events** (propostas 0043 e 0044):
  - **No endpoint:** `events status: StatusSchema, item: ItemSchema` (recusa
    `returns`, `body` e `status`); `subscribe(*canais)` antes de ler o
    snapshot e `stream(subs) { |events| }` com `events.emit(:nome, dado, id:)`,
    `events.forward(sub, after:)`, `events.close(reconnect:)` e `last_id`;
    `boto.end` é o evento reservado de fim.
  - **Pub/sub:** `publish(canal, evento, dado, id:)` e `subscribe` em
    endpoint, operation e middleware; plugin `:pubsub` (core, `store:`,
    `on_publish_error:`) com `Boto::PubSub::MemoryStore` compartilhado pela
    solution num processo, ou `Boto::Redis::PubSubStore` (`boto-rb-redis`)
    para vários processos; health check `pubsub`. O `publish` recusa
    rodar dentro de `transaction`; nos testes, `Repository.test_transaction`
    (proposta 0061) isola com rollback e marca a fiber com
    `Boto::Concurrency::TEST_TRANSACTION`, que o `publish` aceita e o
    `concurrently` recusa.
- **WebSocket** (proposta 0080; dependência `protocol-websocket`, só o `Framer`
  e os frames; `Boto::WebSocket`):
  - **No endpoint:** `socket receives: { nome: Schema }, sends: { ... }` num
    `get` (recusa `returns`, `body`, `status` e `events`) e
    `connect(*subs) { |socket| }` com `socket.each` (mensagens validadas; a
    inválida vira `boto.error`), `emit`, `relay` (em segundo plano),
    `close(reconnect: false)` (`true` fecha com 1001).
    Texto JSON `{event, data, id}`. Um laço que emite sem esperar segura o
    reactor.
  - **Ordem:** origem (403, sempre, no core) -> token do subprotocolo
    `boto.bearer.<base64url>` vira `Authorization` -> `:auth` -> params ->
    `rate_limit`/`authorize` -> `call` -> handshake (426) -> vaga (503/429)
    -> 101 pelo `rack.protocol` do Rack 3, sem hijack. Montada no boot
    (`WebSocket::Entrance`), sem custo para os outros endpoints.
  - **Limites:** `app.sockets origins:, max_message_size:,
    messages_per_second:` (freia a leitura até a próxima janela; 1008 só com 10
    vezes isso em frames); o resto vem do `app.streams`, e as vagas, o drain e
    o observer da telemetria são os do SSE. Cada conexão tem a fiber do
    heartbeat e uma por `relay` (~240 KiB parada).
  - **Fechamento:** 1000, 1002, 1003, 1007, 1008 e 1009 param o cliente; 1001,
    1011 e 1013 reconectam (timeout ou queda do cliente é 1001). A
    `Connection` descarta a entrada por até 1 s antes de fechar o TCP: bytes
    por ler gerariam um RST que apaga o código.
  - **No bloco (vale também para o SSE):** toda inscrição que o endpoint abre
    fecha com a conexão (`Stream::Pending#live_subscriptions`); o erro vai ao
    log com backtrace e ao observer (`failed`), e o `:telemetry` o agrupa sem
    `trace_id`.
  - **OpenAPI, cliente e testes:** resposta `101` com `x-boto-socket`; o
    cliente TypeScript ganha `operation.connect(params, handlers)` sobre o
    `src/api/boto/sockets.ts` (o Vite do spa precisa de `ws: true` e
    `rewriteWsOrigin: true`); `Boto::WebSocket::TestSocket` roda o bloco sem
    servidor.
- **Banco** (proposta 0071): a `boto-rb-data` traz a camada
  `Boto::Orm` dentro dela (sem Sequel; só SQLite e PostgreSQL, MySQL recusado no boot,
  no Botofile e no `boto new`). No Repository, `query` devolve um builder
  imutável (`Boto::Orm::Query`: `where`, `order`, `limit`, `query[:col]`,
  `distinct`, `includes`, `group`/`having` (com `query[:col].sum` e os
  outros agregados) e os joins `joins`/`left_joins`/`right_joins`/
  `full_joins`/`cross_joins` (pela relação no Repository, com `as:`/`on:` e
  `query[:apelido, :col]`; `Boto::Orm::Unsupported` no SQLite antes da 3.39);
  finais `all`, `first`, `last`, `count`, `values`, `sum`, `average`,
  `minimum`, `maximum`, `exists?`, `delete`, `update`; sem bloco; proposta
  0075),
  os métodos próprios são escritos sem `self.` (uma instância congelada por
  Repository, repassada pela classe) e `transaction` só aceita `isolation:`
  e `savepoint:`, com `after_commit`/`after_rollback`. Escrita em lote
  (proposta 0075): `insert_many`, `update_many`, `delete_many`, `upsert` e
  `upsert_many` (`unique_by:` conferido contra os índices,
  `UnknownUniqueIndex`), em lotes pelo `max_binds` do dialeto. O `update`
  grava só as colunas pedidas e a leitura monta o model pelo
  `Boto::Model.restore`, conferindo só o que o banco não garante (por isso
  um model não pode redefinir `initialize`); o pool atende na ordem de
  chegada; no PostgreSQL, cada conexão prepara o SQL que roda pela segunda
  vez (até 256, LRU; `prepared_statements: false` no `database.yml` ou no
  `Boto::Orm.connect` desliga; proposta 0076). `repository :nome` e `repositories :a, :b` em operation,
  endpoint e middleware dão um método privado com o nome curto, resolvido no
  boot (`UnknownRepository`, `NameConflict`). Fora de um Repository,
  `Boto::Database::Connections.for` devolve o `Boto::Orm::Pool`
  (`pool.query`, `select`, `execute`, `instrument`). Benchmark em
  `benchmarks/results/2026-12-11-orm.md` e a suíte `benchmarks/orm/`.
  - **Limites:** `app.streams heartbeat:, max_duration:, max_connections:,
    max_per_client:, queue_size:` no `config/app.rb`; 503 (limite, drain) ou
    429 (por principal ou IP do cliente), com `Retry-After`. No shutdown,
    `app.drain!` recusa novos e fecha os abertos; `Server#drain` espera e corta
    os que sobram.
  - **OpenAPI e cliente:** resposta `text/event-stream` com `x-boto-events`;
    o cliente TypeScript ganha `operation.subscribe(params, handlers)` sobre o
    `src/api/boto/events.ts` (reconecta com `Last-Event-ID`).
- **Jobs** (proposta 0082; gem `boto-rb-jobs`; guia em `site/guide/jobs.md`):
  - **Fila** no banco do próprio projeto (tabelas `boto_job*`, exige o
    `:database`), entrega pelo menos uma vez. `Boto::Job` com `queue`,
    `param`, `retry_on`, `discard_on` e `perform`; `perform_later` grava na
    transação de quem chama.
  - **Execução:** `plugin.use :jobs, queues: { default: 5 }, processes:,
    schedule:, panel_actions:`; o número é o limite de jobs ao mesmo tempo da
    fila em cada processo. Em development roda no processo da API; no `boto
    deploy`, em processos próprios ao lado dos workers web
    (`Server::JobsProcess`): um job preso na CPU não atrasa a API.
  - **Morte do processo:** heartbeat a cada 30 s; sem ele por 5 min, o job
    volta à fila, e na terceira morte falha. Toda escrita confere o `owner`.
  - **Lote:** `step` com `chunk`, `reader`, `processor` e `writer`; o chunk e o
    checkpoint são gravados na mesma transação, e ele retoma do último salvo.
  - **Painel:** a aba Jobs vem da chave `jobs` do lote da telemetria. Repetir e
    Apagar são pedidos que o projeto busca na resposta do `/ingest`; o painel
    nunca chama o projeto. `panel_actions` só vem ligado em development.
- **Um endpoint por classe**, herdando de
  `Boto::Endpoint`. Cada classe declara rota, params tipados e schema de
  retorno; a lógica fica em `call`, com os params injetados como keyword args.
  ```ruby
  # apps/pedidos/endpoints/users/show.rb
  class Pedidos::Users::Show < Boto::Endpoint
    get "/users/:id"
    param :id, Integer
    returns UserSchema

    def call(id:)
      Users.find(id) or not_found
    end
  end
  ```
- **Verbos**: `get`, `post`, `put`, `patch`, `delete` e `query`. O `query`
  corresponde ao método HTTP QUERY, que é seguro e idempotente como o GET,
  mas leva a consulta no corpo, com `body Schema`. Ele serve para buscas que
  não cabem na query string. `HEAD` continua respondendo a partir do `get`.
  ```ruby
  class Pedidos::Users::Search < Boto::Endpoint
    query "/users/search"
    body UserFilterSchema
    returns [UserSchema]

    def call(body:) = Users.search(body)
  end
  ```
- **Versões da API**: `endpoints/vN/` responde em `/vN/...` (a rota declarada
  não leva o prefixo); `app.api_version :v1, deprecated: true, sunset:` marca a
  obsoleta (headers `Deprecation`/`Sunset`); `/openapi/vN.json` por versão.
- **Descoberta automática**: tudo em `endpoints/` é carregado via Zeitwerk e as
  rotas são registradas sozinhas, sem arquivo de rotas central. A pasta espelha
  o namespace, sempre sob o namespace do projeto
  (`apps/pedidos/endpoints/users/show.rb` -> `Pedidos::Users::Show`).
- **Plugins no nível do projeto**, nunca dentro dos endpoints. Núcleo mínimo;
  telemetria, auth, CORS etc. são plugins, declarados em `config/plugins.rb`
  na ordem em que rodam (proposta 0034). `app.use` e
  `config/environments/<env>.rb` saíram na 1.0 (proposta 0054): param o boot
  com `Boto::Configuration::RemovedError`, que diz para onde mover; à mão, a
  `Configuration` declara com `declare_plugin`.
  ```ruby
  # apps/pedidos/config/plugins.rb
  Boto::Plugin.configure do |plugin|
    plugin.use :health
    plugin.use :cors, origins: %w[https://painel.loja.com]
    plugin.use :auth, strategy: :jwt
  end

  # apps/pedidos/config/environments/development/plugins.rb
  Boto::Plugin.configure do |plugin|
    plugin.use :auth, strategy: :bearer, tokens: %w[dev-token] # mescla e mantém a posição
    plugin.remove :rate_limit
  end
  ```
- Um endpoint pode abrir mão de um plugin do projeto quando necessário
  (ex.: `skip :auth` em health check ou login).
- **Middleware Rack** (proposta 0059): `plugin.rack Classe, *args, **opts,
  &bloco` no `config/plugins.rb` liga qualquer middleware Rack 3
  (`Boto::Plugin::RackMiddleware`, sempre global, sem `skip`), construído uma
  vez no boot pela `Plugin::Stack`, na posição da linha. A classe é a chave:
  o ambiente troca todos os argumentos e mantém a posição, `plugin.remove
  Classe` tira, repetida no mesmo arquivo para o boot. Erro passa pela
  `ErrorBoundary`; com `:telemetry` antes, span `plugin` com o nome da classe
  (tempo interno no estado da fiber). `app.middleware` segue só com
  `Boto::Middleware`.
- **Middlewares do projeto**: código próprio em volta do request, fora do
  formato de plugin. Subclasse de `Boto::Middleware` em `middlewares/`
  (`Pedidos::Middlewares::RequestId`), com
  `call(env)` que segue com `call_next(env)` (`next` é palavra reservada) e
  devolve a tripla Rack; `request(env)` dá um `Rack::Request`; opções no
  `configure` privado, validadas no boot. `app.middleware [A, B]` (só Array,
  roda na ordem do array, depois dos plugins globais e antes do roteamento) ou
  `middleware A, **opções` no endpoint (depois de auth/rate_limit). As cadeias
  são montadas no boot; sem middleware, o caminho do request não muda.
- **Fronteiras de erro**: cada camada (plugin, middleware, roteador, execução
  do endpoint) responde os erros levantados dentro dela via
  `Boto::ErrorBoundary`, com o `error_response` do `App` (`Boto::Error` ->
  resposta própria; resto -> 500 logado uma vez). Quem chama o próximo
  (`app.call` no plugin, `call_next` no middleware) sempre recebe a tripla.
- Endpoints são testados chamando `call` direto, sem subir servidor.
- **Cookies no endpoint** (proposta 0057): `cookie :nome` (lido) e
  `sets_cookie :nome, path:, domain:, same_site:, http_only:, secure:`
  (gravado, opções conferidas no boot); `get_cookie`, `set_cookie(nome,
  valor, expires:, max_age:)` e `delete_cookie` (`Boto::Endpoint::Cookies`),
  com `http_only`, `lax` e `secure` fora de development por padrão, e o
  `path` com o `SCRIPT_NAME` na frente (proposta 0068); recusa o
  cookie do `:sessions`, levanta com cookie não declarado em development e
  test, e o `Set-Cookie` vai também na resposta de erro. No OpenAPI,
  `in: cookie`, `Set-Cookie` e `x-boto-cookies`; o cliente TypeScript não
  pede o cookie como argumento.
- **Telemetria e monitor** (proposta 0036, sem OpenTelemetry): `plugin.use
  :telemetry` (gem `boto-rb-telemetry`), de preferência logo depois do
  `:health`, é um agente que mede requests por rota e status, operations,
  erros agrupados por classe e linha, traces amostrados (com spans de SQL
  pelo `Boto::Database::QueryHook`) e runtime (CPU, memória, GC, pool), com
  séries pré-alocadas a partir de `App#route_labels` (endpoints, páginas,
  rotas cruas e os rótulos que uma extensão declara com `Builder#label`;
  sem alocar por request) e uma linha JSON de log por
  request. Opções: `filter:`, `log:`, `sample:`, `slow:`. Manda um lote por
  worker a cada intervalo a `<BOTO_MONITOR_URL>/ingest` (com
  `BOTO_MONITOR_TOKEN`); em development entrega no mesmo processo
  (`Delivery::InProcess`). Quem recebe é o management-ui (proposta 0047,
  gem `boto-rb-management-ui`, `Boto::ManagementUi::App`): painel em `/`
  com abas só do que existe (Serviços sempre; Gateway com projeto gateway;
  Monitor com `:telemetry`; N+1 com `:database`; as do spa com `browser:`,
  em `Tabs`). Em development guarda em memória; em produção é um serviço
  próprio, lê só o env (`Setup`: `BOTO_MONITOR_TOKEN`, `DATABASE_URL`,
  `BOTO_MANAGEMENT_USERS` obrigatórias; `BOTO_MONITOR_RETENTION` e
  `BOTO_MONITOR_PUBLIC_INGEST`), guarda no banco (SQLite ou Postgres,
  tabelas `boto_monitor_*` aplicadas sozinhas), recusa (403) um lote
  repassado por proxy público e põe tudo menos `/ingest` atrás de Basic
  auth com hashes scrypt (`PasswordAuth`). O gateway não tem mais painel
  nem monitor.
  Proposta 0037:
  - **Spans de plugin:** tempo próprio de cada plugin depois do `:telemetry`,
    pelo gancho `wrap_plugin(plugin, app)` do core.
  - **Spans `http`:** chamadas de saída por `Net::HTTP` e `Async::HTTP`, com
    o `traceparent`. `http:` e `propagate:` (`:all`, `:none` ou hosts)
    controlam; um pai `sampled` guarda o trace do filho (motivo `parent`).
  - **N+1:** a mesma consulta normalizada `n_plus_one:` vezes (5) num
    request, contada em todo request e também nas fibers do `concurrently`.
  - **No painel:** aba N+1, selo nas rotas e o trace do serviço chamado
    aninhado sob o span `http`. Alertas ficam para a v2.
  - **Streams SSE:** o agente é o `App#stream_observer`
    (`Metrics::Streams`: abertos, retomados, recusas e fechamentos por motivo,
    duração, eventos), manda a chave `streams` no lote; o management-ui guarda em
    `boto_monitor_streams` e o painel mostra a seção Streams e o selo `stream`.
  Proposta 0041 (telemetria do frontend):
  - **No navegador:** o `src/api/boto/telemetry.ts` gerado (`startTelemetry()`
    no `main.tsx`, `setRoute()`) manda Web Vitals (`web-vitals`), erros de JS
    e a latência de cada chamada do cliente gerado (com `traceparent`) por
    `sendBeacon` ao `POST <base>_boto/rum` do próprio servidor do spa,
    ligado por `:telemetry, browser: { sample:, trace_sample:, routes: }` e
    configurado pela `<meta>`.
  - **No servidor do spa:** `Boto::Telemetry::Browser::Receiver` (origem,
    tamanho, limite por IP pelo `Boto::ClientIp` do `:rate_limit` (sem ele,
    as redes privadas contam como proxies), máscara de
    token, e-mail e números longos, só operações do `operations.json`) e
    `Browser::Collector` (séries `pages` e `browser_calls`, erros por
    fingerprint; as fronteiras dos vitals, com os limites oficiais, ficam em
    `Boto::WebVitals`, no core, lidas pelo agente e pelo management-ui). Em
    development, o proxy do Vite leva `<base>_boto/rum` e
    `<base>_boto/telemetry.json` ao management-ui (`/spas/<nome>/...`,
    `ManagementUi::Spas`), e o agente, sem `<meta>`, busca o `telemetry.json`
    (`startTelemetry()` é `async`).
  - **No painel:** o spa tem Páginas (p75 com selos e ⓘ), Erros de JS, APIs
    (p95 no navegador e no serviço, casado pelo `operationId` que o agente
    grava nas séries de rota), Traces e Runtime. Um teste de contrato no
    management-ui monta o lote com o agente real.
- **OpenAPI em produção**: sem plugin, `/openapi.json` só existe em
  development. `plugin.use :openapi` (core) serve o documento em qualquer
  ambiente (`path:`, `version:`, `auth:`), protegido pelo `:auth` do projeto
  por padrão. `plugin.use :swagger_ui` (gem `boto-rb-swaggerui`) serve a UI em
  `/docs`, com os arquivos embutidos na gem, sem CDN.

## Segurança

Cada proteção é um **plugin ligado no projeto** (`config/plugins.rb`); endpoints
só declaram exceções (`skip`) ou exigências específicas (`authenticate`).

- **Padrões por template:**
  - `web` (cookies/formulários): `:health`, `:hosts`, `:secure_headers`,
    `:sessions` e `:csrf`, nessa ordem (a mesma da ordem fixa anterior à 0.26).
  - `webapi`/`microservice` (stateless com token): `:auth`, `:cors`,
    `:rate_limit`. Sem CSRF (o ataque depende de cookies enviados
    automaticamente; APIs com bearer token não usam isso).
- **Equivalentes ao Rails:**
  - `protect_from_forgery` -> `:csrf`: plugin de endpoint (como o `:auth`),
    exige o `:sessions` antes; token por sessão, mascarado, no header
    `X-CSRF-Token` ou no campo `authenticity_token`, validado em todo método
    que altera estado, mais checagem do header `Origin`. Sessão sem token
    (nova, expirada, limpa) recebe o 403 com `x-boto-csrf: session`, e o
    runtime da `boto-rb-web` recarrega a página (só se ela tem mais de 10 s;
    proposta 0078). As ações em
    `/_boto/web` passam pela pilha da view, então valem para elas.
  - `http_basic_authenticate_with` -> `:auth, strategy: :basic`;
    `authenticate_with_http_token` -> `strategy: :bearer`. Também `:jwt`,
    `:api_key` e `:signature` (webhooks).
  - Strong parameters -> já resolvido: só passam params declarados no
    endpoint, com tipo.
  - Cookies assinados e criptografados: `:sessions`, AES-256-GCM via OpenSSL
    (cookie `_<projeto>_session`), chave derivada da `BOTO_SECRET_KEY`
    (`Boto::Security::SecretKey`, HKDF). O envelope guarda `issued_at`:
    `expire_after` conta inatividade (regrava na metade do prazo),
    `max_age` limita a idade desde a emissão e `verify: ->(sessão,
    issued_at)` revoga antes do app (`Sessions.issued_at(env)`; proposta
    0079). O template `web` usa `expire_after: 8 * 3600, max_age: 24 * 3600`.
  - Credentials criptografadas -> `boto credentials edit` (proposta 0055),
    por projeto: `config/credentials.yml.enc` (AES-256-GCM, `boto1:`), chave
    em `BOTO_MASTER_KEY` (vence) ou `config/master.key`. Chaves de topo com
    nome de ambiente (`development`, `test`, `production`, o `BOTO_ENV` e as
    pastas de `config/environments/`) valem só nele, as outras em todos
    (mescla profunda no boot, decifrada uma vez). `Boto::Credentials`
    (`fetch` com o caminho no erro, `dig`, `inspect` só com as chaves) em
    `app.credentials` (`config/app.rb`, endpoint, operation),
    `plugin.credentials` (`config/plugins.rb`),
    `Boto::Plugin#project_credentials` (não `credentials:`, que o `:cors` e o
    `:auth` basic já usam como opção) e `credentials` no ERB do
    `database.yml` (falta só falha no bloco do ambiente). Sem chave, o boot
    sobe e a leitura levanta `MissingKey`; chave errada para o boot. O
    `secret_key` das credentials substitui a `BOTO_SECRET_KEY` ausente.
  - Headers de segurança (CSP, HSTS, X-Frame-Options) -> `:secure_headers`.
  - Host authorization (DNS rebinding) -> `:hosts`.
  - `rate_limit` -> `:rate_limit` (memória, com uma janela por período, ou
    Redis). O IP do cliente segue `app.trusted_proxies` (`config/app.rb`,
    redes privadas por padrão; `App#client_ip`), lido também pelo SSE, pelo
    throttle do `Basic` e pela telemetria; `trusted_proxies:` no plugin vence.
  - `filter_parameters` -> o `:telemetry` mascara na query (log e trace)
    nomes com password, secret, token, authorization, api_key, cookie e
    session, e exatamente `code` e `state` (`filter:` acrescenta); corpo e headers nunca entram.
  - `force_ssl` -> não existe no Boto: o redirect para https fica no
    ingress; o HSTS do `:secure_headers` respeita `X-Forwarded-Proto`.
- **Exemplo:**
  ```ruby
  # apps/admin/config/plugins.rb
  Boto::Plugin.configure do |plugin|
    plugin.use :secure_headers
    plugin.use :sessions
    plugin.use :csrf
    plugin.use :auth, strategy: :basic,
               credentials: { "admin" => plugin.credentials.fetch(:admin, :password) }
  end

  # apps/admin/endpoints/webhooks/pagamento.rb
  class Admin::Webhooks::Pagamento < Boto::Endpoint
    post "/webhooks/pagamento"
    skip :csrf, :auth
    authenticate :signature, header: "X-Signature"

    def call(payload:)
      # ...
    end
  end
  ```
- **Implementação:** cada plugin é um middleware Rack, na ordem das linhas do
  `config/plugins.rb`, dentro de cada grupo (não há ordem fixa no core). O
  `plugin.use` de um ambiente mescla opções e mantém a posição; plugin só do
  ambiente entra no fim; `authenticate` no endpoint fica na posição do
  `:auth`. O template recomenda `:health` antes de `:hosts`.
  - **Plugins globais** (health, hosts, cors, secure_headers, sessions, telemetry e os de
    documentação: openapi, swagger_ui, scalar, e os `plugin.rack`) rodam antes do roteamento,
    então também valem para 404, 405 e preflight.
  - **Plugins de endpoint** (auth, csrf, rate_limit) rodam depois do roteamento e
    podem ser pulados com `skip`.
  - **CORS antes do auth:** o preflight não leva credenciais; como o `cors` é
    global e o `auth` é de endpoint, isso vale em qualquer ordem de linhas.
  - **Onde ficam:** o core guarda só a base (`Boto::Plugin`,
    `Boto.configure`, `Boto::Plugin.configure`). Os plugins de segurança vivem na gem `boto-rb-security`.
- **Peças de autenticação (proposta 0039):** o plugin não faz o login, dá
  as peças.
  - **Esquemas em `Boto::Authentication`** (`Bearer`, `Basic`, `ApiKey`,
    `Jwt`, `Signature`): `call(env)` lê e valida o protocolo e chama
    `authenticate(dado)`, que o projeto sobrescreve numa subclasse (pasta
    recomendada `middlewares/auth/`); o retorno é o `principal`, `nil` é 401.
    `strategy:`/`authenticate` aceitam o símbolo (atalho do nome da classe) ou
    a subclasse; uma estratégia por endpoint. Segredo em lambda (`secret:`,
    `tokens:`, `credentials:`, `keys:`, `public_key:`) é lido no `start` do
    `:auth` (`load!`) ou no primeiro uso; valor literal, ao configurar.
    Estratégias com nome (proposta 0063): `plugin.use :auth, strategies: {
    admin: { strategy: :jwt, ... } }` no `config/plugins.rb` (com o env do
    projeto); o endpoint usa com `authenticate :admin` (sem opções; nome de
    esquema embutido é recusado), o login assina com `issue_token(...,
    strategy: :admin)` e o OpenAPI mostra o esquema `admin`.
  - **No endpoint:** `authorize { |principal, id:| }` (403, montado no boot
    num `Guard` do `Entry`), `rate_limit limit:, period:, key:` (store do
    `:rate_limit` do projeto, chave em digest, conta antes do `authorize`,
    429) e `unauthorized`.
  - **Login:** `Boto::Security::Password` (scrypt do OpenSSL, custos no
    hash), `app.plugin(:auth).issue_token(claims, expires_in:)` (assina com o
    `:jwt` do projeto, que recusa no boot segredo `HS*` menor que 32/48/64
    bytes), `Boto::Security::Token.issue`/`.random`.
    `app.plugin(name)` vem do `ProjectContext`.
  - **Esquema no app:** `Boto::Authentication#attach(app)` roda no boot
    (rotas já existem) e `#unauthorized(env)` monta a recusa (padrão: o 401
    de sempre).
- **OIDC e OAuth 2.0 (propostas 0073 e 0077, gems `boto-rb-oidc` e
  `boto-rb-oauth2`):** guia em `site/guide/oidc.md`. A 0077 segue o
  OpenID Connect Core 1.0 como Relying Party (code flow só; sem implicit,
  hybrid, request objects nem JWE).
  - **Login:** `plugin.use :oidc, providers: { nome: { issuer:,
    client_id:, client_secret:, redirect_uri: } }` (exige `:sessions`;
    `redirect_uri` obrigatório; provedor só OAuth 2.0 com `oauth2:` e um
    `Boto::OAuth2::Profile`). Opções validadas no boot (`ProviderConfig`,
    erro cita a opção, nunca o valor); as que enfraquecem viram
    `weakened_options` (aviso no boot e no `boto check`). Discovery e JWKS
    no `start`; provedor fora do ar não para o boot (nova tentativa a cada
    30 s, health `oidc` em 503). Helper `oidc` no endpoint:
    `authorization_url(provider, return_to:, **pedido)` (`scopes`, com o
    `openid` sempre; `prompt`, `max_age`, `login_hint`, `acr_values`,
    `id_token_hint` (`:session` usa o guardado), `ui_locales`,
    `claims_locales`, `display`, `claims`; `Boto::OAuth2::AuthorizationRequest`;
    `offline_access` acrescenta `prompt=consent`), `complete(provider,
    **params)` -> `Boto::OAuth2::Identity` (com `acr`, `amr`,
    `auth_time`), `sign_in(**dados)`, `sign_out(provider:, return_to:)`,
    `refresh(provider)` (confere o `id_token` do refresh, Core 12.2); o
    `sign_out` revoga o refresh token guardado no `revocation_endpoint`
    (RFC 7009; falha só é logada). Falha
    é `Boto::OAuth2::LoginError` (401 sem detalhe); erro do provedor é
    `Boto::OAuth2::ProviderError` (`code`, `return_to`), e os do
    `prompt=none` viram `Boto::Oidc::InteractionRequired`. O `IdToken`
    segue a 3.1.3.7 na ordem (`trusted_audiences`, `sub` ASCII até 255,
    `acr` e `auth_time` pedidos, `at_hash`; `HS*` só com o `client_secret`
    de 32/48/64+ bytes, nunca do JWKS); `claims_request` no provedor
    (`Boto::Oidc::ClaimsRequest`); `token_auth: :client_secret_jwt`;
    UserInfo em `application/jwt` verificado; `token_type` tem de ser
    `Bearer`. O login fica em
    `boto.oidc` e o fluxo pendente em `boto.oidc.flow.<provedor>`.
    `keep_tokens: true` põe os tokens no cookie (limite de 4096 bytes).
  - **Quem está logado:** `:auth, strategy: :oidc, login_path:` lê a
    sessão (principal com chaves Symbol, sem os tokens); sem login, HTML
    recebe 303 para `login_path?return_to=`, o resto 401 com
    `X-Boto-Login`, que o runtime da `boto-rb-web` segue.
  - **Bearer:** `issuer:` (ou `issuer_template:` + `tenants:`) e
    `audience:` validam access tokens sem HTTP por request (só a renovação
    do JWKS por `kid` novo, uma por intervalo; a leitura da carga não
    conta; token sem `kid` só com uma chave do `alg` dele no JWKS,
    `KeySet#single_key(alg)`, sem HTTP); OpenAPI `openIdConnect`.
  - **Client credentials:** `plugin.use :oauth2_clients` e
    `oauth2_token(:nome)` em endpoint, operation e middleware.
  - Todo HTTP pelo `Boto::OAuth2::HttpClient` (hosts permitidos, `https`
    fora de localhost em development/test). Testes com
    `Boto::Oidc::Testing::FakeProvider`; integração com Keycloak na CI
    (`BOTO_TEST_KEYCLOAK_URL`); roteiro do OpenID Conformance Suite em
    `docs/oidc-conformance.md`, rodado em 2026-12-19 (Basic, Config e Form Post RP passam).
- **Nunca escrever primitivas de criptografia próprias:** usar OpenSSL,
  `Rack::Utils.secure_compare` e, onde fizer sentido, reaproveitar código
  auditado como o `rack-protection`.

## Roadmap

Versão atual: 3.1.0. As propostas aprovadas ficam em `docs/proposals/` e os
planos em `docs/plans/`.

- **Fase 0 (concluída)**: monorepo com as gems `boto-rb` (core) e
  `boto-rb-cli`; parser do Botofile com validação de refs e detecção de
  ciclos; `boto new` criando solution; comandos básicos do CLI;
  `Boto::Endpoint` com roteador, params tipados, descoberta automática de
  endpoints e erros JSON; testes; benchmark contra Roda e Sinatra.
- **Fase 1 (concluída)**: schemas, geração de OpenAPI, tratamento de erros;
  templates `webapi` e `library`; plugins `:auth`, `:cors`, `:rate_limit` e
  `:hosts`.
- **Além do roadmap original (entregue)**: verbo `QUERY`, versões da API,
  upload com `Boto::FormFile`, isolamento (`boto check`), dev reload, config
  por ambiente e `.env`, `boto generate`, `Boto::Operation`, camada de dados
  (`boto-rb-data`), store Redis, `:openapi`, `:swagger_ui`, `:scalar` e
  `boto-rb-gateway`, `Boto::Middleware` e fronteiras de erro por camada.
- **Fase 2 (concluída)**: health checks, graceful shutdown, sistema
  de templates como gems, `boto plugin new`, Gemfile por projeto
  (`boto bundle`), deploy por serviço (`boto deploy`, Dockerfile do webapi),
  `bin/`, `BOTO_PROJECT`, `boto console` e async por padrão (`concurrently`,
  workers por fork, `:health` em fibers), `config/plugins.rb` com a ordem
  de declaração (proposta 0034) e monitoramento próprio (agente no
  `:telemetry` e monitor, hoje no management-ui, propostas 0036 e 0037) e pastas livres
  no projeto (`paths:`, proposta 0038) e peças de autenticação (esquemas para
  herdar, `authorize`, `rate_limit` no endpoint, senha e token, proposta 0039).
- **Fase 3 (concluída)**: template `spa` entregue (React com Vite,
  `boto client`, Vite no `boto run`, estáticos no `boto deploy`, proposta
  0040), telemetria do frontend (proposta 0041) e server-sent events com
  pub/sub (propostas 0043 e 0044) e o template `web` com views com estado (proposta 0050: gem
  `boto-rb-web`, plugins `:sessions`, `:csrf` e `:secure_headers`, geradores
  `view` e `component`, testes ponta a ponta com Playwright).
- **Fase 4 (concluída na 1.0.0)**: site de docs entregue (proposta 0045: `site/`,
  inglês e português, tutorial de 11 capítulos rodado de verdade, guia e
  referência; o README só aponta para ele) e geradores entre projetos
  (proposta 0046) e o management-ui (proposta 0047: painel e monitor fora
  do gateway) e a remoção das depreciações da 1.0 (proposta 0054: `app.use`,
  arquivo único por ambiente, aliases de middleware e de auth, `:database,
  url:`; o `database.yml` ganhou campos e opções do PostgreSQL) e as
  credentials criptografadas por projeto (proposta 0055).
- **2.0.0**: cookies no endpoint (proposta 0057) e a view que só renderiza
  o retorno do endpoint (proposta 0058: `Boto::View`, `source`,
  `call_endpoint`, objetos do navegador; `Boto::PageEndpoint` saiu).
- **2.x (concluída)**: os cinco exemplos em `examples/` (proposta 0056,
  concluída), que
  trouxeram o redirect no endpoint (0065), o corpo de formulário HTML
  (0066), os componentes no layout (0067) e o caminho do cookie com o
  prefixo (0068), os formulários na view, `content`/`model` e os kits de UI
  (0069) e o `plugin.rack` (0059).
- **3.0.0**: a camada `Boto::Orm`, dentro da `boto-rb-data`, no lugar do Sequel (proposta
  0071 e a emenda de 2026-12-14, plano concluído; guia "Upgrading to 3.0" no site) e o
  armazenamento de arquivos (proposta 0070, plano concluído:
  `boto-rb-storage` e `boto-rb-storage-s3`) e o fuso horário da aplicação
  (proposta 0072, plano concluído) e o builder completo com escrita em lote
  (proposta 0075, plano concluído) e os prepared statements no PostgreSQL
  (proposta 0076, plano concluído) e o OIDC e OAuth 2.0 (proposta 0073,
  plano concluído: `boto-rb-oauth2` e `boto-rb-oidc`) com a conformidade
  com o OpenID Connect Core (proposta 0077, plano concluído; conformance
  suite local verde nos planos Basic, Config e Form Post RP).
- **3.1.0**: o logout e a
  sessão expirada num projeto web com OIDC (proposta 0078, plano concluído:
  página de saída, `x-boto-csrf`, logout em `POST`, chaves de development
  no `boto check`) e o endurecimento para produção (proposta 0079, a partir
  da auditoria `docs/audits/2026-12-20-production-readiness.md`, plano
  concluído: rate limit por período, validade e revogação da sessão,
  timeout de IO, `app.trusted_proxies`, cota do cgroup, `/health/ready` com
  `cache:`, avisos do `boto check`).
- **Sem versão ainda (CHANGELOG, Unreleased)**: WebSocket no endpoint
  (proposta 0080 e a emenda da revisão, planos concluídos), os jobs em
  segundo plano (proposta 0082, plano concluído: `boto-rb-jobs`) e o kit de
  UI oficial (proposta 0083, plano concluído: `boto-rb-ui`) com o `ui-select`
  (proposta 0084, plano concluído).
- **Em andamento**: o beta num serviço real da Evo.
- **Depois**: template `microservice` com gRPC, depois de estudar
  o gRPC no Ruby, com integração simples para construir microservices; e uma
  gem de integração com RabbitMQ e Kafka (nome a definir), base do template
  `worker` (filas, retry e dead letter); e alertas no monitor.

## Versões do Ruby

- **Mínimo: Ruby 3.4.** No gemspec: `spec.required_ruby_version = ">= 3.4"`.
- **Desenvolvimento:** `.ruby-version` do repositório em `4.0`.
- **Política:** o Boto suporta as versões do Ruby mantidas pelo core team
  (manutenção normal ou de segurança). Quando uma versão chega ao fim de vida,
  o suporte a ela é removido na próxima versão minor do Boto, com aviso no
  CHANGELOG.
- Recursos que podem ser usados livremente por causa do mínimo 3.4: fiber
  scheduler (base do async), YJIT, Prism.

## Convenções

- Testes com Minitest. Matriz da CI: Ruby 3.4, 4.0 e `ruby-head` (este último
  não bloqueante), cada uma com YJIT ligado e desligado. A CI só dispara com
  mudança em `gems/`, `benchmarks/`, Gemfiles, `Rakefile`, `.ruby-version` ou
  no próprio `ci.yml`; tag `v*` sempre roda. Os dois `Gemfile.lock` mantêm a
  plataforma `ruby` (o `ruby-head` compila as gems nativas do fonte): um
  `bundle install` pode tirá-la, e a CI acusa; corrija com
  `bundle lock --add-platform ruby`.
- RuboCop com `bundle exec rake rubocop` (estilo em `gems/boto-rb-cli/config/rubocop.yml`, ofensas antigas no `.rubocop_todo.yml`; a CI barra ofensa nova).
- Benchmark no CI falha em caso de regressão de performance.
- Versionamento semântico e CHANGELOG desde o início.
- Antes de implementar algo grande, propor estrutura e API pública para revisão.

## Como o Claude trabalha neste projeto

- **Sempre responder em português**, incluindo planos, resumos, perguntas e
  relatórios de subagentes.
- **Nomes de pastas e arquivos sempre em inglês**, assim como classes,
  métodos e variáveis (o Zeitwerk liga o nome do arquivo ao da constante).
- **Commits sempre em Conventional Commits**, pela skill `commit`.
- **Branch e PR pela skill `pull-request`**: toda feature começa numa branch
  `<type>/<description>` a partir da `main` e termina num PR com o modelo de
  `.github/pull_request_template.md`.
- **Versões pela skill `release`**: troca a versão nas gems, no CHANGELOG,
  aqui e no site, e faz o commit, a tag `v*` e o push (a tag publica as gems e
  o site).
- **Toda feature passa pela skill `implement-feature`**: primeiro a proposta
  (skill `propose-api`), sempre; com ela aprovada, o plano, que é dividido em
  tasks, e cada task roda num subagente `task-runner` com o modelo Haiku.
- **Código limpo e sempre testável** (veja `.claude/rules/clean-code.md`).
- **Documentação no site**, não no README: toda mudança de comportamento
  atualiza as páginas de `site/` nas duas línguas (veja
  `.claude/rules/docs-site.md`).
- **Ao concluir um plano**, a skill `sync-claude-context` atualiza este
  arquivo e confere as skills, rules e agentes de `.claude/`.