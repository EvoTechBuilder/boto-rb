# Plano: painel de gestão numa gem própria (`boto-rb-management-ui`)

Status: concluído (2026-12-04)

Proposta aprovada: [0047](../proposals/0047-management-ui.md). Design das
telas: canvas "Boto Management UI" (serviços com e sem gateway, aba Gateway e
Monitor).

## Objetivo

O painel e o monitor saem do `boto-rb-gateway` para a gem nova
`boto-rb-management-ui`. Em development, a gem no Gemfile basta: o `boto run`
da solution sobe o painel na porta `3900`, com todos os serviços, com ou sem
gateway, a aba Gateway e a telemetria do servidor e do browser. Em produção,
o management-ui é um serviço próprio configurado por variáveis de ambiente, e
o gateway volta a só rotear.

## Fora de escopo

- Camada de compatibilidade (alias, redirect, fallback do ingest): decisão
  do usuário.
- Tela de produção redesenhada: o painel é o mesmo, atrás do Basic auth.
- Alertas no monitor (v2).
- WebSocket, novas métricas ou abas além das da proposta.

## Regras para todas as tasks

- Código em inglês, `# frozen_string_literal: true`, Zeitwerk (sem `require`
  de código da própria gem), Minitest no estilo da gem.
- Arquivo de código com até ~250 linhas, teste com até ~400.
- Mover arquivo é `git mv` (o histórico fica), seguido da troca de namespace
  `Boto::Gateway::Monitor`/`Panel` -> `Boto::ManagementUi::Monitor`/`Panel`.
  Asserções dos testes movidos não mudam, só o namespace e os caminhos.
- Versão de toda gem: `0.30.0` (`lib/boto/management_ui/version.rb`); as
  dependências irmãs com `"= #{VERSION}"`.
- Teste de cada gem tocada, de dentro dela:
  `timeout 300 bundle exec rake test`, com e sem `RUBY_YJIT_ENABLE=1`.
- Sem `git reset`, `git stash` ou `git checkout`; o subagente não faz commit;
  nada em segundo plano.

## Tasks

### 1. Esqueleto da gem e registro no monorepo

- **Arquivos:**
  - `gems/boto-rb-management-ui/boto-rb-management-ui.gemspec` (modelo: o do
    gateway; `spec.files` com `lib/**/*` e `db/**/*.rb`; runtime:
    `boto-rb`, `boto-rb-data`, `boto-rb-security`);
  - `lib/boto/management_ui.rb` (`Zeitwerk::Loader.for_gem_extension(Boto)`,
    `ignore` de `lib/boto/companions`), `lib/boto/management_ui/version.rb`;
  - `Rakefile`, `test/test_helper.rb`, `LICENSE`, `README.md` curto (como o
    do scalar, apontando para o site);
  - raiz: `Gemfile` (`gemspec path:`), `Rakefile` (`GEM_DIRS`),
    `.github/workflows/ci.yml` (listas de build e push, depois de
    `boto-rb-data` e antes de `boto-rb-cli`), `.claude/skills/commit/SKILL.md`
    (scope `management-ui`), `bundle lock --add-platform ruby` se o lock
    perder a plataforma.
- **Testes:** `test/boto/management_ui_test.rb`: `VERSION` igual à do core.
- **Dependências:** nenhuma.

### 2. Conexão por URL no `boto-rb-data`

- **Arquivos:** `lib/boto/database/connections.rb` ganha
  `self.open(url, max_connections:, logger: nil)` com o corpo do
  `open_connection` de `lib/boto/plugins/database.rb:56` (`SqliteUrl.prepare`
  + `Sequel.connect(..., test: true)`, falha vira `ConnectionError`); o
  plugin passa a chamá-lo.
- **Testes:** `open` com `sqlite://` num diretório temporário conecta; URL
  inválida levanta `ConnectionError`; os testes do `:database` seguem.
- **Dependências:** nenhuma.

### 3. Mover o monitor

- **Arquivos:** `git mv` de `gems/boto-rb-gateway/lib/boto/gateway/monitor/`
  -> `gems/boto-rb-management-ui/lib/boto/management_ui/monitor/`,
  `gems/boto-rb-gateway/db/migrations/` -> `gems/boto-rb-management-ui/db/`,
  e `gems/boto-rb-gateway/test/boto/gateway/monitor/` (com fixtures e
  examples) -> `test/boto/management_ui/monitor/`.
  - `Monitor::Schema::MIGRATIONS_DIR` recalculado para a nova profundidade.
  - O gateway passa a usar `Boto::ManagementUi::Monitor` e ganha, só até a
    task 11, a dependência `boto-rb-management-ui` no gemspec.
- **Testes:** os do monitor passam na gem nova; os do gateway seguem
  passando.
- **Dependências:** 1.

### 4. Mover o painel e a telemetria do browser

- **Arquivos:** `git mv` de `gateway/panel.rb`, `gateway/panel/`,
  `gateway/panel.html.erb`, `gateway/assets/`, `gateway/browser_telemetry.rb`,
  `gateway/monitor_setup.rb` e `gateway/routing/in_process_receiver.rb` para
  `lib/boto/management_ui/` (o receptor vira
  `management_ui/in_process_receiver.rb`), com os testes e
  `test/support/panel_fakes.rb`.
  - O gateway passa a usar os nomes novos (ainda serve `/_boto` até a
    task 11).
- **Testes:** os movidos passam na gem nova; os do gateway seguem passando.
- **Dependências:** 3.

### 5. Companion no `boto run`

- **Arquivos (`boto-rb-cli`):**
  - `lib/boto/cli/companion.rb`: `Companion.define(name) { |c| c.port env:,
    default:; c.app { |context| } }`, registro carregado por
    `Gem.find_files("boto/companions/*.rb")` (modelo:
    `boto-rb/lib/boto/auto_plugins.rb`), `reset!` para testes;
  - `lib/boto/cli/companion/context.rb`: `Data` com `solution`, `apps`
    (nome -> app), `ports` (nome -> porta), `gateways` (nome -> refs),
    `env_name`, `host`;
  - `commands/run.rb`: em `serve`, antes do `server_factory.call`
    (`run.rb:174`), soma ao `apps_by_port` o app de cada companion, só com a
    solution inteira (sem projeto explícito nem `BOTO_PROJECT`), em
    development e com um processo; porta `ENV[c.env]` (`0` = livre) ou o
    padrão; `server/port_announcement.rb` ganha a linha
    `"  <nome>  <url>"` do companion;
  - `templates/dev_container/base/devcontainer.json.erb`: `3900` no
    `forwardPorts`.
- **Testes:** companion falso registrado no teste: sobe na porta do env e na
  livre com `0`; não sobe com `boto run sales`, com `BOTO_PROJECT`, fora de
  development nem com `--processes 2`; a linha do anúncio; o
  `new_test.rb:219` com a `3900`.
- **Dependências:** nenhuma.

### 6. Setup de produção e Basic auth com hash

- **Arquivos (`boto-rb-management-ui`):**
  - `management_ui/setup.rb` (o `MonitorSetup` movido, reescrito para ler
    `BOTO_MONITOR_TOKEN`, `DATABASE_URL`, `BOTO_MANAGEMENT_USERS`,
    `BOTO_MONITOR_RETENTION` e `BOTO_MONITOR_PUBLIC_INGEST`; em produção
    falha sem as três obrigatórias, com mensagens da proposta; o store de
    produção abre o banco com `Connections.open` + `Schema.apply` +
    `SqlStore`; fora de produção, `MemoryStore`);
  - `management_ui/password_auth.rb`: subclasse de
    `Boto::Authentication::Basic` cujo `authenticate` confere
    `Boto::Security::Password.verify` contra o hash de
    `BOTO_MANAGEMENT_USERS` (`nome:hash,nome:hash`).
- **Testes:** cada variável obrigatória faltando falha o boot de produção;
  retenção `7,3` por padrão e inválida recusada; usuário com senha certa,
  errada e desconhecido; SQLite temporário aplica o schema.
- **Dependências:** 2, 4.

### 7. Lista de serviços e aba Gateway

- **Arquivos:** `management_ui/service_list.rb` (a partir do `Panel::Page`:
  todos os apps do `context`, em vez de `mounts.entries`; com gateway, o
  endereço `http://<host>:<porta do gateway><prefixo>` de cada serviço
  montado; spa como frontend) e `management_ui/gateway_view.rb` (as entradas
  de `context.apps[gateway].plugin(:gateway).mounts.entries`: prefixo,
  tipo, destino, porta e health do destino via `Routing::Health` movido ou
  reaproveitado).
  - O `panel.html.erb` ganha a aba Gateway e os selos do design
    (`gateway`, `spa`, "via gateway").
  - `management_ui/tabs.rb`: a regra "Abas só do que existe" da proposta
    (Gateway só com projeto `gateway`; Monitor só com `:telemetry` em
    development; subabas por serviço: N+1 com `:database`, Streams com
    endpoint `events`, as de spa com `browser:`), consumida pelo ERB e pelo
    `services.json` (o JS só desenha as subabas que vierem listadas).
- **Testes:** solution sem gateway lista todos; com gateway, lista também
  os que não são refs dele, com o endereço pelo gateway; a aba Gateway com
  `prefixes:`, spa e destino falhando; sem gateway, sem aba Gateway; sem
  `:telemetry`, sem aba Monitor; subabas N+1, Streams e as de spa só onde o
  recurso existe.
- **Dependências:** 4.

### 8. O app do management-ui

- **Arquivos:** `management_ui/app.rb` (Rack): `GET /` (painel),
  `/services.json`, `/panel.css`, `/monitor.js`, `/monitor/*` (o
  `Monitor::Api`), `POST /ingest` (o `Monitor::Ingest` com o token e o
  `public` do setup), `POST /spas/<nome>/rum` e
  `GET /spas/<nome>/telemetry.json` (o `BrowserTelemetry` por spa); em
  produção, tudo menos `/ingest` atrás do `PasswordAuth`; `start` registra
  o `InProcessReceiver` no `Boto::Telemetry::Delivery::InProcess` (se a gem
  existir) e `stop` desregistra; e
  `lib/boto/companions/management_ui.rb` com o `define` da proposta
  (`BOTO_MANAGEMENT_PORT`, padrão `3900`).
  - `boto deploy` em produção monta o mesmo app sem `context` de apps (só
    o Monitor).
- **Testes:** as rotas com `Rack::MockRequest`; produção pede Basic auth em
  `/` e `/monitor/*` e não em `/ingest`; `/ingest` com token, 403 por proxy
  público e 429; `telemetry.json` com a config do `:telemetry, browser:` e
  404 sem ele; um lote do agente real chega ao store pelo `InProcess`
  (o teste de contrato do gateway, movido).
- **Dependências:** 5, 6, 7.

### 9. Spa em development

- **Arquivos (`boto-rb-cli`):**
  - `frontend/runner.rb`: com o companion `management_ui` registrado, o
    `proxy_json` ganha `"<base>_boto" => "http://127.0.0.1:<porta>/spas/<nome>"`
    (`/_boto` sem gateway, `/<nome>/_boto` atrás dele);
  - `frontend/type_script_telemetry.rb`: sem a `<meta>`, e só com
    `import.meta.env.DEV`, o `startTelemetry()` busca uma vez
    `${BASE_URL}_boto/telemetry.json` e usa o mesmo formato da `<meta>`.
- **Testes:** o `BOTO_PROXY` com e sem gateway e sem a gem; o TS gerado traz
  o fallback guardado por `import.meta.env.DEV` (teste de string, como os
  atuais do cliente); `boto client --check` acusa o arquivo antigo.
- **Dependências:** 5, 8.

### 10. Ingest em `/ingest` no agente

- **Arquivos:** `boto-rb-telemetry/lib/boto/telemetry/delivery/sender.rb`:
  `INGEST_PATH = "/ingest"`; testes do sender.
- **Dependências:** 8.

### 11. Gateway só roteia

- **Arquivos (`boto-rb-gateway`):** `plugins/gateway.rb` sem painel,
  monitor, ingest, browser e setup (as linhas listadas no levantamento:
  opções `panel:`, `retention:` e `public_ingest:` saem do `configure`);
  `Panel::Home` vira `gateway/home.rb`, com `panel` de
  `BOTO_MANAGEMENT_URL` (o `boto run` exporta a URL do companion; sem ela,
  sem a chave); `routing/frontend_proxy.rb` sem a injeção da `<meta>`;
  `production?` do env do app; o template perde
  `config/environments/production/plugins.rb`; o gemspec perde a dependência
  da task 3; testes de `plugins/gateway_test.rb` e do template ajustados.
- **Testes:** só roteia; opção antiga recusada no boot; `GET /` com e sem
  `BOTO_MANAGEMENT_URL`; produção sobe sem `:auth`, token ou banco.
- **Dependências:** 8, 9.

### 12. Deploy e nome reservado

- **Arquivos:**
  - `boto-rb/lib/boto/solution/botofile.rb`: os nomes reservados viram lista
    (`boto`, `management-ui`), cada um com a sua mensagem;
  - `boto-rb-cli/lib/boto/cli/deployment/preparation.rb` e `gem_bundle.rb`:
    `management-ui` antes do `deployable_project`, closure vazio, Botofile
    sem projetos; `commands/deploy.rb`: `deploy` com `BOTO_PROJECT` (ou o
    único alvo) `management-ui` serve o app da task 8 em `0.0.0.0` e
    `PORT`, sem cair no `NO_SERVICE_MESSAGE`.
- **Testes:** o Botofile recusa `project "management-ui"`; `deploy prepare
  management-ui` gera a solution reduzida sem projetos com o Gemfile da
  raiz; `deploy` sobe o app (com `DATABASE_URL` SQLite, token e usuário).
- **Dependências:** 8.

### 13. Avisos do CLI

- **Arquivos:** `warnings/telemetry_gateway.rb` -> `telemetry_management_ui.rb`
  (`:telemetry` sem a gem), `commands/run.rb:75` e `129`;
  `warnings/monitor_url.rb` (mensagem aponta o management-ui);
  `server/port_announcement.rb` sem a linha `panel` do gateway.
- **Testes:** os de `warnings/` e `run/warnings_test.rb`.
- **Dependências:** 5, 11.

### 14. Site, README e CHANGELOG

- **Arquivos (nas duas línguas):** `guide/running.md` (seção do
  management-ui), `guide/telemetry.md`, `guide/spa.md`,
  `reference/plugins.md` (`:gateway` sem as opções do monitor),
  `reference/environment.md` (as variáveis novas), `guide/openapi.md` se
  citar o painel, `getting-started/index.md`; `README.md` (tabela de gems);
  `site/_tutorial/README.md` (a gem no laço); `CHANGELOG.md` (`Added`,
  `Changed`).
- **Prova:** a da `.claude/rules/docs-site.md`.
- **Dependências:** 11, 12, 13.

### 15. Tutorial de novo (capítulos 9 e 10)

- Rodar os capítulos 9 e 10 com o `replay.sh`, a gem no Gemfile, e
  atualizar `site/_tutorial/09-*`, `10-*` e as páginas
  `getting-started/09-frontend.md` e `10-gateway.md` nas duas línguas com a
  saída real (a linha do management-ui no `bin/dev`, o painel na `3900`).
- **Dependências:** 14. Feita por mim, não por subagente.

## Ordem

- Em paralelo: 1, 2 e 5.
- Depois: 3 -> 4 -> (6 e 7 em paralelo) -> 8 -> (9, 10 e 12 em paralelo)
  -> 11 -> 13 -> 14 -> 15.
- Ao fim: suíte completa, `boto check` numa solution com e sem gateway, e a
  skill `sync-claude-context`.
