# Plano: organização das gems (proposta 0042)

Status: concluído (2026-12-03)

Proposta: [0042](../proposals/0042-gem-layout.md) (aprovada).

## Objetivo

Agrupar as pastas com muitos arquivos e dividir os arquivos longos de código
e de teste, sem mudar a API pública nem o comportamento.

## Fora de escopo

- Mudar comportamento, mensagens ou opções. Isto é só um refactor.
- As gems security, redis, scalar e swaggerui, que já estão dentro dos limites.
- Lançar versão. A 0.31.0 sai num commit de release separado.

## Regras que valem para todas as tasks

- **Mover com `git mv`**, para o histórico acompanhar o arquivo.
- **Pasta espelha namespace:** `cli/server/reloader.rb` define
  `Boto::CLI::Server::Reloader`. Um arquivo de classe pode ter uma pasta com
  o mesmo nome: `server.rb` define a classe `Server`, e `server/` guarda as
  constantes `Server::*`. O Zeitwerk aceita esse formato.
- **Nome de namespace novo:** não pode repetir um nome que já existe
  - no core (`App`, `Solution`, `Project`, `Model`, `Schema`, `Plugin`,
    `Database`, `Template`...);
  - em `Boto::CLI::Commands` (`Bundle`, `Deploy`, `Test`, `Client`...);
  - no Ruby (`Data`, `Process`, `File`, `Struct`...).
  
  Se repetir, uma referência sem prefixo passa a resolver para a constante
  errada.
- **Referências:** troque todas, em `lib/`, `test/`, `benchmarks/`, nas
  outras gems, nos READMEs, no CLAUDE.md e em `.claude/`. Confira com
  `grep -rn "NomeAntigo" gems benchmarks docs/*.md CLAUDE.md .claude`.
  Propostas e planos antigos ficam como estão.
- **Os testes não mudam o que verificam:** só caminhos, `require` e nomes de
  constantes. O número de testes e de asserções da gem é o mesmo antes e
  depois. Rode `bundle exec rake test` na gem, uma vez antes e uma depois, e
  compare a linha `N runs, M assertions`.
- **Comando de teste de cada gem:**

  ```bash
  cd gems/<gem> && bundle exec rake test
  ```

  Rode também com `RUBY_YJIT_ENABLE=1`.
- **Rubocop limpo nos arquivos tocados:** `bundle exec rubocop <arquivos>`.

## Fase 1: boto-rb-cli

### Task 1: teste de eager load e o grupo `gemfiles/`

**Objetivo:**
- criar `test/boto/cli/eager_load_test.rb`, que roda
  `Zeitwerk::Loader.eager_load_all` e passa, para acusar nomes de arquivo e
  constante que não batem;
- mover os 18 arquivos de Gemfile para `lib/boto/cli/gemfiles/`, sob
  `Boto::CLI::Gemfiles`.

**Os 18 arquivos, de `support/` para `gemfiles/`, com o nome novo:**

| Arquivo | Constante nova |
| --- | --- |
| `gemfile_changes` | `Gemfiles::GemfileChanges` |
| `gemfile_conflict` | `Gemfiles::GemfileConflict` |
| `gemfile_conflict_message` | `Gemfiles::GemfileConflictMessage` |
| `gemfile_editor` | `Gemfiles::GemfileEditor` |
| `gemfile_line` | `Gemfiles::GemfileLine` |
| `gemfile_merger` | `Gemfiles::GemfileMerger` |
| `merged_gem` | `Gemfiles::MergedGem` |
| `projects_gemfile` | `Gemfiles::ProjectsGemfile` |
| `root_gemfile` | `Gemfiles::RootGemfile` |
| `project_gemfile` | `Gemfiles::ProjectGemfile` |
| `project_gemfile_setup` | `Gemfiles::ProjectGemfileSetup` |
| `bundle_config` | `Gemfiles::BundleConfig` |
| `version_range` | `Gemfiles::VersionRange` |
| `plugin_gems` | `Gemfiles::PluginGems` |
| `project_gems` | `Gemfiles::ProjectGems` |
| `database_gems` | `Gemfiles::DatabaseGems` |
| `gem_check` | `Gemfiles::GemCheck` |
| `blocking_gems` | `Gemfiles::BlockingGems` |

Os testes de `test/boto/cli/support/` correspondentes vão para
`test/boto/cli/gemfiles/`.

**Pronto quando:** a suíte do CLI passa com o mesmo número de testes, mais
o teste novo de eager load.

### Task 2: grupo `generators/`

**Depende da:** task 1.

**Objetivo:** mover 21 arquivos para `lib/boto/cli/generators/`, sob
`Boto::CLI::Generators`. Eles são:
- `generator`, que passa a se chamar `Generators::Base`;
- `generated_file`, `blueprint`, `blueprint_builder`, `constant_name`,
  `extension_name` e `plugin_scaffold`;
- `endpoint_blueprint`, `endpoint_builder`, `endpoint_convention` e
  `endpoint_route`;
- `model_blueprint`, `model_builder`, `model_checker`, `model_field` e
  `model_test_data`;
- `migration_blueprint`, `repository_blueprint`, `field_spec`,
  `field_type` e `id_type`.

Os testes vão para `test/boto/cli/generators/`. A pasta fica com 21
arquivos, acima dos ~15 da rule, mas os prefixos (`endpoint_`, `model_`...)
já separam os grupos. Uma subpasta `model/` sombrearia o `Boto::Model`.

### Task 3: grupo `server/`

**Depende da:** task 2.

**Objetivo:** `support/server.rb` vai para `cli/server.rb`, e a classe
`Boto::CLI::Server` não muda de nome. Os outros 12 arquivos vão para
`cli/server/` como `Server::*`, mantendo o nome:
- `service_loop`, `worker_pool`, `process_count`, `reloader`,
  `reloading_app` e `file_watcher`;
- `reactor_monitor`, `request_tracker` e `shutdown_signal`;
- `port_announcement`, `port_plan` e `monitor_token`.

Os testes vão para `test/boto/cli/server/`, e o `server_test` vai para
`test/boto/cli/server_test.rb`.

### Task 4: grupo `frontend/`

**Depende da:** task 3.

**Objetivo:** mover 9 arquivos para `cli/frontend/`, sob
`Boto::CLI::Frontend`. Os nomes novos:

| Arquivo atual | Constante nova |
| --- | --- |
| `frontend_app` | `Frontend::AppFile` |
| `frontend_runner` | `Frontend::Runner` |
| `frontend_client_sync` | `Frontend::ClientSync` |
| `type_script_client` | `Frontend::TypeScriptClient` |
| `type_script_operation` | `Frontend::TypeScriptOperation` |
| `type_script_telemetry` | `Frontend::TypeScriptTelemetry` |
| `type_script_types` | `Frontend::TypeScriptTypes` |
| `vite_process` | `Frontend::ViteProcess` |
| `stale_client_check` | `Frontend::StaleClientCheck` |

O `FrontendApp` não vira `Frontend::App` porque esse nome sombrearia o
`Boto::App`. O `CLAUDE.md` cita `Boto::CLI::FrontendClientSync`; atualize
para o nome novo.

### Task 5: os grupos restantes e o fim do `support/`

**Depende da:** task 4.

**Objetivo:**

| Pasta nova | Namespace | Arquivos |
| --- | --- | --- |
| `cli/deployment/` | `Boto::CLI::Deployment` | `deploy_bundle` vira `GemBundle`; `deploy_preparation` vira `Preparation`; `docker_files` e `docker_packages` mantêm o nome |
| `cli/db/` | `Boto::CLI::Db` | `database_setup` vira `Setup`; `database_tasks` vira `Tasks` |
| `cli/warnings/` | `Boto::CLI::Warnings` | `browser_sample_warning` vira `BrowserSample`; `gateway_root_warning` vira `GatewayRoot`; `monitor_url_warning` vira `MonitorUrl`; `telemetry_gateway_warning` vira `TelemetryGateway`; `loaded_folders_notice` vira `LoadedFolders`; `middleware_name_notice` vira `MiddlewareName`; `legacy_plugin_config` mantém o nome |
| `cli/workspace/` | `Boto::CLI::Workspace` | `affected_projects`, `botofile_editor` e `project_folder`, com o mesmo nome |

No fim, `lib/boto/cli/support/` e `test/boto/cli/support/` ficam vazias e
são apagadas, e a linha `loader.collapse("#{__dir__}/cli/support")` sai do
`lib/boto/cli.rb`.

**Pronto quando:** `grep -rn "cli/support" gems .claude CLAUDE.md` não acha
nada, a não ser em propostas e planos antigos.

### Task 6: dividir o `commands/run.rb`

**Depende da:** task 5. Pode rodar junto com as tasks 7, 8 e 9.

**Objetivo:** o `Commands::Run` fica com a leitura das opções, a validação e
o `call`. O resto sai para duas classes novas:
- a escolha de projetos e portas (`select_projects`, `named_project*`,
  `servable?`, `assign_ports`, `port_entry` e afins) vai para
  `cli/server/run_plan.rb` (`Server::RunPlan`);
- a montagem do reloader e dos watchers (`build_reloader`,
  `code_patterns`, `code_globs` e `manifest_watcher*`) vai para
  `cli/server/reload_setup.rb` (`Server::ReloadSetup`).

As duas classes ganham testes unitários próprios. O `run_test` não muda.

**Pronto quando:** o `run.rb` tem menos de 250 linhas e a suíte passa.

### Tasks 7, 8 e 9: dividir os testes grandes do CLI

**Dependem da:** task 5. As três rodam em paralelo.

Cada teste vira uma pasta com um arquivo por assunto, e cada arquivo fica
abaixo de ~400 linhas. Os helpers comuns vão para um módulo em
`test/support/`, se ainda não existir um. As tasks não mudam asserções,
só movem os testes.

- **Task 7:** `test/boto/cli/commands/generate_test.rb` vira
  `commands/generate/*_test.rb`, um arquivo por gerador (model, endpoint,
  schema, operation, repository, migration e opções).
- **Task 8:** `run_test.rb` vira `commands/run/*_test.rb`, dividido por
  opções, gateway, spa e Vite, reload e processos.
- **Task 9:** `add_test.rb` e `check_test.rb` viram `commands/add/` e
  `commands/check/`.

**Pronto quando:** a contagem de runs e assertions do CLI é igual à de antes
das tasks 7 a 9.

## Fase 2: boto-rb (core)

Antes da task 10, rode o benchmark (skill `benchmark`) com `hello`, `db` e
`hello_telemetry` e guarde os números. Depois da task 10, rode de novo. O
caminho do request não pode mudar.

### Task 10: dividir o `http/app.rb`

**Objetivo:** o `Boto::App` mantém a API pública (`call`, `route_for`,
`api_versions`, `plugins`, `start`, `stop` etc.) e o dispatch:
`dispatch`, `respond`, `run_matched` e `deprecated_response`. O resto vai
para três classes novas:
- `http/app/endpoint_catalog.rb` (`App::EndpointCatalog`): a descoberta, o
  registro e as checagens de versão, prefixo, path params e `skip`;
- `http/app/plugin_lifecycle.rb` (`App::PluginLifecycle`): `start`,
  `drain!` e `stop` dos plugins;
- `http/app/entry_builder.rb` (`App::EntryBuilder`): `entry_for`, o guard,
  o `rate_limit`, o `key_reader` e as pilhas de endpoint e de middleware.

As três classes só rodam no boot. O `app_test` não muda, e cada classe nova
ganha um teste próprio.

### Task 11: dividir `endpoint/endpoint.rb`, `solution/boot.rb` e `configuration.rb`

**Depende da:** task 10.

**Objetivo:** levar cada um para menos de 250 linhas.
- No endpoint, a DSL de classe vai para módulos em `endpoint/dsl/`, e
  `Boto::Endpoint` faz `extend` deles.
- No boot e na configuração, as etapas viram classes em `solution/boot/` e
  `configuration/`.

Os nomes públicos não mudam.

### Task 12: a raiz do `lib/boto/`

**Objetivo:** mover arquivos para pastas que já são collapsed, então os
nomes não mudam:
- `client_ip`, `static_site`, `error_boundary` e `api_version` vão para
  `http/`;
- `project_app` e `project_context` vão para `solution/`.

`test/boto/` acompanha.

### Task 13: dividir os testes grandes do core

**Depende das:** tasks 10, 11 e 12.

**Objetivo:** dividir `configuration_test`, `solution/botofile_test`,
`openapi_test` e `http/app_test` em pastas, como nas tasks 7 a 9.

## Fase 3: boto-rb-gateway

### Task 14: dividir o `monitor.js` e o `panel.css`

**Objetivo:**
- O `assets/monitor.js` vira `assets/monitor/*.js`, um arquivo por peça:
  `api`, `dom`, `charts`, `services`, `routes`, `traces`, `n_plus_one`,
  `runtime`, `frontend` e `main`.
- O `Panel` declara a lista numa constante com a ordem, junta os arquivos no
  boot dentro do mesmo `(function () { "use strict"; ... })();` de hoje e
  serve o resultado em `/_boto/monitor.js`.
- O `assets/panel.css` vira `assets/panel/*.css`, juntados do mesmo jeito.

**Testes:** o `panel_test` confere que o script servido é um só, contém um
trecho de cada parte e que o CSS também vem num arquivo só.

**Pronto quando:** o painel abre no navegador com as abas funcionando. Essa
verificação é feita na revisão.

### Task 15: subpastas de `gateway/`

**Depende da:** task 14.

**Objetivo:**
- Mover `page`, `html_view`, `json_view`, `home`, `env_rows`,
  `service_info` e `masking` para `gateway/panel/`, como `Panel::*`. O
  `panel.rb` continua definindo a classe `Panel`.
- Mover `mounts`, `frontend_proxy`, `health` e `in_process_receiver` para
  `gateway/routing/`, como `Routing::*`.

### Task 16: dividir o `memory_store.rb` e o `queries.rb`

**Depende da:** task 15.

**Objetivo:** dividir os dois por série (rotas, traces, erros, runtime,
browser) em `monitor/memory_store/` e `monitor/queries/`, que já existe.

## Fase 4: boto-rb-telemetry e boto-rb-data

As tasks 17, 18 e 19 rodam em paralelo, porque não têm arquivos em comum.

### Task 17: subpastas de `telemetry/`

**Depende da:** task 16.

**Objetivo:** criar quatro grupos.

| Pasta | Namespace | Arquivos |
| --- | --- | --- |
| `tracing/` | `Telemetry::Tracing` | `span`, `trace`, `trace_buffer`, `trace_context`, `sampler`, `current` |
| `instrumentation/` | `Telemetry::Instrumentation` | `http_spans`, `http_name`, `sql`, `sql_spans`, `plugin_spans`, `operation_tracing`, `query_counter`, `n_plus_ones` |
| `delivery/` | `Telemetry::Delivery` | `batch`, `sender`, `local_sender`, `in_process`, `destination` |
| `metrics/` | `Telemetry::Metrics` | `collector`, `histogram`, `runtime`, `errors`, `database_pool` |

Ficam na raiz o `agent`, as `options`, o `filter`, o `request_log`, o
`version` e a pasta `browser/`.

O gateway (`plugins/gateway.rb`, `gateway/browser_telemetry.rb` e os
testes), o core e os benchmarks que usam essas constantes mudam no mesmo
commit.

### Task 18: subpastas de `migration/`

**Objetivo:** criar três grupos.

| Pasta | Namespace | Arquivos |
| --- | --- | --- |
| `dsl/` | `Migration::Dsl` | `create_table`, `alter_table`, `definition`, `reference`, `identifier`, `raw_context`, `script` |
| `recorders/` | `Migration::Recorders` | `recorder`, `table_recorder`, `alter_recorder`, `table_state`, `table_writer` |
| `plan/` | `Migration::Plan` | `step`, `reversibility`, `problem` |

**Atenção:**
- O `plan.rb` já define `Migration::Plan`: os arquivos do grupo ficam como
  filhos dele.
- O `plan_error`, o `irreversible_error` e o `timestamp_migrator` ficam na
  raiz, porque são erros que o usuário vê e a entrada do `boto db`.

### Task 19: subpastas de `repository/`

**Objetivo:**
- Os erros (`not_found`, `unique_violation`, `foreign_key_violation`,
  `missing_declaration_error`, `missing_id_error` e `schema_mismatch`) vão
  para `repository/errors/`, com `collapse`, porque são públicos e mantêm o
  nome.
- O mapeamento (`model_columns`, `model_lookup`, `model_mapper`,
  `model_schema`, `model_shape`, `column_types`, `type_conversion` e
  `id_generator`) vai para `repository/mapping/`, como
  `Repository::Mapping::*`.
- Ficam na raiz os módulos incluídos em `Boto::Repository`:
  `reading`, `writing`, `including` e `model_writing`.

## Fechamento

Faço eu, depois de cada fase:

- **Revisão:** leio o diff e rodo a suíte da gem com YJIT ligado e
  desligado, comparando a contagem de testes.
- **Commit:** um por task, pela skill `commit`, com tipo `refactor(<gem>)`.
- **Documentação:** atualizo o `CHANGELOG.md` em "Changed" (nomes internos)
  e os caminhos citados no `CLAUDE.md`, nas rules e nas skills.

No fim do plano:
- acrescento a regra de tamanho no `.claude/rules/clean-code.md`;
- marco a proposta e o plano como implementados;
- rodo a skill `sync-claude-context`.
