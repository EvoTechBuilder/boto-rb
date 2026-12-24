---
title: CLI
parent: Reference
lang: en
permalink: /reference/cli/
nav_order: 1
---

# CLI

Each `boto` command, with its synopsis, what it does and the options the code accepts. In the default column, `—` means the option has no default value.

## Global options

| Flag | Default | Description |
|---|---|---|
| `-h`, `--help` | — | Shows the general help. With a command before it (`boto new -h`), shows that command's help and runs nothing. |
| `-v`, `--version` | — | Shows the version of the CLI and of Ruby. |

`boto help <command>` shows the options of a command, and `boto g` is the shortcut for `boto generate`.

`boto` runs from any folder of the solution: it looks for the `Botofile` in the current folder and in the ones above it. In the commands that take a project (`run`, `test`, `check`, `openapi`, `db`, `generate`, `console`, `client`, `deploy prepare`), the default project is the one whose folder you are in and, outside a project folder, the one in the `BOTO_PROJECT` variable. A project passed in the command wins. Relative paths in the arguments (`openapi -o`, `deploy prepare --out`) start from the folder where the command was typed. Inside a solution, the `boto` installed as a gem hands the command over to the solution's `bin/boto`, which runs the framework version of its `Gemfile.lock`. See [Environment variables]({{ '/reference/environment/' | relative_url }}).

## `boto new`

Synopsis: `boto new <name> [--database DRIVER] [--dev-container]`

Creates the solution `<name>`, with Botofile, Gemfile, `bin/`, `.dockerignore` and `.rubocop.yml`. The `.rubocop.yml` inherits Boto's style from `boto-rb-cli`, and the Gemfile gets RuboCop in its `development` and `test` group. There are no standalone projects: the next step is `boto add`.

| Flag | Default | Description |
|---|---|---|
| `--database DRIVER` | `sqlite` | Database driver: `postgres` or `sqlite`. Any other value is refused. |
| `--dev-container` | off | Generates `.devcontainer/` with the `ruby` image. With `postgres`, also a `compose.yaml` with the database. |

## `boto add`

Synopsis: `boto add <template> <name> [--refs a,b] [--css tailwind]`

Adds a project to the solution: generates the folder from the template, adds the declaration to the Botofile and updates `Gemfile.projects`. The accepted templates appear in the help (`boto help add`). `microservice` and `worker` do not have files yet and are refused. In `spa`, the command also generates the client for the refs and asks for `npm install` at the end. In `web`, it generates the `home` endpoint and its `home` view with its template, the layout, the `_components/` and `_layouts/` folders, and the `:health`, `:hosts`, `:sessions`, `:csrf` and `:secure_headers` plugins in `config/plugins.rb`.

| Flag | Default | Description |
|---|---|---|
| `--refs a,b` | none | Projects the new project references, separated by commas. All of them must exist in the solution. |
| `--css tailwind` | none | Stylesheet tool of the `web` template: adds the `tailwindcss-ruby` gem and an `application.css` with the Tailwind 4 imports. Only for `web`; another template refuses it. |

## `boto bundle`

Synopsis: `boto bundle [bundler arguments]`

Regenerates `Gemfile.projects` from the projects' Gemfiles and runs `bundle`. Refuses a conflict between two Gemfiles and reports the line and the file. The arguments go to `bundle` unchanged.

| Flag | Default | Description |
|---|---|---|
| `[arguments]` | `install` | Passed to `bundle`. With none, runs `bundle install`. |

## `boto ref`

Synopsis: `boto ref <project> <reference>`

Adds the reference to the project in the Botofile. The edited Botofile is validated before it is written, so an invalid reference or a cycle never reaches the file. Has no options.

## `boto graph`

Synopsis: `boto graph`

Shows the solution and each project with its template, in topological order, with the references of each one. Has no options.

## `boto check`

Synopsis: `boto check [project]`

Checks isolation (a project only uses the projects it references), an outdated `Gemfile.projects`, the gems of the declared plugins, the client of each spa, `:telemetry` without `BOTO_MONITOR_URL` and a `Gemfile.lock` inside a project (only the root's is read). Isolation, Gemfile, plugin gem, outdated client and view layer problems fail with exit status `1`; warnings go to stderr and do not fail. Without a project, checks all of them (or the one in `BOTO_PROJECT`).

It also warns, without failing, about a `config/master.key` that git does not ignore or that is in the index, and about a `config/credentials.yml.enc` that does not open with the local key.

It also checks the storage (`config/storage.yml`, proposal 0070). It fails, with exit status `1`, when the file sits in a `library` or a `spa`, when a service's `service` is a gem the project's Gemfile does not declare (`S3` without `boto-rb-storage-s3`, with the gem's name), and when `app.storage` names a service that the file does not declare, in any environment. It warns, without failing, when a model has a `Boto::Attachment` field and the project has no `config/storage.yml`, when `app.storage` is missing, when `production` uses a `Disk` (its files stay in one container) or a `Memory` (its files are lost on restart), when the `root` of a `Disk` is inside the solution and git does not ignore it, and when `access_key_id` or `secret_access_key` is written as a literal value in `config/storage.yml` instead of coming from the credentials (file and line).

It also warns, without failing, about `Sequel` named directly in a project's code (`src/` and `db/migrations/`, one warning per line), and about MySQL (`mysql://`, `mysql2://`, `trilogy://` or `adapter: mysql`, `mysql2`, `trilogy`) in `config/database.yml`. Boto 3.0 replaces Sequel with `Boto::Orm`, in `boto-rb-data`, and supports only SQLite and PostgreSQL (proposal 0071).

It also warns, without failing, about a `time_zone` without `database:` in a zone with daylight saving time, and about a `Boto::LocalTime` in a project's code when the Botofile has no `time_zone` (see [Dates and time zones]({{ '/guide/time-zones/' | relative_url }})).

It also warns, without failing, in a project with the `:database` plugin, about a required field whose column accepts `NULL`: the schema is looser than the model, so reads check the field on every row. The message suggests `null: false` in a migration.

In an HTTP project, it also warns, without failing, about a cookie that an endpoint uses with `get_cookie`, `set_cookie` or `delete_cookie` and does not declare, with file and line, and about a `post`, `put`, `patch` or `delete` that reads a cookie in a project without `:csrf` when no `sets_cookie` of that cookie has `same_site: :strict`, and about an endpoint with `body Schema, form: true` in a project with `:sessions` and without `:csrf`, or with `skip :csrf`.

In a `web` project, it fails with exit status `1` when a view or a component reaches an operation, a repository or a model (the `view_layer` problem, with file and line): a view reads its data through its endpoint, with `call_endpoint`, and a component through its `source` or `call_endpoint`. It also fails when a layout asks `asset_path` for a name that `src/assets/` does not serve, with file and line. It also warns, without failing, about: a view whose endpoint has no route; a view with no endpoint beside it in `endpoints/`; a template in `views/` that no view renders; a read that the browser cannot run, with file and line; a `client def` outside the browser subset; a Tailwind class built by interpolation; a state with the name of a secret; a view or a component with `subscribe` in a project without `:pubsub`; and a file at the top of `src/assets/` that is not served.

In a `web` project, it also lists the UI kits that the project's Gemfile declares, in one informative line (`ui kits: acme (boto-ui-acme, prefix ui)`). It fails with exit status `1` when the registry of the project refuses something the boot refuses too: a view with no template, a component with no selector, or a selector that repeats between the project and a kit, or between two kits.

In a project with `:oidc`, it warns, without failing, about each provider's option that works but weakens the login (`pkce: false`, a `leeway` above 5 minutes, `allow_http: true` outside development...), with the provider's name and the reason. The boot prints the same lines. In a `web` project, it also warns about a `<form>` whose action is the login route (`/login/...`): `form-action 'self'` blocks the redirect to the provider, so the login starts from a link. See [OpenID Connect]({{ '/guide/oidc/' | relative_url }}).

The configuration is checked as production, which does not read the developer's `.env` files. A `config/plugins.rb` that reads a key with `plugin.env.fetch("CORP_ISSUER")`, and has it only in `.env.development.local`, is checked with the value of the development `.env` files of the project, then of the solution, and a warning names the keys: production must set them. A key found in none fails, with a hint to set it or read it in a lambda (`-> { plugin.env.fetch("KEY") }`) where the option accepts one.

It also warns, without failing, about four production settings that let a request live too long or count too little: a `:sessions` with neither `expire_after:` nor `max_age:` (the session never expires; see [Plugins and options]({{ '/reference/plugins/' | relative_url }}#sessions)); a `:rate_limit` with the memory store, which counts apart in each process; an `authenticate :signature` strategy without `tolerance:`, which accepts a captured request forever; and a `:jwt` strategy without `issuer:` or `audience:`, which leaves those claims unchecked. Each warning names the project, and the strategy when the warning is about one.

Has no options.

## `boto client`

Synopsis: `boto client [project] [--check]`

Writes, in each spa, the typed TypeScript client built from the OpenAPI of the referenced APIs, in `src/api/<ref>/`, together with the telemetry agent (`src/api/boto/telemetry.ts`), the SSE reader (`src/api/boto/events.ts`) and `public/.boto/operations.json`. Without a project, does all the spas (or the one in `BOTO_PROJECT`).

| Flag | Default | Description |
|---|---|---|
| `--check` | off | Only compares: lists the outdated files and exits with `1` if there is any. Writes nothing. |

## `boto credentials`

Synopsis: `boto credentials <edit|show> [project]`

Edits or shows the encrypted credentials of a project, in `config/credentials.yml.enc` (see [Credentials]({{ '/guide/credentials/' | relative_url }})). `edit` decrypts the file into a temporary file with permission `0600`, outside the solution, opens `$VISUAL` or `$EDITOR` and encrypts the text again when the editor closes. Invalid YAML is not saved: in a terminal, the command offers to open the editor again on the same text. The first `edit` creates `config/master.key` (permission `0600`) and a commented template. `show` prints the decrypted YAML, with every environment. Without a project, uses the one of the current folder, then `BOTO_PROJECT`. Has no options.

## `boto console`

Synopsis: `boto console [project]`

Opens an IRB with the code loaded: the whole solution, or only the project and its refs. The environment comes from `BOTO_ENV` (default `development`). Has no options.

## `boto db`

Synopsis: `boto db <migrate|rollback|status> [project] [--steps N]`

Applies, reverts or lists the migrations of the projects with `:database`. Needs the `boto-rb-data` gem. Without a project, does all the projects with `:database`. The environment comes from `BOTO_ENV` (default `development`).

| Subcommand | What it does |
|---|---|
| `migrate` | Applies the pending migrations. |
| `rollback` | Reverts the last applied migrations. Requires the project. |
| `status` | Lists each migration with its state. |

| Flag | Default | Description |
|---|---|---|
| `--steps N` | `1` | How many migrations to revert. Only applies to `rollback`, and `N` must be positive. |

## `boto job`

Synopsis: `boto job <list|status|retry|run|prune> [project] [args] [options]`

Looks at the jobs of a project with `:jobs`, retries one or runs one now. Needs the `boto-rb-jobs` gem. Without a project, uses the one of the current folder or `BOTO_PROJECT`. See [Jobs]({{ '/guide/jobs/' | relative_url }}).

| Subcommand | What it does |
|---|---|
| `list` | Lists the newest jobs. |
| `status <id>` | Shows one job and, for a batch, its steps. |
| `retry <id>` | Puts a failed job back in the queue. |
| `run <name> [param=value ...]` | Runs a job now, in this process. |
| `prune` | Deletes old completed batches. Requires `--older-than`. |

| Flag | Default | Description |
|---|---|---|
| `--status STATUS` | all | `queued`, `running`, `completed`, `failed` or `discarded` (list). |
| `--job NAME` | all | Only the jobs of a class (list). |
| `--limit N` | `20` | How many jobs to show (list). |
| `--again` | off | Runs a batch that is already completed (run). |
| `--older-than AGE` | — | Age in days or hours, such as `90d` or `12h` (prune). |

## `boto run`

Synopsis: `boto run [project] [--port N] [--host H] [--shutdown-timeout N] [--drain-delay N] [--processes N|auto] [--io-timeout N] [--no-reload]`

Starts the services of the solution, or only the project and its refs, in one process. With a `gateway` project, everything answers on its port, under `/<project>`, and each service keeps its own port. A served spa gets Vite (`npm run dev`) with a proxy to the APIs. With the `boto-rb-management-ui` gem in the bundle, the management UI also starts beside the solution, on `BOTO_MANAGEMENT_PORT` (`3900` by default), and the telemetry of the services goes to it. Outside `development`, no reload. In `development`, each `web` project without `BOTO_SECRET_KEY` gets one, appended to its `.env.development.local` (outside git), so the pages keep working across restarts.

| Flag | Default | Description |
|---|---|---|
| `--port N` | `3000` | First port; each service gets the next one. `0` asks for a free port. Wins over the `PORT` variable and the project's `.env`. |
| `--host H` | `BOTO_HOST`, or `127.0.0.1` | Bind address. Outside loopback in `development`, without `BOTO_MONITOR_TOKEN`, generates a token for each run, for the management UI's ingest. |
| `--shutdown-timeout N` | `25` | Seconds to wait for requests in progress during shutdown. |
| `--drain-delay N` | `0` | Seconds of service after readiness turns `503`. |
| `--processes N\|auto` | `1` | Processes by fork: `N`, or `auto` for the number of cores, or the container's CPU quota when it is lower. With reload in `development`, stays at 1. |
| `--io-timeout N` | `BOTO_IO_TIMEOUT`, or `30` | Seconds a client may stay silent on a connection (headers, body or an idle keep-alive) before it is cut. Positive number. An SSE `heartbeat` at or above it is refused at boot. |
| `--no-reload` | reload on in `development` | Does not reload the code when it changes. |

## `boto test`

Synopsis: `boto test [project] [--affected] [--base REF]`

Runs `ruby -Itest` in each project that has a `test/`. Before that, prepares the test database (`test` environment) when there is `:database` and the `boto-rb-data` gem. Exits with `1` if any project fails.

| Flag | Default | Description |
|---|---|---|
| `--affected` | off | Only the projects affected by changes since `--base`. Does not combine with a project. `BOTO_PROJECT` is ignored here. |
| `--base REF` | `main` | Git ref to compare against. Only applies with `--affected`. |

## `boto openapi`

Synopsis: `boto openapi <project> [-o FILE] [--api V] [--api-version V]`

Prints (or writes) the OpenAPI document of an HTTP project. The routes are read in `development`, without starting the plugins: the command needs neither the database nor the project's secrets. `boto client` and `boto check` read the contract the same way.

| Flag | Default | Description |
|---|---|---|
| `-o FILE`, `--output FILE` | stdout | Writes the document to `FILE`, relative to the root of the solution. |
| `--api V` | — | Only version `V` (for example `v2`), with the unversioned endpoints. Does not combine with `--api-version`. |
| `--api-version V` | `0.1.0` | Value of `info.version` in the full document. |

## `boto generate`

Synopsis: `boto generate <type> <project> <name> [args] [options]`, with the shortcut `boto g`.

Generates the file and the test. The types are `schema`, `model`, `endpoint`, `operation`, `repository` and `migration`. A `model` also generates the repository and the migration, unless you skip them. The fields accept `string{n}`, `decimal{p,s}` and `references`, quoted because of the shell. `attachment` (in a `model` or `migration`) is a stored file, `Boto::Attachment`, and `file{image/png,image/jpeg}` (in a `schema`) is an upload, `Boto::FormFile` with those types; both are quoted because of the braces. `local_time` (in a `model`, `schema` or `migration`) is a `Boto::LocalTime` field, in the application's time zone, with a `time` column. `storage` takes no name: `boto g storage <project> [s3|r2]` writes the project's `config/storage.yml`, the `app.storage` lines of its environments and, with `s3` or `r2`, the storage gem in its Gemfile (then run `boto bundle`). The test can be turned off in the Botofile (`generators: { tests: false }`, per project, or `generators tests: false`). The types also include `view` and `component`, for `web` projects. `boto g view <project> <feature>/<action> [get <route>]` generates the view in `views/`, with its template beside it and its test. If the project has no endpoint with that name, it also generates the endpoint in `endpoints/`, with its schema and its test. A view is a page, so only `get` routes are accepted; without a route, it comes from the action, as in the endpoint. `boto g component <project> <name> [--source <endpoint>]` generates a component in `components/`, with its template in `views/_components/` and its test; `--source` names an endpoint of the project that the component mounts its data from.

`job` (`boto g job <project> <name> [field:type ...]`) writes a job in `src/jobs/`, and `step` (`boto g step <project> <name>`) writes the step of a batch with its reader, processor and writer. See [Jobs]({{ '/guide/jobs/' | relative_url }}).

`oidc-login` (`boto g oidc-login <project> <provider>`) writes the login of a provider declared with `:oidc` in the project: `Sessions::Start` (`GET /login/:provider`), `Sessions::Callback` (`GET /login/:provider/callback`) and `Sessions::Destroy` (`POST /logout`), in the project's namespace, each with its test. It refuses a project whose Gemfile does not declare `boto-rb-oidc`, that has no `:sessions` plugin or no `:oidc` plugin, and a provider name that is not lowercase words, such as `corp`. Example: `boto g oidc-login painel corp`.

| Flag | Default | Description |
|---|---|---|
| `--skip-tests` | off | Does not generate the test file. |
| `--force` | off | Overwrites files that already exist. Does not touch a file in another folder. |
| `--body NAME` | — | Request body schema (endpoint). |
| `--returns NAME` | — | Response schema. `[NAME]` for a list (endpoint). |
| `--no-body` | off | Does not infer the body schema from the action (endpoint). |
| `--no-returns` | off | Does not infer the response schema from the action (endpoint). |
| `--table NAME` | plural of the name | Repository table. |
| `--skip-repository` | off | Does not generate the repository (model). |
| `--skip-migration` | off | Does not generate the migration (model). |
| `--no-id` | off | Table without `id`: the references become the primary key (model). |
| `--no-timestamps` | off | Table without `created_at` and `updated_at` (model). |
| `--source ENDPOINT` | — | Endpoint of the project the component mounts from, for example `me/show` (component). |

When the endpoint is `index`, `show`, `create`, `update`, `destroy` or `search` (the last part of the name), the verb and the route come from the action:

| Action | Verb | Route |
|---|---|---|
| `index` | GET | collection |
| `show` | GET | `/:id` |
| `create` | POST | collection |
| `update` | PATCH | `/:id` |
| `destroy` | DELETE | `/:id` |
| `search` | QUERY | `/search` |

Example: `boto g endpoint catalogo products/show`.

## `boto plugin`

Synopsis: `boto plugin new <gem> [--plugin NAME] [--template NAME] [--http] [--folder FOLDER] [--name NAME] [--ui NAME] [--prefix PREFIX]`

Generates a gem that extends Boto: a plugin, a template, a UI kit, or more than one. The template goes to `lib/boto/templates/<name>/template.rb`. A name reserved by Boto generates a warning, and the gem may clash with the official one. The UI kit goes to `lib/boto/ui/<name>/ui.rb`, with an example component, its CSS, a hooks folder and a test (see [UI kits]({{ '/guide/views/' | relative_url }}#ui-kits)). It also writes a `.rubocop.yml` that inherits Boto's style, and puts RuboCop and its plugins in the gem's Gemfile.

| Flag | Default | Description |
|---|---|---|
| `--plugin NAME` | none | Plugin to generate, used as `plugin.use :NAME`. |
| `--template NAME` | none | Template to generate, used as `boto add NAME`. |
| `--http` | off | The template is an HTTP project. Only applies with `--template`. |
| `--folder FOLDER` | `apps` | Template folder: `apps`, `libs` or `workers`. Only applies with `--template`. |
| `--name NAME` | derived from the gem name | Name of the extension, in place of the derived one. |
| `--ui NAME` | none | UI kit to generate, its name in snake case: the kit's components load under `Boto::UI::<Name>::Components`. |
| `--prefix PREFIX` | none | Prefix of the kit's tags, in snake case: `--prefix ui` makes the `button` selector the tag `<ui-button>`. Needs `--ui`; `boto` is reserved. |

## `boto templates`

Synopsis: `boto templates <list|install GEM>`

| Subcommand | What it does |
|---|---|
| `list` | Lists the templates, with the source gem of each one. |
| `install <gem>` | Appends `gem "<gem>"` to the end of the Gemfile, without rewriting the rest. Refuses if the gem is already there. Then run `bundle install`. |

Has no flags.

## `boto deploy`

Synopsis: `boto deploy [--shutdown-timeout N] [--drain-delay N] [--processes N|auto] [--io-timeout N]`

Starts in production the only HTTP or spa project of the reduced solution. In production, listens on `0.0.0.0`, on the port in the `PORT` variable, without reload. If `BOTO_ENV` is not set, the command sets `production`. A spa with `dist/` is served as static files. With `BOTO_PROJECT=management-ui`, starts the management UI instead: the panel and the monitor, with no project of its own, and it needs the `boto-rb-management-ui` gem in the bundle. A `web` project needs `BOTO_SECRET_KEY` in the environment, or `secret_key` in its credentials, outside `development`: without either, the command refuses to start (see [Environment variables]({{ '/reference/environment/' | relative_url }})).

| Flag | Default | Description |
|---|---|---|
| `--shutdown-timeout N` | `25` | Seconds to wait for requests in progress during shutdown. |
| `--drain-delay N` | `0` | Seconds of service after readiness turns `503`. |
| `--processes N\|auto` | `BOTO_PROCESSES`, or `auto` | Processes by fork. `auto` uses one per core, or the container's CPU quota when it is lower (`cpu.max` on cgroup v2, `cpu.cfs_quota_us` on cgroup v1). The order is the option, then `BOTO_PROCESSES`, then the default. |
| `--io-timeout N` | `BOTO_IO_TIMEOUT`, or `30` | Seconds a client may stay silent on a connection before it is cut, as in `boto run`. The order is the option, then `BOTO_IO_TIMEOUT`, then the default. |

### `boto deploy prepare`

Synopsis: `boto deploy prepare <project> --out DIR`

Assembles the reduced solution of a service: the closure of the refs, a Botofile with only them and only the gems of those groups. A spa without refs takes the fresh `src/api/`. The `DIR` must be outside the solution and empty. No `*.key` file is copied: `config/credentials.yml.enc` goes, `config/master.key` does not. Without a project, uses `BOTO_PROJECT`. The management UI has no project folder, so `boto deploy prepare management-ui --out DIR` ships no project.

| Flag | Default | Description |
|---|---|---|
| `--out DIR` | required | Folder of the reduced solution. Outside the solution and empty. |

## See also

- [Plugins and options]({{ '/reference/plugins/' | relative_url }})
- [config/app.rb]({{ '/reference/configuration/' | relative_url }})
- [Environment variables]({{ '/reference/environment/' | relative_url }})
