# Plano: views com estado e o template `web` (fases 2 a 4 da proposta 0050)

Status: concluído (2026-12-05)

Proposta aprovada: [0050](../proposals/0050-components-and-web-template.md).
Spike: [resultado](2026-12-04-web-spike.md#resultado-do-spike). O código do
spike está em `spikes/web/`, fora do git, e serve de referência: cada task
de port diz de onde vem o código.

## Objetivo

A gem nova `boto-rb-web` entrega views e componentes com estado, o
compilador de templates, o runtime do navegador e o protocolo HTTP+SSE; o
core carrega `src/views/`; o `boto-rb-security` ganha `:sessions`, `:csrf` e
`:secure_headers`; o CLI ganha o template `web`, os geradores, os avisos do
`boto check`, o Tailwind no `boto run` e no deploy. Tudo marcado como
experimental até a 1.0.

## Fora de escopo

- Transporte WebSocket (`app.web transport:` aceita só `:http`).
- Patch do estado pelo dado do `publish` (o ao vivo é sempre refresh).
- Floats na paridade entre servidor e navegador (decimal e inteiro, sim).
- Helpers de cliente de terceiros (gems); só os de série e os do projeto.
- Vue, React ou qualquer integração com o template `spa`.
- Credentials criptografadas (`boto credentials`): a chave vem do env.

## Decisões de desenho

- **Port do spike, não cópia cega:** o código do spike passou nos sete casos,
  mas foi escrito para provar o desenho. Cada port mantém o comportamento
  (os testes do spike vêm junto, adaptados) e segue as rules do repositório
  (`clean-code`, `ruby-code`, `tests`, `performance`, `security`).
- **Views no roteador do core:** uma `Boto::View` entra no
  `EndpointCatalog` como um endpoint `GET` (a página) e herda os módulos da
  DSL do endpoint (`routing`, `params`, `security`, `rate_limit`,
  `middlewares`); `POST <base>/_boto/web` e `GET <base>/_boto/web/events` são
  rotas internas do projeto que passam pela pilha da view do snapshot.
- **Sem dependência do core para a gem:** o core só sabe da pasta `views`
  (layout, `paths:` e loader); `Boto::View` e o resto vivem na
  `boto-rb-web`. Um projeto sem a gem que tenha `src/views/*.rb` segue como
  hoje (pastas livres da 0038), exceto `_components`, que passa a
  `Projeto::Components`.
- **SSE pelo leitor do spa:** o runtime lê o canal com `fetch` e
  `getReader`, com `event:` nomeado e `Last-Event-ID`, seguindo as regras do
  `TypeScriptEventParser`; os casos de teste do parser do spa valem para o
  dele.
- **Runtime servido pela gem:** `assets/boto-web/*.js` dentro da gem, em
  `/boto-web/<arquivo>.js`, e os módulos de componente em
  `/boto-web/components/<Classe>.js`, gerados no boot e guardados em cache
  por classe (recompilados no reload de development).
- **Versão:** a `boto-rb-web` nasce na versão atual do core; a subida de
  todas para `0.34.0` fica para o commit de release, depois do plano.

## Regras para todas as tasks

- Código em inglês, `# frozen_string_literal: true`, Zeitwerk (sem `require`
  de código da própria gem), Minitest no estilo da gem; JavaScript em ES
  modules, sem dependências no runtime, sem `eval`/`new Function`.
- Arquivo de código com até ~250 linhas (JS até ~150), teste com até ~400.
- Teste de cada gem tocada, de dentro dela: `timeout 300 bundle exec rake
  test`, com e sem `RUBY_YJIT_ENABLE=1`. JavaScript: `node --test
  test/js/` de dentro de `gems/boto-rb-web`.
- Sem `git reset`, `git stash` ou `git checkout`; o subagente não faz commit;
  nada em segundo plano.

## Fase 2: a gem e o core

### 1. Esqueleto da gem `boto-rb-web`

- **Arquivos:** `gems/boto-rb-web/boto-rb-web.gemspec` (modelo: o do
  `boto-rb-management-ui`; runtime `boto-rb` e `boto-rb-security`;
  `spec.files` com `lib/**/*` e `assets/**/*`), `lib/boto/web.rb`
  (`Zeitwerk::Loader.for_gem_extension(Boto)`), `lib/boto/web/version.rb`,
  `Rakefile`, `test/test_helper.rb`, `package.json` (só `scripts.test`),
  `LICENSE`, `README.md` curto apontando para o site; raiz: `Gemfile`
  (`gemspec path:`), `Rakefile` (`GEM_DIRS`), `.github/workflows/ci.yml`
  (listas de build e push, depois de `boto-rb-security`),
  `.claude/skills/commit/SKILL.md` (scope `web`); a versão é a do core
  (dependências irmãs com `"= #{VERSION}"`); `bundle lock --add-platform
  ruby` se o lock perder a plataforma.
- **Testes:** `test/boto/web_test.rb`: `VERSION` igual à do core.
- **Dependências:** nenhuma.

### 2. Pasta `views` no core

- **Objetivo:** `src/views/` carrega sob `Projeto::Views`,
  `src/views/_components/` sob `Projeto::Components`; `.rb` em outra pasta
  com `_` é recusado no boot; `paths:` ganha `views`.
- **Arquivos:** `gems/boto-rb/lib/boto/solution/project.rb`
  (`DEFAULT_PATHS[:views] = "views"`), `project_layout.rb`
  (`views_root`), `project_loader.rb` (o mesmo mecanismo do
  `MIDDLEWARES_NAMESPACE`: `VIEWS_NAMESPACE = :Views`, `COMPONENTS_NAMESPACE
  = :Components`; pastas `_x` fora do `_components` são ignoradas pelo
  Zeitwerk e um `.rb` nelas levanta `Boto::ViewsLayoutError` com o
  caminho), `botofile` (valida a chave `views` em `paths:`).
- **Testes:** em `gems/boto-rb/test/boto/solution/`:
  `src/views/orders/show.rb` -> `Painel::Views::Orders::Show`;
  `src/views/_components/cart.rb` -> `Painel::Components::Cart`;
  `src/views/components/index.rb` -> `Painel::Views::Components::Index`;
  `src/views/_layouts/x.rb` recusado; `paths: { views: "ui" }`; layout plano
  (sem `src/`) com `views/`.
- **Dependências:** nenhuma.

### 3. `Boto::Component` (DSL)

- **Objetivo:** port de `spikes/web/lib/boto/component.rb` e
  `component/definition.rb`, mais `arg :nome, Tipo, **opções` (acumulado e
  ligado à próxima `action def`; keyword sem `arg` ou `arg` sem keyword é
  `ArgumentError` na declaração da ação; `coerce_args(name, hash)` devolve os
  keywords coagidos ou levanta `Boto::Types::Invalid` com os caminhos),
  `input` com `required:`, e `Definition` com o registro de nomes.
- **Arquivos:** `gems/boto-rb-web/lib/boto/component.rb`,
  `lib/boto/component/definition.rb`, `lib/boto/component/arguments.rb`.
- **Testes:** os de `spikes/web/test/component_test.rb`, mais: `arg` liga à
  ação certa; keyword sem `arg` e `arg` sobrando levantam; `coerce_args`
  coage (`"3"` -> 3), aplica `min:` e junta os erros; `**rest` recusado.
- **Dependências:** 1.

### 4. `Boto::View` com a DSL do endpoint

- **Objetivo:** `Boto::View < Boto::Component` com `get`/`post`/...,
  `param`, `layout`, `skip`, `authenticate`, `authorize`, `rate_limit` e
  `middleware`, reaproveitando os módulos de
  `gems/boto-rb/lib/boto/endpoint/endpoint/dsl/` (sem duplicar código: se um
  módulo depender de algo só do endpoint, extraia a parte comum no core).
- **Arquivos:** `gems/boto-rb-web/lib/boto/view.rb`; no core, só o que
  precisar ser extraído em `endpoint/endpoint/dsl/`.
- **Testes:** `View.build(id: "7")` coage e roda o `mount`; rota e params
  como no endpoint; `skip :auth`, `authorize` e `rate_limit` declarados;
  `Boto::Component` não tem `get`.
- **Dependências:** 3.

### 5. Compilador de expressões

- **Objetivo:** port de `spikes/web/lib/boto/web/compiler/expression*.rb`,
  `type_scope.rb`, `type_map.rb`, `computed_body.rb`, com as correções do
  spike (computed de várias instruções e sem corpo ficam no servidor).
- **Arquivos:** `gems/boto-rb-web/lib/boto/web/compiler.rb` e
  `lib/boto/web/compiler/` (mesma divisão do spike).
- **Testes:** os de `spikes/web/test/web/compiler/expression_test.rb` e
  `type_scope_test.rb`, com a fixture de `test/support/`.
- **Dependências:** 3.

### 6. Template, diretivas e análise

- **Objetivo:** port de `compiler/template.rb`, `directives.rb`,
  `analysis.rb` e `analysis/*.rb` do spike (bloco de servidor do tamanho de um
  `<%= %>`, `data-path` determinístico, escopo de CSS no `Result`), com o
  template lido sempre em UTF-8 e as tags de componente achadas pelo registro
  da task 7 (não pelo `ObjectSpace`).
- **Arquivos:** `lib/boto/web/compiler/template.rb`, `directives.rb`,
  `analysis.rb`, `analysis/`.
- **Testes:** os de `template_test.rb`, `directives_test.rb` e
  `analysis_test.rb` do spike e as fixtures de `test/support/templates/`.
- **Dependências:** 5 e 7.

### 7. Registro de componentes

- **Objetivo:** `Boto::Web::Registry` por projeto, montado no boot a partir
  das classes carregadas de `Projeto::Components` e `Projeto::Views`:
  `component_for(selector)`, `views`, recusa de `selector` repetido e de
  componente com rota, `selector` obrigatório num componente.
- **Arquivos:** `lib/boto/web/registry.rb`.
- **Testes:** busca por selector; selector repetido e componente com rota
  levantam com os dois arquivos; componente sem selector levanta.
- **Dependências:** 4.

### 8. Render do servidor e helpers

- **Objetivo:** port de `renderer.rb`, `renderer/*.rb`, `html.rb` e
  `helpers.rb` do spike, e os helpers do projeto: `Boto::Helper`
  (`extend` dá o `client`), os módulos de `src/helpers/` entram sozinhos nos
  templates do projeto, nome repetido (entre eles ou com um de série)
  levanta no boot, `client def` precisa compilar no subconjunto (o
  compilador confere no boot) e vira JavaScript no módulo do componente.
- **Arquivos:** `lib/boto/web/renderer.rb`, `renderer/`, `html.rb`,
  `helpers.rb`, `lib/boto/helper.rb`, `lib/boto/web/project_helpers.rb`.
- **Testes:** os de `renderer_test.rb`, `helpers_test.rb` e `html_test.rb`
  do spike; helper do projeto no template; `client def` fora do subconjunto
  levanta; nome repetido levanta.
- **Dependências:** 6.

### 9. Módulo do navegador e CSS com escopo

- **Objetivo:** port de `compiler/module_writer.rb` e
  `module_writer/*.rb` (com `live` e os helpers de cliente do projeto) e de
  `scoped_css.rb`; `Boto::Web::Modules` gera e guarda em cache o módulo de
  cada classe.
- **Arquivos:** `lib/boto/web/compiler/module_writer.rb`,
  `module_writer/`, `lib/boto/web/scoped_css.rb`, `lib/boto/web/modules.rb`.
- **Testes:** os de `module_writer_test.rb`, `scoped_css_test.rb` e
  `module_parity_test.rb` do spike (paridade byte a byte com o Node).
- **Dependências:** 8.

### 10. Snapshot e chave

- **Objetivo:** port de `snapshot.rb`, `snapshot/*.rb` e `secret_key.rb`;
  chave do env do projeto (`BOTO_SECRET_KEY`), obrigatória fora de
  development (o boot falha com a mensagem de como gerar); `app.web
  snapshot_ttl:` no `config/app.rb` (padrão 12 h); inputs de filho aceitos
  num refresh, coagidos como os `changed`.
- **Arquivos:** `lib/boto/web/snapshot.rb`, `snapshot/`,
  `lib/boto/web/secret_key.rb`, `lib/boto/web/configuration.rb` (o `app.web`
  pelo mecanismo de configuração do core).
- **Testes:** os de `snapshot_test.rb` e `secret_key_test.rb` do spike;
  produção sem chave levanta; `snapshot_ttl`; inputs inválidos num refresh
  dão `InvalidInput`.
- **Dependências:** 4.

### 11. Protocolo e dispatcher

- **Objetivo:** port de `protocol.rb`, `dispatcher.rb`, `failure.rb`,
  `view_loader.rb` e `child_path.rb`, com: argumentos pelo `coerce_args` da
  task 3 (422 com os caminhos), `inputs` no envelope de `"refresh"` de um
  filho, e o registro da task 7 no lugar do `ObjectSpace`. Atualize o
  protocolo (`docs` fica para a task 27) num `lib/boto/web/protocol.rb`
  documentado.
- **Arquivos:** `lib/boto/web/protocol.rb`, `dispatcher.rb`, `failure.rb`,
  `view_loader.rb`, `child_path.rb`.
- **Testes:** os de `protocol_test.rb` e `dispatcher_test.rb` do spike, mais:
  argumento inválido 422 com caminho; refresh de filho com input novo coagido
  roda o `mount`/`refresh` do filho; input inválido 422.
- **Dependências:** 7, 8 e 10.

### 12. Views e ações no app do projeto

- **Objetivo:** o `Boto::App` do projeto registra as views do registro como
  rotas `GET` (a página renderizada pelo `ResponseBuilder`, com um layout
  mínimo da gem; os layouts do projeto chegam na task 16), e as rotas internas `POST <base>/_boto/web` e
  `GET <base>/_boto/web/events`; a ação passa pelos plugins globais e pela
  pilha de endpoint da view do snapshot (`:auth`, `authorize` com os params
  assinados, `rate_limit`, `middleware`); serve `/boto-web/<arquivo>` da gem
  e `/boto-web/components/<Classe>.js`; rota de view em conflito com
  endpoint levanta no boot.
- **Arquivos:** `lib/boto/web/app_extension.rb` (o gancho que o core chama
  no boot quando a gem está carregada), `lib/boto/web/transports/http.rb`,
  `lib/boto/web/assets.rb`; no core, só o ponto de extensão em
  `http/app/endpoint_catalog.rb`/`app.rb` (sem saber da gem).
- **Testes:** com um projeto de fixture: página 200 pela pilha do projeto;
  ação passa pelo `:auth` (401 sem token) e pelo `authorize` (403) da view;
  `skip :auth` na view vale para as ações; conflito de rota levanta; asset e
  módulo servidos com content-type; nome de asset com `..` 404.
- **Dependências:** 9 e 11.

### 13. Ao vivo pelo SSE do core

- **Objetivo:** `GET <base>/_boto/web/events?view=` pelo `Stream` do core
  (limites do `app.streams`, heartbeat, drain, 503/429), com `event:`
  nomeado, `id` e `Last-Event-ID`; os canais vêm do `subscribe` da view; usa o
  `:pubsub` do projeto (sem ele, 503 e aviso no `boto check`, task 25).
- **Arquivos:** `lib/boto/web/transports/sse.rb`.
- **Testes:** evento publicado chega com `event:` e `id`, sem o dado do
  `publish`; reconexão com `Last-Event-ID`; view sem `subscribe` 400;
  limites do `app.streams`.
- **Dependências:** 12.

### 14. Runtime do navegador (núcleo)

- **Objetivo:** port de `spikes/web/assets/boto-web/*.js` (signals, decimal,
  ruby, protocol, html, helpers, hydrate, token, on, scope, keyed, flip,
  animate, sync, morph, component, runtime, boot, CSS) para
  `gems/boto-rb-web/assets/boto-web/`, com os testes de `test/js/`; morph
  completo para `select` (opções e `selected`).
- **Arquivos:** `gems/boto-rb-web/assets/boto-web/`,
  `gems/boto-rb-web/test/js/`, `scripts/size.js` (falha acima de 15 KB).
- **Testes:** os 92 do spike, mais o `select` no morph (função pura de
  sincronização).
- **Dependências:** 1.

### 15. Runtime: SSE por fetch, inputs reativos e CSRF

- **Objetivo:** `transport.js` lê o SSE com `fetch` e `getReader` (regras do
  `TypeScriptEventParser` do CLI: `event:`, `data:` em várias linhas, `id:`,
  comentários, `retry:`), reconecta com `Last-Event-ID` e espera crescente;
  todo `POST` leva o header do CSRF lido da `<meta name="csrf-token">`; o
  input de um filho vira signal: quando a expressão do pai muda, o filho
  re-renderiza e o runtime manda um `"refresh"` do filho com os `inputs`
  (debounce de 100 ms).
- **Arquivos:** `assets/boto-web/transport.js`, `sse.js` (parser puro),
  `scope.js`, `component.js`, `runtime.js`.
- **Testes:** `test/js/sse.test.js` com os casos do parser do spa (copie os
  casos de `gems/boto-rb-cli/test/**/type_script_event_parser*`), reconexão
  com `Last-Event-ID`, header do CSRF, input do filho mudando gera um refresh
  só por rajada.
- **Dependências:** 14.

## Fase 3: runtime completo

### 16. Layouts e `<head>`

- **Objetivo:** `src/views/_layouts/<nome>.html.erb` com `yield`, o
  `layout` da view (padrão `application`), e o `boto_head` (CSS global e dos
  componentes, `boto-web.css`, `<meta name="csrf-token">` quando há `:csrf`,
  o `boot.js`); sem layout, um padrão mínimo da gem.
- **Arquivos:** `lib/boto/web/layouts.rb`, `lib/boto/web/head.rb`.
- **Testes:** layout do projeto aplicado; layout inexistente levanta no boot;
  `boto_head` com e sem `:csrf`.
- **Dependências:** 12.

### 17. Navegação

- **Objetivo:** um `<a href>` para uma view do mesmo projeto busca o HTML,
  faz o morph do `<body>` (com View Transition quando o navegador tem),
  atualiza o histórico, trata o voltar; `data-reload` e links externos,
  `target`, modificadores do clique e downloads seguem a navegação comum.
- **Arquivos:** `assets/boto-web/navigation.js`, `runtime.js`.
- **Testes:** funções puras de decisão (`shouldIntercept(link, event,
  location)`) no Node; o resto na task 28.
- **Dependências:** 14.

### 18. Hooks

- **Objetivo:** `hook="chart"` liga o elemento a
  `src/assets/hooks/chart.js` (`mounted`, `updated`, `removed`), servido pelo
  app do projeto; o morph não mexe no interior.
- **Arquivos:** `assets/boto-web/hooks.js`, `lib/boto/web/assets.rb`
  (pasta de hooks do projeto).
- **Testes:** registro e ciclo dos hooks com elementos falsos no Node; asset
  do hook servido.
- **Dependências:** 14 e 12.

### 19. Estilos e Tailwind

- **Objetivo:** port de `stylesheet.rb` e `tailwind.rb` do spike:
  `src/assets/application.css` global, `.css` ao lado de view ou componente
  com escopo, Tailwind opcional pela `tailwindcss-ruby` do projeto (sem ela,
  o CSS vai sem passar pelo Tailwind e o `@apply` dá erro claro); saída em
  `tmp/boto-web/` em development e no destino do deploy.
- **Arquivos:** `lib/boto/web/stylesheet.rb`, `lib/boto/web/tailwind.rb`.
- **Testes:** os de `tailwind_test.rb` do spike (com `skip` sem o binário);
  sem Tailwind, CSS concatenado com escopo.
- **Dependências:** 9.

## Fase 4: segurança, template, CLI e docs

### 20. Plugin `:sessions`

- **Objetivo:** sessão em cookie assinado e criptografado (AES-256-GCM do
  OpenSSL, subchave `sessions` da `BOTO_SECRET_KEY`), `request.session`/
  `session` no endpoint e na view, opções `key:`, `expire_after:`,
  `same_site:` e `secure:` (padrão `true` fora de development).
- **Arquivos:** `gems/boto-rb-security/lib/boto/plugins/sessions.rb` e
  apoio em `lib/boto/security/` (siga a skill `new-plugin`).
- **Testes:** ida e volta; cookie adulterado vira sessão vazia; expiração;
  atributos do cookie.
- **Dependências:** 10 (a subchave).

### 21. Plugin `:csrf`

- **Objetivo:** token por sessão, mascarado por página, exigido em todo
  método que muda estado (formulário e header `X-CSRF-Token`), mais a
  checagem do `Origin`; `skip :csrf` no endpoint; o `boto_head` publica a
  `<meta>`; as ações do `web` exigem o header.
- **Arquivos:** `gems/boto-rb-security/lib/boto/plugins/csrf.rb`.
- **Testes:** POST sem token 403; token de outra sessão 403; máscaras
  diferentes por página aceitas; `Origin` diferente 403; `skip :csrf`.
- **Dependências:** 20.

### 22. Plugin `:secure_headers`

- **Objetivo:** CSP compatível com o runtime (sem `unsafe-eval` nem
  `unsafe-inline` para script), HSTS fora de development, `X-Frame-Options`,
  `X-Content-Type-Options`, `Referrer-Policy`, com opções para estender.
- **Arquivos:** `gems/boto-rb-security/lib/boto/plugins/secure_headers.rb`.
- **Testes:** headers padrão; opções mescladas; HSTS só fora de development.
- **Dependências:** nenhuma.

### 23. Template `web` e `boto add web`

- **Objetivo:** `gems/boto-rb-cli/templates/web/` com
  `src/views/home/index.rb` e `.html.erb`, `src/views/_components/`,
  `src/views/_layouts/application.html.erb`, `src/helpers/`,
  `src/assets/application.css` e `hooks/`, `config/plugins.rb` (`:health`,
  `:hosts`, `:sessions`, `:csrf`, `:secure_headers`), `Gemfile` (com a
  `boto-rb-web`), `Dockerfile` (sem estágio Node), teste da home;
  `--css tailwind` acrescenta a `tailwindcss-ruby` e o `@import
  "tailwindcss"`; o template declara `t.http true` como hoje.
- **Arquivos:** `gems/boto-rb-cli/templates/web/**`,
  `gems/boto-rb/lib/boto/templates/web/template.rb`, `commands/add.rb`.
- **Testes:** `boto add web painel` gera os arquivos; com `--css tailwind`;
  a solution gerada bota e a home responde (teste de integração do CLI).
- **Dependências:** 16, 19 e 22.

### 24. `boto run`, reload e deploy

- **Objetivo:** em development com um processo, `boto run` gera a
  `BOTO_SECRET_KEY` no `.env.development.local` do projeto web quando falta,
  sobe o `tailwindcss --watch` ao lado (como o Vite do spa) e recarrega
  views, templates, estilos e helpers; `boto deploy prepare` gera o CSS
  minificado e os módulos; `boto deploy` exige a chave.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/run.rb`,
  `server/` (processo do Tailwind), `deployment/`.
- **Testes:** chave gerada uma vez e mantida; processo do Tailwind só com
  Tailwind e em development; reload recompila só a classe mudada; deploy
  prepare com o CSS.
- **Dependências:** 19 e 23.

### 25. Geradores e `boto check`

- **Objetivo:** `boto g view <projeto> <feature>/<action> [<verbo> <rota>]`
  (rota deduzida como no endpoint) e `boto g component <projeto> <nome>
  [state:tipo ...]`, com teste; avisos do `boto check`: view sem rota fora de
  pasta `_`, `src/components/` no topo, blocos que dependem do servidor
  (arquivo e linha), helper de cliente fora do subconjunto, classe do
  Tailwind montada por interpolação, state com nome de segredo, view com
  `subscribe` sem `:pubsub`, `:pubsub` em memória com mais de um processo.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/generators/` (blueprints de
  view e component), `templates/generate/`, `lib/boto/cli/warnings/` (um
  arquivo por aviso).
- **Testes:** um por gerador e um por aviso.
- **Dependências:** 23.

### 26. Benchmarks e CI

- **Objetivo:** cenários em `benchmarks/` (render de uma página com 50
  itens e uma ação do carrinho), com o limite de regressão do CI; job do CI
  para a `boto-rb-web` com `node --test`, o `size.js` e o ponta a ponta
  (Playwright, só o headless shell do Chromium) da task 28.
- **Arquivos:** `benchmarks/`, `.github/workflows/ci.yml`.
- **Testes:** o próprio CI; localmente, os comandos do job.
- **Dependências:** 12 e 28.

### 27. Site, CHANGELOG e tutorial

- **Objetivo:** guia `site/guide/views.md` (e `site/pt-BR/guide/views.md`):
  views, componentes, template, subconjunto, animações, estilos, Tailwind,
  ao vivo, testes, segurança; referência (CLI: `add web`, `g view`,
  `g component`; plugins `:sessions`, `:csrf`, `:secure_headers`;
  configuração `app.web`; env `BOTO_SECRET_KEY`), marcado como
  experimental; CHANGELOG `0.34.0`; um capítulo novo no tutorial
  (`site/_tutorial/`), rodado de verdade, como os outros (veja
  `.claude/rules/docs-site.md`).
- **Dependências:** 23, 24 e 25.

### 28. Ponta a ponta

- **Objetivo:** os sete casos do spike (`spikes/web/test/e2e/`) numa
  solution de fixture com o template `web`, num Chromium headless, mais a
  navegação (task 17), os hooks (task 18), o CSRF e o input reativo do
  filho.
- **Arquivos:** `gems/boto-rb-web/test/e2e/`, `playwright.config.js`,
  `test/e2e/fixture/` (a solution).
- **Testes:** os specs; as três métricas registradas.
- **Dependências:** 15, 17, 18, 21 e 23.

## Ordem

- Em paralelo: 1, 2, 14 e 22.
- Depois: 3 -> 4 -> (5, 7 e 10 em paralelo) -> 6 -> 8 -> 9 -> 11 -> 12 ->
  (13, 16 e 18 em paralelo); 15 e 17 depois de 14; 19 depois de 9; 20 -> 21
  depois de 10.
- Depois: 23 -> (24 e 25 em paralelo) -> 28 -> 26 -> 27.
- Ao fim: suíte completa, benchmark (skill `benchmark`), plano concluído e a
  skill `sync-claude-context` (o `CLAUDE.md` troca o template `web` com
  Hotwire por este desenho).

## Notas da execução

- **Task 8 dividida:** 8a (render, HTML e helpers de série) e 8b
  (`Boto::Helper`, `src/helpers/` e `client def`), esta depois da task 9.
- **`data-inputs`:** o render do pai escreve em cada filho direto o JSON dos
  inputs no formato do `i` do snapshot; o runtime (`syncChildInputs`) lê
  depois de cada morph e manda um `refresh` com `inputs`.
- **Task 12:** a compilação de rota do endpoint lê `body_schema`, que a
  `View` não define; os assets são servidos sem as linhas que são só
  comentário (a mesma regra do `servedSource` de `scripts/size.js`, que mede
  essa forma).
- **Morph:** a identidade de um `boto-view` sem `data-path` é a mesma entre
  views diferentes; a navegação remove a view antiga antes do morph. Incluir
  o `data-component` na identidade (task 18).
- **SSE:** um 4xx (exceto 408 e 429) para a reconexão; 408, 429 e 503
  respeitam o `Retry-After`.
- **Chave:** `Boto::Security::SecretKey` (task 20); em development sem
  `BOTO_SECRET_KEY` a chave é gerada por processo.
- **`:csrf` é plugin de endpoint** (como o `:auth`), não global: o core
  recusa `skip` de plugin global, e o `skip :csrf` dos webhooks precisa
  dele. As ações em `/_boto/web` passam pela pilha da view do snapshot, então
  o `:csrf` vale para elas (task 12). Atualizar o CLAUDE.md no fim.
- **Helpers de série:** faltam `date` e `time` (task 8b); o `data-inputs`
  repete o `dump` do snapshot: expor um método do `Snapshot` e usar nos dois.
- **`boto-rb-web` só em projeto com views:** a extensão do app não monta
  nada num projeto sem a pasta `views`, para um webapi no mesmo processo não
  exigir a `BOTO_SECRET_KEY` (task 23). O template `web` carrega a gem com
  `require "boto/web"` no `config/app.rb`.
- **Ordem dos plugins do template `web`:** `:health`, `:hosts`,
  `:secure_headers`, `:sessions`, `:csrf`, a mesma da ordem fixa anterior à
  0.26, para o `boto check` não avisar num projeto novo.
- **Tailwind sem `--watch` (task 24):** o boot já roda o Tailwind e o reload
  de development recompila a cada mudança de `.erb`, `.css` ou `.js`; fora de
  development o CSS sai com `--minify`. O `boto deploy prepare` não gera nada:
  o boot de produção compila CSS e módulos.
- **Desempenho (task 26):** o render fazia `instance_eval` da string do
  template e `extend` dos helpers a cada request (733 µs com YJIT na página
  de 50 itens). Cada componente, bloco e layout ganha uma classe de contexto
  com o template como método, montada no primeiro uso: 27 µs, de ~1.000 para
  18.800 req/s pelo servidor.
- **Encoding:** o runtime e o CSS dos componentes são lidos como UTF-8; com
  `LANG=C` o runtime respondia 500 (task 28).
- **Ficou de fora da proposta, por decisão na execução:** `boto run` com
  `tailwindcss --watch` (o reload cobre). Views e componentes não chamam
  `publish`: quem publica é endpoint, operation ou middleware.
- **Feitos depois do fechamento:** `Boto::Component.render(instance)` (o
  plano não tinha task para ele; `Boto::Web::TemplatePreview`) e
  `app.web transport:`, que aceita só `:http` (reservado para o WebSocket).
- **Pendências para depois:** texto digitado antes do mount do componente é
  trocado pelo state do servidor (o e2e espera a rede parar); o e2e do
  Tailwind fica pulado sem a `tailwindcss-ruby` no bundle da raiz.
