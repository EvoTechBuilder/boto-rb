# 0042: organização das pastas e dos arquivos das gems

Status: implementada

## Problema

As gems cresceram sem que as pastas acompanhassem. Medição na 0.30.0:

**Pastas com muitos arquivos `.rb` diretos:**

| Pasta | Arquivos |
| --- | --- |
| `boto-rb-cli/lib/boto/cli/support/` | 77 (o teste tem 56) |
| `boto-rb-telemetry/lib/boto/telemetry/` | 29 (o teste tem 26) |
| `boto-rb/lib/boto/` | 24 (o teste tem 29) |
| `boto-rb-data/lib/boto/migration/` | 19 |
| `boto-rb-data/lib/boto/repository/` | 18 |
| `boto-rb-gateway/lib/boto/gateway/` | 15 |

**Arquivos longos (linhas):**

| Arquivo | Linhas |
| --- | --- |
| `gateway/assets/monitor.js` | 1052 |
| `gateway/assets/panel.css` | 737 |
| `boto/http/app.rb` | 632 |
| `cli/commands/run.rb` | 352 |
| `boto/endpoint/endpoint.rb` | 333 |
| `boto/solution/boot.rb` | 320 |
| `boto/configuration.rb` | 271 |

**Testes longos:**

| Teste | Linhas |
| --- | --- |
| `cli/commands/generate_test.rb` | 1312 |
| `cli/commands/run_test.rb` | 1035 |
| `cli/commands/add_test.rb` | 707 |
| `cli/commands/check_test.rb` | 680 |
| `boto/configuration_test.rb` | 608 |
| `boto/solution/botofile_test.rb` | 594 |
| `boto/openapi_test.rb` | 569 |
| `boto/http/app_test.rb` | 543 |

Um arquivo de 77 vizinhos não diz a que parte do CLI pertence, e uma classe
de 600 linhas mistura descoberta de endpoints, ciclo de vida dos plugins e
dispatch. Isso torna cada mudança mais cara de ler e de revisar.

## API pública

Nada muda para quem usa o Boto. Continuam com o mesmo nome e o mesmo
comportamento:

- `Boto::Endpoint`, `Boto::App`, `Boto::Schema`, `Boto::Model` e
  `Boto::Operation`;
- `Boto::Middleware`, `Boto::Plugin` e os plugins (`plugin.use :nome`);
- `Boto::Authentication::*`, `Boto::Repository` e os erros dele
  (`Boto::Repository::NotFound` etc.);
- `Boto::Migration.define`, `Boto::ClientIp` e `Boto::WebVitals`;
- os comandos do CLI e os arquivos gerados nas solutions.

### O que conta como interno

Uma constante é interna quando nenhum README, nenhum CHANGELOG e nenhum
template gerado a citam para o usuário. É o caso das classes de
`cli/support/`, das peças do agente (`Boto::Telemetry::Sampler`,
`Boto::Telemetry::Sender`...), das peças do monitor e dos módulos incluídos
em `Boto::Repository`. Essas podem mudar de nome. Quando uma delas é usada
por outra gem do repositório, como o gateway usando
`Boto::Telemetry::Browser`, as duas mudam no mesmo commit.

### Regra nova em `.claude/rules/clean-code.md`

- **Arquivo de código:** acima de ~250 linhas, divida.
- **Arquivo de teste:** acima de ~400 linhas, divida por assunto, numa pasta
  com o nome do arquivo original (`generate_test.rb` vira
  `generate/model_test.rb`, `generate/endpoint_test.rb`...).
- **Pasta:** acima de ~15 arquivos diretos, agrupe por assunto.
  `cli/commands/` é a exceção, porque cada comando é um arquivo.
- **Pasta espelha namespace.** Só use `collapse` quando o nome for API
  pública e não puder mudar.

## Estrutura

### Fase 1: boto-rb-cli

O `support/` some, e o `loader.collapse("cli/support")` sai junto. Cada
grupo vira uma pasta sob `cli/` com namespace próprio.

| Pasta nova | Namespace | O que vai para lá |
| --- | --- | --- |
| `cli/bundle/` | `Boto::CLI::Bundle` | `gemfile_*`, `merged_gem`, `projects_gemfile`, `root_gemfile`, `project_gemfile*`, `bundle_config`, `version_range`, `plugin_gems`, `project_gems`, `database_gems`, `gem_check`, `blocking_gems` |
| `cli/generators/` | `Boto::CLI::Generators` | `generator`, `generated_file`, `blueprint*`, `*_blueprint`, `*_builder`, `endpoint_*`, `field_*`, `model_*`, `id_type`, `constant_name`, `extension_name`, `plugin_scaffold` |
| `cli/server/` | `Boto::CLI::Server` | `server` (vira `Server::Falcon` ou similar), `service_loop`, `worker_pool`, `process_count`, `reloader`, `reloading_app`, `file_watcher`, `reactor_monitor`, `request_tracker`, `shutdown_signal`, `port_*`, `monitor_token` |
| `cli/frontend/` | `Boto::CLI::Frontend` | `frontend_*` (sem o prefixo), `type_script_*`, `vite_process`, `stale_client_check` |
| `cli/deploy/` | `Boto::CLI::Deploy` | `deploy_*`, `docker_files` e `docker_packages` |
| `cli/database/` | `Boto::CLI::Database` | `database_setup` e `database_tasks` |
| `cli/warnings/` | `Boto::CLI::Warnings` | `*_warning`, `*_notice` e `legacy_plugin_config` |
| `cli/solution/` | `Boto::CLI::Solution` | `affected_projects`, `botofile_editor` e `project_folder` |

O prefixo que repete o nome da pasta sai do nome do arquivo:
`frontend/client_sync.rb` vira `Boto::CLI::Frontend::ClientSync`. Os
testes vão para `test/boto/cli/<pasta>/`.

O `commands/run.rb` fica só com a leitura das opções e a orquestração. A
escolha de projetos e portas vai para `server/run_plan.rb`, e a montagem do
reloader e dos watchers vai para `server/reload_setup.rb`.

Os testes `generate_test`, `run_test`, `add_test` e `check_test` são
divididos por assunto, cada um na sua pasta.

### Fase 2: boto-rb (core)

Aqui quase tudo é API pública, então os nomes não mudam. O que acontece:

- **Pastas com `collapse`:** a raiz `lib/boto/` passa a ter só os pontos de
  entrada e as pastas. Por exemplo, `client_ip` e `static_site` vão para
  `http/`, que já é collapsed, e `project_app`, `project_context` e
  `auto_plugins` vão para `solution/`.
- **`http/app.rb`:** o `Boto::App` fica com `call`, o dispatch e a API
  pública.
  - A descoberta e o registro dos endpoints, com as checagens de versão,
    prefixo e `skip`, vão para `http/app/endpoint_catalog.rb`.
  - O ciclo de vida dos plugins (`start`, `drain!`, `stop`) vai para
    `http/app/plugin_lifecycle.rb`.
  - A montagem do `Entry`, com o guard, o `rate_limit` e as pilhas, vai para
    `http/app/entry_builder.rb`.
  - Tudo isso acontece no boot.
- **`endpoint.rb`, `solution/boot.rb` e `configuration.rb`:** são divididos
  do mesmo jeito, separando as partes que rodam no boot.
- **Testes:** os quatro grandes do core são divididos por assunto.

### Fase 3: boto-rb-gateway

- **`monitor.js`:** vira `assets/monitor/*.js`, um arquivo por aba ou peça
  (`api.js`, `charts.js`, `routes.js`, `traces.js`, `frontend.js`...).
  - O `Panel` lê os arquivos numa ordem fixa, declarada numa constante, e os
    junta no boot dentro do mesmo IIFE de hoje.
  - O navegador continua fazendo um request para `/_boto/monitor.js`.
- **`panel.css`:** vira `assets/panel/*.css`, juntados no boot do mesmo
  jeito.
- **`gateway/`:** os 15 arquivos se dividem em dois grupos.
  - O painel (`panel`, `page`, `html_view`, `json_view`, `home`,
    `env_rows`, `service_info` e `masking`) vai para `gateway/panel/`.
  - O roteamento (`mounts`, `frontend_proxy`, `health` e
    `in_process_receiver`) vai para `gateway/routing/`.
- **`memory_store.rb` e `queries.rb`:** acima de 200 linhas, são divididos
  por série.

### Fase 4: boto-rb-telemetry e boto-rb-data

- **`telemetry/`:** se divide em quatro pastas.
  - `tracing/`: `span`, `trace`, `trace_buffer`, `trace_context`,
    `sampler` e `current`.
  - `instrumentation/`: `http_spans`, `http_name`, `sql`, `sql_spans`,
    `plugin_spans`, `operation_tracing`, `query_counter` e `n_plus_ones`.
  - `delivery/`: `batch`, `sender`, `local_sender`, `in_process` e
    `destination`.
  - `metrics/`: `collector`, `histogram`, `runtime`, `errors` e
    `database_pool`.
  - Ficam na raiz o `agent`, as `options`, o `filter`, o `request_log` e a
    pasta `browser/`.
  - O gateway acompanha os nomes novos no mesmo commit.
- **`migration/`:** se divide em três pastas.
  - `dsl/`: `create_table`, `alter_table`, `definition`, `reference`,
    `identifier`, `raw_context` e `script`.
  - `recorders/`: os `*_recorder`, `table_state` e `table_writer`.
  - `plan/`: `plan`, `plan_error`, `step`, `reversibility`, `problem` e
    `irreversible_error`.
- **`repository/`:**
  - Os erros públicos vão para `repository/errors/`, com `collapse`, e
    mantêm o nome.
  - O mapeamento de model (`model_*`, `column_types`, `type_conversion` e
    `id_generator`) vai para `repository/mapping/`.

As gems pequenas (security, redis, scalar, swaggerui) já estão dentro dos
limites e não mudam.

## Fase do roadmap

Fase 3, antes do template `web`. O template web vai acrescentar código ao
CLI e ao core, e é melhor que ele já encontre as pastas organizadas.

## Performance

- **Por request:** nada muda. O dispatch do `Boto::App` continua no mesmo
  método e as peças extraídas só rodam no boot. O benchmark de `hello` e de
  `db` roda antes e depois da fase 2, que é a única que mexe no caminho
  quente.
- **No boot:** o Zeitwerk carrega os mesmos arquivos, em pastas diferentes.
  O gateway junta o JS e o CSS uma vez, no boot, em vez de ler um arquivo
  só.

## Segurança

Nada muda no comportamento. O `Panel` serve um conteúdo montado de uma
lista fixa de arquivos, sem nenhum caminho vindo do request, então não abre
path traversal.

## Compatibilidade

- **Semver:** é uma minor (0.31.0). A API pública não muda.
- **CHANGELOG:** uma entrada em "Changed", avisando que as classes internas
  do CLI, do agente, do monitor e das migrations mudaram de nome e de pasta.
  Um plugin de terceiro que dependia delas precisa acompanhar.
- **`.claude/`:** o `CLAUDE.md` e as rules que citam caminhos
  (`cli/support/...`, `Boto::CLI::FrontendClientSync`) são atualizados no
  fim de cada fase.

## Testes planejados

- **Cada fase é só um refactor:** a suíte inteira fica verde, com YJIT
  ligado e desligado, sem mudar o que os testes verificam. Só os caminhos e
  os nomes mudam.
- **Contagem de testes:** antes e depois de cada fase, o número de testes e
  de asserções é o mesmo, para garantir que nenhum teste se perdeu na
  divisão.
- **Eager load:** um teste de `Zeitwerk::Loader.eager_load_all` por gem
  pega constante e arquivo com nomes que não batem.
- **Painel:** o teste do `Panel` confere que o `/_boto/monitor.js`
  continua sendo um script só e contém todas as partes. A verificação no
  navegador fica a cargo do E2E da 0041.

## Alternativas descartadas

- **Usar `collapse` em todas as pastas novas:** os nomes não mudariam, mas
  a pasta deixaria de dizer qual é o namespace, o que contraria a convenção
  do projeto.
- **ES modules no `monitor.js`:** exigiria reescrever o estado
  compartilhado do IIFE e trocar um request por vários. Juntar os arquivos
  no boot dá a mesma organização com um diff menor.
- **Build do JS com Node ou esbuild:** acrescentaria Node ao gateway, que
  hoje não tem.
- **Falhar a CI por tamanho de arquivo:** o limite é uma orientação, não
  uma regra dura. Fica na rule.
- **Fazer tudo num commit só:** a revisão ficaria impossível. Cada fase é
  dividida em tasks, e cada task tem o seu commit.
