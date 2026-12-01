# Plano: `config/plugins.rb` e ordem de declaração

Status: concluído (2026-11-30)

Proposta aprovada: [0034](../proposals/0034-plugin-declaration-order.md).

## Objetivo

Plugins declarados em `config/plugins.rb` (`Boto::Plugin.configure do |plugin|`)
rodam na ordem das linhas, dentro dos grupos global e de endpoint; cada
ambiente ganha a pasta `config/environments/<env>/` com `app.rb` e
`plugins.rb`. O formato antigo funciona com aviso até a 1.0.

## Fora de escopo

Remover `app.use` e `environments/<env>.rb` (1.0), migração automática dos
arquivos de projetos existentes.

## Tasks

Comando de teste (com e sem `RUBY_YJIT_ENABLE=1`):
`cd gems/<gem> && rtk bypass bundle exec rake test`

### 1. Ordem pela declaração

- **Arquivos:** `gems/boto-rb/lib/boto/plugin.rb` (remove `ORDER` e
  `order_index`), `gems/boto-rb/lib/boto/configuration.rb`
  (`build_plugins` sem `sort_by`), `gems/boto-rb/lib/boto/http/app.rb`
  (`ordered` sai; `endpoint_plugins_for` põe o `authenticate` no índice do
  `:auth` do projeto, ou no início), testes em `gems/boto-rb/test` que citam
  `ORDER` (`plugin_test.rb`, `plugins/openapi_test.rb`,
  `solution/boot_configuration_test.rb`) e onde mais a suíte depender da
  ordem fixa.
- **Testes:** globais em duas ordens diferentes geram pilhas diferentes;
  `:rate_limit` antes de `:auth` roda antes, e o contrário; plugin de
  endpoint declarado antes de um global roda depois dele; redeclarar em
  outra fase mantém a posição; `authenticate` na posição do `:auth` e, sem
  `:auth`, no início.
- **Depende de:** nada.

### 2. `Boto::Plugin.configure` e os arquivos novos

- **Arquivos:** `gems/boto-rb/lib/boto/plugin.rb` (`self.configure`),
  `gems/boto-rb/lib/boto/plugin/declarations.rb` (novo: `use`, `remove`,
  `env`, `env_name`, delegando à `Configuration`),
  `gems/boto-rb/lib/boto/configuration.rb` (fases `app`, `plugins`,
  `legacy_environment`, `environment_app`, `environment_plugins`; o
  `Configuration.load` aceita até 5 caminhos; guarda se houve `app.use` e
  se o arquivo antigo do ambiente foi carregado),
  `gems/boto-rb/lib/boto/solution/boot.rb` (`config_paths` na ordem
  `config/app.rb`, `config/plugins.rb`, `environments/<env>.rb`,
  `environments/<env>/app.rb`, `environments/<env>/plugins.rb`; avisos no
  `warn_output` uma vez por projeto), testes.
- **Avisos:**
  `[boto] <projeto>: app.use is deprecated; declare plugins in config/plugins.rb (Boto::Plugin.configure)`
  e
  `[boto] <projeto>: config/environments/<env>.rb is deprecated; move it to config/environments/<env>/app.rb and plugins.rb`.
- **Testes:** `Boto::Plugin.configure` fora do boot levanta
  `OutsideBootError`; ordem de carga dos 5 arquivos (o último vence nas
  opções); arquivos ausentes pulados; `plugin.env`/`plugin.env_name` iguais
  aos do `app`; `app.use` funciona e avisa uma vez; o arquivo antigo carrega
  e avisa; redeclarar no mesmo arquivo continua sendo erro.
- **Depende de:** 1 (mesmos arquivos).

### 3. Templates e mensagens

- **Arquivos:**
  - `gems/boto-rb-cli/templates/webapi/config/plugins.rb.erb` (novo, com os
    plugins de hoje na mesma ordem e o comentário sobre ordem e `:health`
    antes de `:hosts`), `config/app.rb.erb` (só comentários de exemplo),
    `config/environments/{development,test,production}/plugins.rb.erb`
    (convertidos dos `.rb.erb` de hoje, que saem);
  - o mesmo em `gems/boto-rb-gateway/lib/boto/templates/gateway/files/config/`;
  - `gems/boto-rb-cli/templates/plugin/template/.../files/config/` (template
    do `boto plugin new`);
  - `gems/boto-rb-cli/templates/solution/AGENTS.md.erb` (regra dos plugins);
  - mensagens que mandam usar `app.use` no `config/app.rb`:
    `gems/boto-rb-cli/lib/boto/cli/commands/db.rb`,
    `gems/boto-rb-data/lib/boto/database/missing_database_error.rb`,
    `gems/boto-rb-cli/lib/boto/cli/support/gem_check.rb` (se cita o arquivo);
  - testes de `add`, `plugin new`, gateway e bin scripts que conferem esses
    arquivos.
- **Testes:** projeto gerado tem os arquivos novos, todos passam em
  `ruby -c`, sobe em development, test e production sem aviso de
  depreciação; mensagens citam o `config/plugins.rb`.
- **Depende de:** 2.

### 4. Avisos no `boto check`

- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`,
  `gems/boto-rb-cli/lib/boto/cli/support/legacy_plugin_config.rb` (novo:
  `LEGACY_ORDER` com a ordem antiga e os três avisos), testes.
- **O quê:** por projeto, avisa (sem mudar o status) quando a configuração
  usa `app.use`, quando existe `config/environments/<env>.rb` e quando a
  ordem dos plugins da pilha difere da `LEGACY_ORDER`.
- **Testes:** cada aviso aparece no caso certo e some no projeto gerado
  pelos templates novos; status de saída igual.
- **Depende de:** 2 (lê o que a `Configuration` guarda).

### 5. Docs e E2E

- **Arquivos:** `README.md` (configuração por ambiente, "Ordem de execução",
  todos os exemplos `app.use`), `CHANGELOG.md` (Added, Changed, Deprecated,
  com migração), `gems/boto-rb-security/README.md` e os READMEs das gems de
  plugin, se citarem `app.use`.
- **E2E:** solution nova com `webapi`, `boto run` e `boto test`; projeto
  antigo (com `app.use` e `environments/development.rb`) sobe e avisa;
  `boto check` nos dois.
- **Depende de:** 3 e 4.

### 6. CI só quando o código das gems muda

- **Arquivos:** `.github/workflows/ci.yml`.
- **O quê:** `paths:` no `push` (branch `main`) e no `pull_request`:
  - `gems/**`;
  - o que muda o resultado dos testes sem estar em `gems/`: `Gemfile`,
    `Gemfile.lock`, `Rakefile`, `.ruby-version` e o próprio
    `.github/workflows/ci.yml`;
  - `benchmarks/**`, porque o job de benchmark testa esse código.

  Push de tag (`v*`) sempre roda: o GitHub não aplica `paths:` a tags, então
  a publicação no RubyGems não depende disso. Um comentário no `ci.yml`
  registra esse ponto.
- **Testes:** `actionlint` (ou validação do YAML) passa; depois do push, um
  commit só em `docs/` não dispara a CI, e um em `gems/` dispara.
- **Depende de:** nada (pode rodar junto da 1).

## Ordem

6 a qualquer momento; 1 → 2 → 3 e 4 em paralelo → 5, suíte completa, `sync-claude-context`
(CLAUDE.md e as rules/skills que citam `app.use` e a ordem fixa).
