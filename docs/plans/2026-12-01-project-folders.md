# Plano: pastas livres no projeto

Status: concluído

Proposta aprovada: [0038](../proposals/0038-project-folders.md).

## Objetivo

Carregar toda pasta de código do projeto: as padrão e as do `paths:` como
raiz, as outras como namespace. As ferramentas (`boto g`, `boto db`, reload,
`boto check`) seguem o `paths:` do Botofile.

## Fora de escopo

- Várias pastas por tipo.
- `paths:` no nível da solution.
- Templates `web` e `spa` (ainda sem conteúdo).

## Peça compartilhada: `Boto::ProjectLayout`

Todas as tasks leem as pastas por ela, e ninguém mais usa
`Project::CODE_DIRS`. É uma classe pura em `gems/boto-rb/lib/boto/solution/project_layout.rb`:

```ruby
layout = Boto::ProjectLayout.new(project, dir: "/abs/apps/pedidos")
layout.folder(:models)     # => "domain/models"  (relativa ao projeto; a padrão sem paths:)
layout.roots               # => ["/abs/apps/pedidos/endpoints", "/abs/apps/pedidos/domain/models", ...] (só as que existem)
layout.ignored             # => caminhos absolutos: reservadas, ignore: e os .rb da raiz do projeto
layout.source_dirs         # => pastas de topo carregadas (raízes e namespaces), relativas
```

- `Project::DEFAULT_PATHS`: `{ endpoints: "endpoints", middlewares: "middlewares",
  operations: "operations", models: "models", repositories: "repositories",
  schemas: "schemas", migrations: "db/migrations" }`.
- `Project::RESERVED_DIRS`: `config`, `db`, `test`, `bin`, `tmp`, `log`,
  `vendor`, `public`, `node_modules`, `script` e `scripts`.
- `migrations` não é raiz de código: só o `boto db` e o `boto g migration`
  usam.

## Tasks

### 1. `paths:` no Botofile e o `ProjectLayout`

- **Arquivos:**
  - `gems/boto-rb/lib/boto/solution/project.rb`: membro `paths` (default
    `{}`), `DEFAULT_PATHS` e `RESERVED_DIRS`; `CODE_DIRS` sai.
  - `botofile.rb`: keyword `paths:` no `project`.
  - `botofile/settings.rb`: `declare_paths` com as validações da proposta:
    - chave conhecida, valor String (ou Array de String no `ignore`);
    - relativo, sem `..` nem caminho absoluto;
    - primeiro segmento fora de `RESERVED_DIRS`, exceto `migrations`, que
      pode ficar em `db/`;
    - pastas distintas entre as chaves;
    - declarado duas vezes (keyword e bloco) é erro.
  - `botofile/project_options.rb`: `paths(**options)`.
  - `solution/project_layout.rb` (novo).
  - Testes: `test/boto/solution/botofile_test.rb`, `project_test.rb` e
    `project_layout_test.rb` (novo).
- **Testes:**
  - cada validação com a linha do erro;
  - keyword e bloco;
  - o `ProjectLayout` com e sem `paths:`;
  - a pasta padrão substituída sai das raízes;
  - `ignored` inclui as reservadas, o `ignore:` e os `.rb` da raiz.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`. Os usos de
  `CODE_DIRS` nas outras gems mudam nas tasks 2 a 5; até lá, mantenha
  `CODE_DIRS` como alias de `DEFAULT_PATHS` sem `migrations`, para não quebrar
  o resto. A task 5 remove o alias.

### 2. Loader

- **Arquivos:** `gems/boto-rb/lib/boto/solution/project_loader.rb`.
  - `push_dir` da pasta do projeto com o namespace;
  - `ignore` de `layout.ignored`;
  - `push_dir` de cada `layout.roots` (raízes aninhadas);
  - recusa uma raiz cujo `realpath` saia da pasta do projeto (link
    simbólico), com erro que cita o projeto e a chave.
  - Testes em `test/boto/solution/project_loader_test.rb` e um boot em
    `boot_test.rb`.
- **Testes:**
  - `utils/money.rb` vira `Pedidos::Utils::Money`;
  - `models/order.rb` vira `Pedidos::Order`;
  - com `paths: { models: "domain/models" }`, `domain/models/order.rb` vira
    `Pedidos::Order`, `domain/services/x.rb` vira `Pedidos::Domain::Services::X`
    e `models/legacy.rb` vira `Pedidos::Models::Legacy`;
  - nada de `config/`, `test/`, `scripts/`, `ignore:` nem `.rb` da raiz;
  - `unload` e reload de arquivo de pasta extra;
  - link simbólico para fora é recusado.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 3. Isolamento

- **Arquivos:** `gems/boto-rb/lib/boto/solution/isolation.rb`.
  `source_paths` varre `layout.source_dirs`, `config` e `test`, no lugar do
  `SOURCE_DIRS` fixo. Testes em `test/boto/solution/isolation_test.rb`.
- **Testes:**
  - acesso sem referência em `utils/` é acusado;
  - em pasta do `paths:` também;
  - pasta do `ignore:` não é varrida.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 4. Generators e `boto db`

- **Arquivos** em `gems/boto-rb-cli/lib/boto/cli/support/`:
  - `blueprint.rb` e `repository_blueprint.rb`: a pasta de cada tipo vem do
    layout. O teste espelha o caminho real (`test/domain/models/order_test.rb`).
  - `migration_blueprint.rb` e `database_tasks.rb`: `migrations` do layout.
  - `project_folder.rb`: `schema?`, `model?` e `clashing_path` pelo layout.
  - Quem instancia esses objetos (`commands/generate.rb`, `commands/db.rb`)
    passa o projeto ou o layout.
  - Testes: `test/boto/cli/commands/generate_test.rb`, `db_test.rb` e os
    testes dos suportes.
- **Testes:**
  - `boto g` de model, schema, endpoint, operation, repository e migration
    com `paths:` grava no lugar declarado;
  - sem `paths:`, igual a hoje;
  - `boto db migrate` e `status` leem a pasta declarada.
- **Depende de:** 1.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 5. Reload e `boto check`

- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/commands/run.rb`: `code_patterns` usa o
    layout. O glob cobre todo `.rb` do projeto fora das ignoradas, mais
    `config/**/*.rb` e os `.env`.
  - `commands/check.rb` e um suporte novo `support/loaded_folders_notice.rb`:
    lista as pastas de topo carregadas fora das padrão e do `paths:`, como
    aviso, sem falhar. Exemplo:
    `pedidos: utils/ is loaded as Pedidos::Utils (0.28); add it to paths ignore: if it is not code`.
  - Remove o alias `CODE_DIRS` da task 1.
  - Testes: `run_test.rb` e `check_test.rb`.
- **Testes:**
  - o reload pega mudança em `utils/` e em `domain/models/`;
  - ignora `scripts/`;
  - o check lista `utils/` e não lista as padrão, as do `paths:` nem as
    ignoradas.
- **Depende de:** 1, 2 e 4 (o alias só sai quando ninguém o usa).
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 6. Docs, CHANGELOG e E2E

- **Arquivos:**
  - `README.md`: a estrutura do projeto e uma seção "Organizando o projeto";
  - `CHANGELOG.md`: Unreleased, com Added (`paths:`, pastas livres) e
    Changed (pastas extras carregadas, o que conferir);
  - `CLAUDE.md`, pela skill `sync-claude-context` no fechamento.
- **E2E:**
  - uma solution com `domain/models`, `infra/repositories`,
    `infra/db/migrations`, `utils/` e `scripts/`;
  - `boto g model` e `boto g repository`, `boto db migrate`;
  - `boto run`, com reload ao editar `utils/`;
  - `boto check`, com o aviso do `utils/`;
  - `boto deploy prepare` e `boto deploy`, com o request usando
    `Pedidos::Utils::Money` e `Pedidos::Order`.
- **Depende de:** 1 a 5.

## Ordem

- 1 primeiro.
- Depois 2, 3 e 4 em paralelo (arquivos distintos).
- Depois 5, por fim 6.
