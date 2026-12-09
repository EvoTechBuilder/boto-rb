# Plano: remover as depreciações da 1.0

Status: concluído (2026-12-09)

Proposta: [0054](../proposals/0054-remove-deprecations-for-1-0.md) (aprovada; o `url:` sai do plugin e o `database.yml` ganha os campos e as opções do PostgreSQL).

## Objetivo

Tirar as cinco formas antigas que ainda funcionam com aviso. São elas:
`app.use`, `config/environments/<env>.rb`, os aliases de middleware sem
`Middlewares`, os aliases `Boto::Plugins::Auth::*` e o `:database, url:`.
Também saem os avisos de migração do `boto check`. As formas que ignoradas
desligariam configuração passam a dar erro no boot, com a correção na
mensagem.

## Fora de escopo

- O selo de experimental do `boto-rb-web`.
- O spa da 0040 sem `config/plugins.rb`.
- A recusa de `services/`.
- A troca de versão: as remoções ficam no `[Unreleased]` até a skill
  `release`.

## Tasks

### 1. Core: `app.use` e arquivo único por ambiente

**Objetivo:**
- `Configuration#use` passa a levantar `Boto::Configuration::RemovedError`
  (subclasse de `Boto::App::BootError`). A mensagem diz que o `app.use` foi
  removido na 1.0, com o arquivo e a linha (`caller_locations`), e a
  correção é declarar o plugin no `config/plugins.rb` com
  `Boto::Plugin.configure`.
- Sai a fase `LEGACY_ENVIRONMENT_PHASE`, junto com `legacy_use?`,
  `legacy_environment_file?` e `@legacy_use`.
- O `Boot` perde o `warn_legacy_formats` e as constantes `LEGACY_*`. No
  lugar, levanta `RemovedError` quando existe
  `config/environments/<env>.rb`, com a correção: mover para
  `config/environments/<env>/app.rb` e `plugins.rb`.
- O uso programático (testes e benchmarks) passa para o `declare_plugin`.

**Arquivos:**
- `gems/boto-rb/lib/boto/configuration.rb`
- `gems/boto-rb/lib/boto/solution/boot.rb`
- Os testes de `gems/boto-rb/test` que usam `use` ou o arquivo único:
  - `auto_plugins_test.rb`
  - `configuration/plugins_declaration_test.rb`
  - `configuration/files_test.rb`
  - `configuration/plugins_build_test.rb`
  - `plugin/declarations_test.rb`
  - `solution/boot_configuration_test.rb`
  - `solution/boot_environment_test.rb`
  - `solution/boot_load_order_test.rb`
  - `solution/boot/warnings_test.rb`
  - `support/configuration_helpers.rb`
- `benchmarks/apps/boto/{db_auth,db_auth_redis,hello_telemetry,hello_telemetry_plugins}.ru`

**Testes:**
- `app.use` no `config/app.rb` levanta `RemovedError` com arquivo e linha.
- `config/environments/production.rb` presente levanta `RemovedError`.
- `<env>/app.rb` e `<env>/plugins.rb` seguem funcionando.
- Nenhum aviso de depreciação é impresso.

**Dependências:** nenhuma.

**Comando:** `cd gems/boto-rb && bundle exec rake test`, e
`cd benchmarks && bundle exec ruby -Itest -e 'Dir["test/**/*_test.rb"].each { require_relative _1 }'`.

### 2. Core: aliases de middleware

**Objetivo:**
- Apagar `Boto::LegacyMiddlewareAliases` e o `extend` no `ProjectLoader`.
- O `MISNAMED_MIDDLEWARE_FIX` perde a frase "references to ... keep working,
  with a warning, until 1.0" e fica só com "rename the class to X".

**Arquivos:**
- `gems/boto-rb/lib/boto/solution/legacy_middleware_aliases.rb` (apagar)
- `gems/boto-rb/lib/boto/solution/project_loader.rb`
- Quem faz `require` do arquivo apagado (procure por
  `legacy_middleware_aliases`)
- `gems/boto-rb/test/boto/solution/project_loader_test.rb`

**Testes:**
- `Projeto::RequestId` levanta `NameError`.
- `Projeto::Middlewares::RequestId` resolve.
- A mensagem do arquivo com nome errado não cita o nome antigo.

**Dependências:** nenhuma. Não toca arquivos da task 1.

**Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 3. Security: aliases `Boto::Plugins::Auth::*`

**Objetivo:** tirar o `const_missing`, o `DEPRECATED_ALIASES` e o controle de
avisos de `Boto::Plugins::Auth`.

**Arquivos:**
- `gems/boto-rb-security/lib/boto/plugins/auth.rb`
- `gems/boto-rb-security/test/boto/plugins/auth_test.rb`

**Testes:**
- `Boto::Plugins::Auth::Bearer` levanta `NameError`.
- `strategy: :bearer` e as subclasses de `Boto::Authentication::*` seguem
  funcionando.

**Dependências:** nenhuma.

**Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 4a. Data: `database.yml` completo

**Objetivo:** o `ConnectionSettings` passa a aceitar estas chaves (proposta
0054, seção "`config/database.yml` completo"):

- `url`, `adapter`, `host`, `port`, `database`, `username`, `password`,
  `pool` e `pool_timeout`.
- Do PostgreSQL: `sslmode`, `sslrootcert`, `connect_timeout`, `search_path`,
  `encoding` e `application_name`.
- `driver_options`, que precisa ser um Hash.

Regras:

- A `url` e os campos podem vir juntos, e os campos vencem.
- O `adapter` só é exigido sem `url`.
- O `user` vira chave desconhecida, com a dica "use username".
- Chave desconhecida continua sendo erro, sem mostrar valores.
- `Settings` passa a ter `url` (String ou `nil`, ancorada pelo `SqliteUrl`
  quando for sqlite), `options` (Hash de símbolos, sem `url` e sem `pool`) e
  `pool`.
- `Connections.open(url, options, max_connections:, logger:)` chama
  `Sequel.connect(url, **options, ...)` quando há `url`, ou
  `Sequel.connect(options.merge(...))` quando não há.
- O `management-ui/setup.rb` chama `Connections.open` só com a url e passa
  a mandar `{}` nas opções.

**Arquivos:**
- `gems/boto-rb-data/lib/boto/database/connection_settings.rb`
- `gems/boto-rb-data/lib/boto/database/connections.rb`
- `gems/boto-rb-management-ui/lib/boto/management_ui/setup.rb`
- `gems/boto-rb-data/test/boto/database/config_file_test.rb`
- `gems/boto-rb-data/test/boto/database/connections_test.rb`

**Testes:**
- `url` sozinha.
- Campos sozinhos, com `username` chegando ao Sequel como `user` (o próprio
  Sequel converte).
- `url` com `password` separada: a opção chega e vence.
- Cada chave do PostgreSQL chega às opções.
- `driver_options` que não é Hash dá erro.
- `user` dá erro com a dica.
- Chave desconhecida dá erro sem valores.
- Uma conexão sqlite real abre pelas opções.

**Dependências:** nenhuma.

**Comando:** `cd gems/boto-rb-data && bundle exec rake test`, e
`cd gems/boto-rb-management-ui && bundle exec rake test`.

### 4b. Data: remover o `:database, url:`

**Objetivo:**
- Tirar o `configure_url`, o `resolve_url`, o `URL_MESSAGE` e o
  `DEPRECATED_URL_MESSAGE` do plugin.
- Um `url:` passa a levantar `ArgumentError` com a mensagem: "database:
  url: was removed in 1.0; move it to config/database.yml".
- O `NO_SOURCE_MESSAGE` passa a pedir só o `config/database.yml`.
- O `warn_output:` sai, se ficar sem uso.
- O plugin guarda `settings.url` e `settings.options` e chama o
  `Connections.open` novo. O resumo do health e do boot (`masked_url` e
  `SUMMARY_KEYS`) continua sem mostrar a senha.
- Os testes que montavam o plugin com `url:` passam a escrever um
  `config/database.yml` num diretório temporário (como o
  `auto_plugin_test.rb` já faz) e passar o `project_dir:`.

**Arquivos:**
- `gems/boto-rb-data/lib/boto/plugins/database.rb`
- `gems/boto-rb-data/test/boto/plugins/database_test.rb`
- `gems/boto-rb-data/test/boto/plugins/database_model_shape_test.rb`
- `gems/boto-rb-data/test/integration/database_health_test.rb`
- `gems/boto-rb-data/test/integration/repository_boot_test.rb`
- `gems/boto-rb-management-ui/test/support/panel_fakes.rb`

**Testes:**
- `url:` levanta `ArgumentError` com a correção.
- O `database.yml` segue funcionando, com `pool:` do arquivo e da opção.
- Sem o arquivo, o boot levanta com a mensagem nova.
- O resumo não mostra a senha, tanto pela `url` quanto pelo `password`.

**Dependências:** 4a.

**Comando:** `cd gems/boto-rb-data && bundle exec rake test`, e
`cd gems/boto-rb-management-ui && bundle exec rake test`.

### 5. CLI: avisos de migração e fixtures

**Objetivo:**
- Apagar `Warnings::LegacyPluginConfig` e `Warnings::MiddlewareName`, com os
  testes deles, e as chamadas no `commands/check.rb`.
- O `gem_check.rb` perde o `LEGACY_CONFIG` e passa a apontar sempre para o
  `config/plugins.rb`.
- As fixtures de teste com `app.use` ou `:database, url:` passam para o
  `config/plugins.rb` e o `config/database.yml`.

**Arquivos:**
- `gems/boto-rb-cli/lib/boto/cli/warnings/legacy_plugin_config.rb` (apagar)
- `gems/boto-rb-cli/lib/boto/cli/warnings/middleware_name.rb` (apagar)
- `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`
- `gems/boto-rb-cli/lib/boto/cli/gemfiles/gem_check.rb`
- Testes:
  - `gems/boto-rb-cli/test/boto/cli/warnings/legacy_plugin_config_test.rb` (apagar)
  - `gems/boto-rb-cli/test/boto/cli/warnings/middleware_name_test.rb` (apagar)
  - `gems/boto-rb-cli/test/boto/cli/commands/check/warnings_test.rb`
  - `gems/boto-rb-cli/test/support/check_command_helpers.rb`
  - `gems/boto-rb-cli/test/boto/cli/workspace/project_folder_test.rb`
  - `gems/boto-rb-cli/test/boto/cli/commands/plugin_test.rb`
  - `gems/boto-rb-cli/test/boto/cli/commands/db_test.rb`
  - `gems/boto-rb-cli/test/boto/cli/commands/test_test.rb`

**Testes:**
- O `boto check` de um projeto migrado não imprime aviso de migração.
- O `boto check` de um projeto com `app.use` falha com a mensagem do
  `RemovedError`.
- Um plugin sem gem aponta para o `config/plugins.rb`.

**Dependências:** tasks 1 e 4b.

**Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 6. Site, CHANGELOG e contexto (sem subagente)

**Objetivo:**
- **Site:** tirar as menções às formas antigas nas duas línguas e criar a
  seção "Migrando para a 1.0" na página de plugins. As páginas são
  `guide/plugins`, `guide/authentication`, `guide/database`,
  `guide/running`, `reference/configuration` e `reference/plugins`.
- **CHANGELOG:** uma seção `### Removed` no `[Unreleased]`.
- **Contexto:** a skill `sync-claude-context`.

**Dependências:** tasks 1 a 5.

**Comando:** a suíte completa (`bundle exec rake test` na raiz), com YJIT
ligado e desligado.
