# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [3.2.0] - 2026-12-28

### Added

- **`boto-rb-jobs`**: a new gem with background jobs that run next to the API, with the queue in the project's own database (SQLite or PostgreSQL). `Boto::Job` has typed params, `perform_later` (saved in the caller's transaction), `retry_on`, `discard_on`, queues with a limit of concurrent jobs and a fixed `schedule`. A long job is a batch of steps (reader, processor, writer) that resumes from the last chunk saved. Delivery is at least once.
- `boto-rb-cli`: `boto job list|status|retry|run|prune`, `boto g job` and `boto g step`. `boto deploy` starts a process for the jobs next to the web ones.
- `boto-rb-telemetry`, `boto-rb-management-ui`: the Jobs tab shows the queues, the running, scheduled and failed jobs and the batches. With `panel_actions: true` (on in development, off elsewhere) it retries or deletes a failed job.
- `boto-rb-data`: `create_table :events, id: :bigint` gives a 64-bit auto-incremented id. On PostgreSQL the `integer` id stops at 2,147,483,647.
- WebSocket: an endpoint declares `socket receives:, sends:` and returns `connect { |socket| }`, with `socket.each`, `emit`, `relay` and `close` (`reconnect: true` brings the generated client back). Messages are JSON checked against the schemas, the `Origin` is always checked, and sockets share the limits, the slots and the drain of the SSE streams (`app.streams`). `app.sockets origins:, max_message_size:, messages_per_second:` sets the rest (a client over `messages_per_second` is slowed down, not dropped), the OpenAPI has the `101` and `x-boto-socket`, and `Boto::WebSocket::TestSocket` runs the block in a test. New dependency of `boto-rb`: `protocol-websocket` (proposal 0080).
- `boto client`: an operation with `socket` gets a typed `connect`, over the new `src/api/boto/sockets.ts`, which every spa now has: run `boto client` after the upgrade, or `boto check` reports the client as outdated. A spa generated before also needs `ws: true` and `rewriteWsOrigin: true` in the proxy of its `vite.config.ts` (proposal 0080).
- `boto-rb-management-ui`: the Streams tab also shows for an app that only has WebSockets (proposal 0080).
- An error raised in the block of an SSE stream or of a WebSocket reaches the `:telemetry`, grouped with the other errors, and its log line has the backtrace (proposal 0080).
- `boto check` warns about an attribute on a component's tag that is not one of its props (`class`, `aria-label`...): it reaches no element.
- `boto-rb-ui`: the official UI kit, a new gem. It has `ui-*` classes (button, badge, alert, card, table, field, input) and the `ui-dialog` component, with CSS tokens and a dark theme (proposal 0083).
- `boto-rb-ui`: the `ui-select` component, a select whose list has the kit's look in every browser, over a native `<select>` (proposal 0084).
- `boto-rb-web`: `f.select` with a Hash of Hashes writes an `<optgroup>` for each key (proposal 0084).
- `boto-rb-web`: `as:` accepts a component with no `model` that has `<%= content %>`: the helper writes its native element inside it (proposal 0084).

### Changed

- `boto-rb-web`, `boto-rb-cli`: the deprecated `input` of a `Boto::Component` goes away in 4.0. The warnings of the boot and of `boto check` still said 3.0, where it was kept.

### Fixed

- `boto-rb-web`: `prop` takes `default:`, as proposal 0069 said. It raised `ArgumentError`, so the kit written by `boto plugin new --ui` did not load.
- `boto-rb-web`: a plain attribute that names a prop reaches the component (`<ui-button variant="ghost">`), coerced by the prop's type; it was dropped in silence and only `[variant]="'ghost'"` worked. A value the type refuses now stops the boot with the file and the line.
- `boto-rb-web`: `[track]` on a component's tag keeps the component with its item. When the list changed, the component's own state stayed in the position and went to another item.
- `boto-rb-web`: a component can be inside another of the same tag (a card in a card); the boot stopped with "has no closing tag".
- `boto-rb-web`: a `<dialog>` opened with `showModal` stays open when the view redraws.
- `boto-rb-web`: accented text inside the Ruby code of a template (`<%= "Olá, " + name %>`) renders. ERB returned binary source for it, and the page answered 500 when a value also had an accent.
- `boto-rb-web`: `Boto::Component.render` finds the template of a kit's component, and renders the tags of the kits the project declares.
- `boto-rb-web`: a field keeps its focus and the text being typed when an answer adds, removes or changes the tag of an element before it. The morph paired siblings by position and created again every one after the change.
- SSE: a `subscribe` called inside the block of `stream` is closed with the stream; it stayed open after the client left (proposal 0080).
- `boto-rb-gateway`: a repeated response header of a spa's Vite is passed on as an Array. Joined by a newline, the two `Vary` of a navigation cut the response, and the spa opened blank behind the gateway.
- **boto-rb-management-ui**: with SQLite in production, the detail of a service (routes, traces, streams and the other
  tabs) came empty; the name in the path is now compared as text.

## [3.1.0] - 2026-12-20

### Fixed

- `:rate_limit`: the memory store counts each period in its own window. A limit of one hour on a login was reset by every request counted in the global limit of one minute, so it never refused (proposal 0079).
- `boto-rb-data`: the pool discards a connection given back inside a transaction instead of handing it to the next checkout with the open work (proposal 0079).
- A query string over the parser limits (more than 4096 params, too long or with a broken percent-encoding) answers `400`, not `500` (proposal 0079).
- `boto-rb-web`: `action`, `formaction`, `poster` and `xlink:href` refuse `javascript:`, `vbscript:` and `data:` URLs like `href` and `src`; `data:image/` is allowed only in `src` (proposal 0079).

### Changed

- **Breaking for weak secrets:** the `:jwt` strategy refuses at boot an `HS*` secret shorter than its hash (32 bytes for `HS256`, 48 for `HS384`, 64 for `HS512`; with several, the largest). The error names the size, never the value. Generate one with `openssl rand -hex 32` (proposal 0079).
- `:sessions`: `expire_after` counts from the last visit, not the last write: the cookie is rewritten once half of it has passed, so an active session lasts and an idle one expires as before (proposal 0079).
- `:rate_limit` without `trusted_proxies:` trusts the private networks (the rule of `app.trusted_proxies`), as the SSE limits, the `Basic` throttle and the browser telemetry; behind an ingress, the clients no longer share one bucket. `trusted_proxies: []` keeps the old behaviour (proposal 0079).
- `boto run`/`boto deploy`: a connection silent for 30 s (headers, body or an idle keep-alive) is closed; `--io-timeout N` or `BOTO_IO_TIMEOUT` change it, and a `streams heartbeat:` that is not shorter is refused at boot (proposal 0079).
- `--processes auto` (and the default of `boto deploy`) takes the CPU quota of the container (cgroup v2 `cpu.max`, v1 `cpu.cfs_quota_us`) when it is lower than the CPU count (proposal 0079).
- `Boto::Security::Password` verifies hashes up to 256 MiB of scrypt memory (it was 64 MiB), so `N=2^17` works; the default cost is the same (proposal 0079).
- The `web` template writes `plugin.use :sessions, expire_after: 8 * 3600, max_age: 24 * 3600` (proposal 0079).
- A `POST`, `PUT`, `PATCH` or `DELETE` that prefers HTML and redirects to another site (an object with `boto_redirect_location`, such as the `Boto::OAuth2::ExternalUrl` of `oidc.sign_out`) answers `200` with an exit page (a `meta refresh` and a link, `cache-control: no-store`, the endpoint's `Set-Cookie`) instead of the redirect status: the CSP `form-action 'self'` also checks the redirect that answers a form, and it blocked the logout form of a `web` project on its way to the provider (proposal 0078). A `GET`, a JSON request and a redirect inside the site keep their status.
- `boto g oidc-login` generates the logout as `post "/logout"`: an HTML form does not send `DELETE`, so the generated route answered `405` to the sign-out button. A project generated before keeps its `delete` route; change it to `post` to call it from a form.
- `boto-rb-web`: the runtime budget is 17 KB gzip (it was 16 KB).

### Added

- `:sessions`: `max_age:` caps the age of a session since it was issued, and `verify: ->(session, issued_at) { }` runs before the app on every request with a session, so the app can revoke the sessions issued before a date; `Boto::Plugins::Sessions.issued_at(env)` gives that date (proposal 0079).
- `app.trusted_proxies` in `config/app.rb`, the proxies whose `X-Forwarded-For` counts for the client IP of the whole project (`App#client_ip`); the private networks by default (proposal 0079).
- `:health`: `/health/ready` reuses its result for `cache:` seconds (1 by default, `0` turns it off) and stops the checks still running past the deadline (proposal 0079).
- `boto-rb-oidc`: `oidc.sign_out(provider:)` revokes the kept refresh token at the provider's `revocation_endpoint` (RFC 7009); a failure is logged and the logout goes on (proposal 0079).
- `boto check` warns about `:sessions` without `expire_after` nor `max_age`, a `:rate_limit` kept in memory, a `:signature` strategy without `tolerance:` and a `:jwt` one without `issuer:` or `audience:` (proposal 0079).
- `:csrf`: the `403` of a session with no CSRF token (new, expired or cleared) carries `x-boto-csrf: session`. A wrong token in a session that has one and a cross-site `Origin` keep the plain `403`.
- `boto-rb-web`: an action refused with `x-boto-csrf: session` reloads the page, so the `GET` goes through the login or brings a new token. A page loaded 10 s ago or less does not reload, so a browser that drops the session cookie does not loop.
- `boto check`: a production config that reads a key production does not set here (`plugin.env.fetch("CORP_ISSUER")` with the value only in the developer's `.env.development.local`) is checked with the value of the development `.env` files of the project, then of the solution, with a warning that names the keys. A key found in none still fails, with a hint to set it or read it in a lambda.

## [3.0.1] - 2026-12-19

### Fixed

- The gems of 3.0.0 were not published: its tag ran the CI on a commit with two failing tests (the Keycloak `prompt=none` integration test passed an `ExternalUrl` to `Net::HTTP`, and the allocation ceiling of `values` had no room for a CI cell). 3.0.1 has the code of 3.0.0 with those tests fixed, and is the first 3.0 release on RubyGems.

## [3.0.0] - 2026-12-19

### Added

- `boto-rb-data`: Boto's own database layer in place of Sequel, `Boto::Orm` (proposal 0071): a connection pool per project, SQLite and PostgreSQL adapters, an immutable query builder (`pool.query(:table)`, with `where`, `order`, `limit`, `offset`, column expressions and the finals `all`, `first`, `count`, `exists?`, `delete` and `update`), DDL and schema reading for migrations, and `pool.instrument` for the SQL of each statement. Against the Sequel baseline, the `db_repository` benchmark went from 21021 to 34495 req/s (+64%) and from 83 to 20 allocations per request, and `find` in the repository from 128 to 10 allocations (`benchmarks/results/2026-12-11-orm.md`).
- `boto-rb-data`: `query` in a repository returns the builder of its table, checked against the entity; `update` on the builder writes a conditional update in one statement, and `query[:column] + 1` an atomic increment.
- `boto-rb-data`: a repository's own methods are written without `self.` and still called on the class; private ones stay private. `def self.` keeps working.
- `boto-rb-data`: `repository :name` and `repositories :a, :b` in operations, endpoints and middlewares give a private method with the repository's short name, resolved at boot (`Boto::Repository::UnknownRepository`, `Boto::Repository::NameConflict`).
- `boto-rb-cli`: the `AGENTS.md` that `boto new` writes describes repositories on the `Boto::Orm` layer of `boto-rb-data`: the query builder, methods without `self.` and `repository`/`repositories`.
- `boto-rb-cli`: `boto check` warns, without failing, about `Sequel` used directly in a project's code (`src/` and `db/migrations/`, one warning per line) and about MySQL (`mysql://`, `mysql2://`, `trilogy://` or `adapter: mysql`/`mysql2`/`trilogy`) in `config/database.yml`, both ahead of Boto 3.0, which replaces Sequel with `Boto::Orm` (in `boto-rb-data`) and supports only SQLite and PostgreSQL (proposal 0071).
- `boto-rb`: `Boto::Attachment`, the immutable reference to a stored file (service, key, filename, content type, size and checksum), and `app.storage :name` in `config/app.rb` to pick the default storage service (proposal 0070).
- `boto-rb-data`: `Boto::Attachment` as a field type of a model, kept in a `json` column (proposal 0070).
- `boto-rb-storage`: new gem with the `:storage` plugin, turned on by `config/storage.yml`: the `Disk`, `Memory` and `Mirror` services, the `storage` helper in endpoints, operations and middlewares (`put`, `open`, `read`, `exist?`, `delete`, `url`), signed URLs served at `/_boto/storage`, the `storage` health check and `Boto::Storage.for` for the tests (proposal 0070).
- `boto-rb-storage-s3`: new gem with the `S3` and `R2` services for `config/storage.yml` (proposal 0070).
- `boto-rb-telemetry`: `X-Amz-Signature` and `X-Amz-Credential` are masked in the query of the logs and traces (proposal 0070).
- `boto-rb-cli`: `boto g storage <project> [s3|r2]` writes `config/storage.yml` and the `app.storage` lines; `boto g model` takes `attachment` fields and `boto g schema` takes `file{image/png,image/jpeg}` uploads (proposal 0070).
- `boto-rb-cli`: `boto check` validates `config/storage.yml` (the gem of each service, the `app.storage` names, the library and spa placement) and warns about production `Disk` and `Memory` services, literal keys and a `Disk` root that git does not ignore (proposal 0070).
- `boto-rb-cli`: `boto deploy prepare` copies `config/storage.yml` and never the `root` of a `Disk`; `boto new` ignores the stored files in `.gitignore` and `.dockerignore`, and its `AGENTS.md` describes storage (proposal 0070).
- `boto-rb-cli`: `boto new` and `boto plugin new` write a `.rubocop.yml` that inherits `config/rubocop.yml` from `boto-rb-cli`, and add RuboCop with its plugins to the Gemfile (`development` and `test` groups; the gem's Gemfile for `boto plugin new`) (proposal 0074).
- `boto-rb`: `time_zone "America/Sao_Paulo"` in the Botofile sets the time zone of the application, and `database:` the zone the database writes in (`time_zone "America/Sao_Paulo", database: "UTC"`); without the line, everything stays in UTC. An unknown name is refused at its line, with a suggestion, and `boto deploy prepare` keeps the line (proposal 0072).
- `boto-rb`: `Boto::TimeZone` (`find`, `application`, `current`, `now`, `today`, `local`, `at`, `name` and `use` for tests, per fiber) and `Time.zone` in the code. A gem that also defines `Time.zone` makes the boot fail with `Boto::TimeZone::ConflictError` (proposal 0072).
- `boto-rb`: `Boto::LocalTime`, a field type for params, schemas and models: the offset is optional (without it, the hour is in the application's zone), responses carry the offset of that zone, the OpenAPI has `x-boto-time-zone`, and an hour that does not exist is a 422. `Time` keeps its behavior (proposal 0072).
- `boto-rb`: new runtime dependency `tzinfo` (`~> 2.0`); a minimal image without `zoneinfo` gets a `Boto::TimeZone::MissingDataError` asking for `tzinfo-data` (proposal 0072).
- `boto-rb-data`: `time_zone:` in `Boto::Orm.connect` sets the write zone, and `:database` writes in the write zone (the Botofile's `database:`, or the application's zone). `Boto::LocalTime` is stored in a `time` column (proposal 0072).
- `boto-rb-data`: with a time zone other than UTC, the implicit `created_at` and `updated_at` of a model are `Boto::LocalTime` (proposal 0072).
- `boto-rb-cli`: the `local_time` token in `boto g model`, `schema` and `migration`: `starts_at:local_time` generates a `Boto::LocalTime` field and a `time` column (proposal 0072).
- `boto-rb-cli`: `boto check` warns, without failing, about a `time_zone` without `database:` in a zone with daylight saving time, and about a `Boto::LocalTime` in a project's code when the Botofile has no `time_zone` (proposal 0072).

- `boto-rb-data`: `values(*names)`, `distinct`, `sum`, `average`, `minimum`, `maximum`, `count(name)` (the non-NULL values of a column), `last` and the `includes` step in the query builder; `values` builds no entity and `last` inverts the order (proposal 0075).
- `boto-rb-data`: `group(*names)` and `having(expression)` in the query builder: aggregates and `count` return a Hash per group, and `having` and `order` take the aggregates of a column (`query[:total].sum`). A grouped query gives no entities (proposal 0075).
- `boto-rb-data`: `joins`, `left_joins`, `right_joins`, `full_joins` and `cross_joins` in the query builder, by relation name (`joins(:customer)`) or with a repository or table, `on:` and `as:`; a join's columns are read as `query[:alias, :member]`. `right_joins` and `full_joins` need SQLite 3.39 or later (proposal 0075).
- `boto-rb-data`: `insert_many`, `update_many`, `delete_many`, `upsert` and `upsert_many` in repositories, in batches within the bind limit of the dialect and in one transaction when there are several. `upsert` takes `unique_by:` (checked against the table's indexes, which raise `Boto::Repository::UnknownUniqueIndex`) and `update:` (proposal 0075).
- `boto-rb-data`: `after_commit` and `after_rollback` in repositories and pools: the hooks run after the outer transaction commits or rolls back, so a `publish` after the commit works (proposal 0075).
- `boto-rb-cli`: `boto check` warns, without failing, about a required field whose column accepts `NULL` in a project with `:database` (proposal 0075).
- `boto-rb-oauth2`: new gem with OAuth 2.0: the authorization code flow with PKCE, the client credentials grant with the token renewed before it expires, token and revocation requests, and `Boto::OAuth2::Profile`, which reads who signed in. Its `Boto::OAuth2::ExternalUrl` is the object that a redirect to a provider is built with. The authorization request takes per-request parameters (`prompt`, `max_age`, `acr_values`, `id_token_hint`, `claims` and the others), a provider's error raises `Boto::OAuth2::ProviderError`, `Boto::OAuth2::Identity` has `acr`, `amr` and `auth_time`, the token response must say `Bearer`, and `token_auth: :client_secret_jwt` signs the client assertion (proposals 0073 and 0077).
- `boto-rb-oauth2`: `:oauth2_clients` plugin (`plugin.use :oauth2_clients, clients:`), with a token endpoint given as `token_url:` or found by `issuer:`, and `oauth2_token(name)` for the token of a client (proposal 0073).
- `boto-rb-oidc`: new gem with OpenID Connect over `boto-rb-oauth2`: discovery, the checks of the id_token, the login and the logout at the provider, and the `:oidc` plugin (`plugin.use :oidc, providers:`) with the `oidc` helper in endpoints. A provider takes OIDC options or an `oauth2:` block for a plain OAuth 2.0 login. The checks of the id_token follow OpenID Connect Core 3.1.3.7 in order, with `trusted_audiences`, `acr` and `auth_time` for the `max_age` asked, `at_hash`, and `HS256`, `HS384` and `HS512` only when listed in `algorithms` with a `client_secret` of enough size; `oidc.authorization_url` takes the per-request parameters and `claims_request` (the `claims` parameter); a silent login that fails raises `Boto::Oidc::InteractionRequired`; a UserInfo answered as a signed JWT is verified; and `oidc.refresh` checks the new id_token against the login's, raising `Boto::Oidc::RefreshError` (proposals 0073 and 0077).
- `boto-rb-oidc`: the `:oidc` strategy of `:auth`, with bearer tokens of a provider (`issuer:` or `issuer_template:`, with `audience:`), the session of a browser signed in by the `:oidc` plugin (`login_path:`), and a redirect to the login page for a browser without a session. A token with no `kid` is accepted when the JWKS has one signing key (proposals 0073 and 0077).
- `boto-rb-oidc`: depends on `boto-rb-security`, for the `:auth` strategy (proposal 0073).
- `boto-rb-security`: `Boto::Authentication#attach(app)`, run at boot, and `#unauthorized(env)`, which shapes the `401` of a strategy. The strategies that come with the gem keep the same responses (proposal 0073).
- `boto-rb`: `redirect_to` takes an object that answers `boto_redirect_location` (such as `Boto::OAuth2::ExternalUrl`) and sends its location as it is; a plain external String stays refused (proposal 0073).
- `boto-rb-cli`: `boto g oidc-login <project> <provider>` generates the login of a provider declared with `:oidc`: `Sessions::Start`, `Sessions::Callback` and `Sessions::Destroy`, with their tests. The callback takes `code` as optional and `error`, and rescues `Boto::Oidc::InteractionRequired` by sending the user to the interactive login. It refuses a project without `boto-rb-oidc`, `:sessions` or `:oidc` (proposals 0073 and 0077).
- `boto-rb-cli`: `boto check` warns, without failing, about each option of an `:oidc` provider that weakens the login, including an HS* algorithm in `algorithms`, and, in a `web` project, about a `<form>` that points to the login route (proposals 0073 and 0077).

### Changed

- `boto-rb-data`: on PostgreSQL, a SQL that runs a second time on a connection is prepared (`exec_prepared`), up to 256 per connection; a plan an `ALTER` invalidated is dropped and run again outside a transaction. `prepared_statements: false` in `config/database.yml` or in `Boto::Orm.connect` turns it off, for PgBouncer in transaction mode before 1.21 (proposal 0076).
- `boto-rb-data`: `values` of one column reads the column whole (`PG::Result#column_values`), with no Array per row: 100 ids on PostgreSQL allocate 42 objects in place of 239. The pool gains `select_column(sql, binds)`.
- `boto-rb-data`: SQLite names are quoted with backticks (`` `orders`.`id` ``) in place of double quotes. SQLite reads an unknown double-quoted name as a string, so `pool.query(:t).where(nmae: "nmae").delete` matched every row; an unknown name is now an error. PostgreSQL keeps double quotes (proposal 0075).
- `boto-rb-data`: `Boto::Orm.connect(error_output:)` takes where a failing `after_rollback` block is written, with its backtrace (`$stderr` by default), and an empty `sum` in a pool query is `0`, as in repositories (proposal 0075).
- `boto-rb`: `Time.zone` exists in every process that loads `boto-rb`, in UTC without a `time_zone` in the Botofile; a gem that defines its own `Time.zone` can no longer be loaded with it (proposal 0072).
- `boto-rb-data`: a solution with `time_zone` and no `database:` writes times in the clock of that zone; data written before keeps the UTC clock and is read shifted, so convert it or add `database: "UTC"` (proposal 0072).
- **BREAKING** `boto-rb-data`: repositories and migrations run on `Boto::Orm`, in `boto-rb-data`; Sequel is no longer a dependency (proposal 0071). See the guide "Upgrading to 3.0" on the site.
- **BREAKING** `boto-rb-data`: `query { |dataset| ... }` raises `ArgumentError`; chain the builder instead (`query.where(...).order(...).all`). Code that names `Sequel` or calls dataset methods breaks, and the private `where_dataset` is gone.
- **BREAKING** `boto-rb-data`: `transaction` accepts only `isolation:` (`:read_committed`, `:repeatable_read`, `:serializable`) and `savepoint:`; any other key raises `ArgumentError`.
- **BREAKING** `boto-rb-data`: `Boto::Database::Connections.for` returns a `Boto::Orm::Pool` in place of a `Sequel::Database`.
- **BREAKING** `boto-rb-data`: every migration returns `Boto::Migration.define { }`; a file with `Sequel.migration` stops `boto db migrate`.
- `boto-rb`: `Boto::Model.restore` builds the rows that repositories read, checking only what the database does not guarantee: on PostgreSQL, the type, `varchar(n)` and `numeric(p, s)` limits that the column already enforces are skipped; on SQLite, the type and the limits are always checked (proposal 0075).
- `boto-rb-data`: `update` validates and writes only the columns it was given, plus `updated_at`, so a trigger or an audit log sees only those; on PostgreSQL it is one `UPDATE ... RETURNING`, and it returns the entity as the database wrote it. A row that is already invalid in the database no longer blocks an update of other columns (proposal 0075).
- `boto-rb`: `Boto::Model.input_names` returns a frozen Set in place of an Array (proposal 0075).
- **BREAKING** `boto-rb`: a model that redefines `initialize` raises `Boto::Model::Invalid` when it is compiled, at boot, because `restore` skips that code. Move the checks to the model DSL (`field` options, `belongs_to`, `has_many`); see the guide "Upgrading to 3.0" (proposal 0075).
- `boto-rb-telemetry`: the `code` and `state` parameters of the query are masked in the logs and traces, by exact name, with the other defaults (proposal 0073).
- `boto-rb-web`: a `401` to an action makes the runtime navigate to the login page that the response names in `X-Boto-Login`, so an expired session goes to the login instead of showing an error (proposal 0073).

### Removed

- **BREAKING** `boto-rb-data`: MySQL. A `mysql://`, `mysql2://` or `trilogy://` URL, or `adapter: mysql`, `mysql2` or `trilogy`, in `config/database.yml` stops the boot; Boto supports SQLite and PostgreSQL.
- **BREAKING** `boto-rb`, `boto-rb-cli`: MySQL in the Botofile (`database :mysql` is refused), in `boto new --database`, in the generated `database.yml`, Dockerfile and dev container, and in the column types of migrations. `boto check` no longer warns about `mysql2` as a blocking driver; it warns about MySQL in `config/database.yml` instead.
- **BREAKING** `boto-rb-data`: the `logger:` option of `:database`, which stops the boot; `:telemetry` and `pool.instrument` cover the SQL.

### Fixed

- `boto-rb-data`: on PostgreSQL, a `Time` with an offset other than UTC is written in the clock of the write zone, not in the clock of its own offset as before (proposal 0072).
- `boto-rb-data`: the pool hands a connection to the waiters in arrival order, and a fiber that gives one back no longer takes it again ahead of the waiters, which caused `PoolTimeout` under load (proposal 0075).
- `boto-rb`: an optional `Boto::LocalTime` field that is `nil` no longer breaks the model check.

### Security

- `boto-rb-web`: an `href` or `src` that hides `javascript:` behind a control character (`"\u0001javascript:..."`) is left out, on the server and in the browser render; before, only spaces were dropped and the browser ran the link.
- `boto-rb-security`: `:csrf` reads the `authenticity_token` field under Boto's limits (1 MiB urlencoded, `app.uploads max_size:` multipart, `413` above them, `400` for a malformed multipart body); before, Rack's parser wrote up to 10 GiB of tempfiles for a request without a token before its `403`. `Boto::App#upload_max_size` is new.
- `boto-rb-security`: the `:basic` strategy answers `429` with `Retry-After` to a client with `max_failures:` (10) wrong passwords in a minute, before `authenticate` runs (`Boto::Security::LoginThrottle`, per client IP and process; `max_failures: false` turns it off). Before, every attempt ran the check, so with `Password.verify` (scrypt) a stream of bad credentials blocked the reactor and guessing had no limit. The OpenAPI of a Basic endpoint lists `429`.
- `boto-rb-management-ui`: the panel's Basic auth uses that limit in production and answers `429` with `Retry-After`.
- Lockfiles: `protocol-rack` 0.23.1 (GHSA-rqf6-ghmm-r36j, connections left open after a failed `rack.input` read).

## [2.6.0] - 2026-12-11

### Added

- `boto-rb`: `plugin.rack` in `config/plugins.rb` adds any Rack middleware to the plugin stack, in line order and merged per environment (proposal 0059). It runs before routing, so it also covers 404, 405 and preflight; an exception goes through the error boundary to the project's JSON error response, and with `:telemetry` before it, it gets a `plugin` span named after its class. `plugin.remove` accepts the class as well as the plugin's name.

## [2.5.0] - 2026-12-11

### Added

- `boto-rb-web`: forms in the view (proposal 0069). `form :dish, Endpoint` turns each scalar field of the endpoint's body into a state (with its type and constraints), a `<field>_error` and the form's `dish_errors`; `submit(:dish, **extra)` sends them with `call_endpoint` and, on a 422, spreads the errors, focuses the first invalid field and answers `nil`; `reset(:dish)` empties them. In the template, `<%= form :dish, submit: :save do |f| %>` with `f.input`, `f.textarea`, `f.checkbox`, `f.select`, `f.label`, `f.error`, `f.errors` and `f.submit` is rewritten at boot into HTML with `[(model)]`, the `authenticity_token` field and the attributes of the schema (`required`, `type`, `min`/`max`, `maxlength`, `pattern`, `step`, `aria-*`).
- `boto-rb-web`: content in a component's tag (proposal 0069). A component whose template has `<%= content %>` takes content in its own tag; the content keeps the states and actions of whoever wrote it, goes inside the child in a `<boto-content>`, and only the parent's redraw updates it.
- `boto-rb-web`: `model :value, Type` in a component, a state the parent binds with `[(model)]`, both ways, in the browser and in an action.
- `boto-rb-web`: `as: "selector"` in `f.input`, `f.textarea`, `f.select`, `f.checkbox` and `f.submit` writes a component in place of the field, bound to its state and with only the props it declares.
- `boto-rb-web`: `Boto::View::EndpointError#errors`, the messages of a 422 by param.
- `boto-rb-web`: `prop :name, Type` declares what a component receives from its parent (proposal 0069), with the same signature and behavior as `input`.
- `boto-rb-web`: UI kits (proposal 0069). A gem declares a kit with `Boto::Web::UI.define :acme, prefix: "ui"` in `lib/boto/ui/acme/ui.rb`, and ships components (`src/components/`), templates and CSS (`src/views/_components/`), hooks and `application.css`. A kit is active only in the projects whose Gemfile declares the gem, its components take the prefix in the tag (`<ui-button>`), its hooks are served at `/boto-web/hooks/<kit>/<name>`, and its CSS goes into the project's CSS (after `@import "tailwindcss"` with Tailwind).
- `boto-rb-cli`: `boto plugin new <gem> --ui <name> [--prefix p]` generates a UI kit gem, with its `ui.rb`, an example component with its template and CSS, the hooks and `application.css` folders, a test and a gemspec with `boto-rb-web`. `--prefix` without `--ui` is refused.
- `boto-rb-cli`: `boto check` lists the UI kits of each web project, and fails on a selector repeated between the project and its kits or between two kits.

### Changed

- `boto-rb-cli`: `boto check` fails with any registry error of a web project (a view without template, a component without selector, a duplicate selector) instead of warning, as the boot does.
- `boto-rb-web`: the hooks (`/boto-web/hooks/...`), the project's and the kits', are served with `X-Content-Type-Options: nosniff`.

### Deprecated

- `boto-rb-web`: `input` in a `Boto::Component`, renamed to `prop`. It still works in 2.x: the boot warns once per class in development and test, and `boto check` lists each declaration. It goes away in 3.0.

## [2.4.0] - 2026-12-11

### Changed

- `boto-rb-management-ui`: in the Services tab each service is an accordion (closed, open when its health fails), with the routes count and health in its summary and the links inside; the solution environment says when it has no variable, and Not ready is red only above zero. The spacing is fixed: the monitor's summary and cards, a spa's vitals (five in a row, inside the card), the empty panes and the summary cards on a phone (two a row); the spa note of the monitor is grey, as it informs.

### Fixed

- `boto-rb-management-ui`: in the monitor, a spa that `boto run` serves gets its own subtabs (Pages, JS errors, APIs) before any page view arrives; the Streams section of a service sits inside its card; opening a trace scrolls to its detail, drawn under a list of up to 50; the Requests card says its rate is the average of the period, and the In progress card shows the open streams beside the requests.

## [2.3.1] - 2026-12-11

### Fixed

- `boto-rb-management-ui`: the Services tab lists the spas that `boto run` serves through Vite (the `spa` badge, the port and whether Vite answers), which it left out in development; the page title is `<solution> · Boto management UI`, no longer "Boto gateway panel".

## [2.3.0] - 2026-12-10

### Added

- `examples/` (proposal 0056): five complete solutions to run, each with its README, demo accounts and a smoke test the CI runs: `store` (the tutorial's solution), `taskboard` (JWT, server-sent events and a React frontend), `clinic-api` (API versions, partner keys and a named JWT strategy), `kitchen` (the `web` template without Node) and `helpdesk` (live queue over Redis with two processes and a React console). `examples/README.md` lists them with their demo access.
- `boto-rb-cli`: the proxy of the `vite.config.ts` generated for a spa puts the ref's prefix in front of the `path` of each `Set-Cookie` (proposal 0068), so a cookie the API writes with `path=/auth` comes back to `/<ref>/auth`. A spa generated before copies `prefixCookiePath` and the `configure` of `proxyFor` from a newly generated `vite.config.ts`.
- `boto-rb`: `redirects` and `redirect_to(path, status: 303)` in the endpoint answer a redirect to a path of the same site (`302`, `303`, `307` or `308`), with the `SCRIPT_NAME` in the `Location` and the endpoint's cookies; the OpenAPI gets the `303` response with `x-boto-redirect`, and `call_endpoint` and `Builder#invoke` receive a `Boto::Endpoint::Redirect` without following it (proposal 0065).
- `boto-rb-cli`: the TypeScript client of an operation with `redirects` does not follow the redirect and returns `{ redirect }` (proposal 0065).
- `boto-rb`: `body Schema, form: true` accepts an HTML form (`application/x-www-form-urlencoded`) besides JSON, with the same coercion and `422`, `400` for a malformed body and `413` above 1 MiB; it reuses the form `:csrf` already read and is refused with `Boto::FormFile`; the OpenAPI lists both content types (proposal 0066).
- `boto-rb-cli`: `boto check` warns about an endpoint with `form: true` in a project with `:sessions` and without `:csrf`, or with `skip :csrf` (proposal 0066).
- `boto-rb-web`: `/` and `%` between integers run in the browser, rounding down and raising on zero as Ruby does; float and decimal division stay on the server.
- `boto-rb-web`: a component's selector in a layout renders the component with its own snapshot; its actions go through the page's mirrored endpoint, and the layout reads `cookies[:name]` and `csrf_token` (proposal 0067).
- `boto-rb-web`: `csrf_token` in every template gives the request's masked token on the server and reads the page's `<meta name="csrf-token">` in the browser, for a native form in a component (proposal 0067).
- `boto-rb-web`: `cookie:` names the cookie of a state with `store: :cookie`, so a layout can read it (proposal 0067).

### Changed

- `boto-rb`: the `path` of an endpoint's `Set-Cookie` (`set_cookie` and `delete_cookie`) gets the `SCRIPT_NAME` in front (proposal 0068), as the `Location` of a redirect does: behind a gateway, `path: "/auth"` goes out as `path=/tickets/auth`. Without a mount prefix nothing changes.

### Fixed

- `boto-rb-web`: a child's `input` declared with a schema (or a list of one) keeps the schema instances a parent passes from its own state, instead of refusing them with "must be an object".
- `boto-rb-redis`: a lambda in `url:` of `PubSubStore` is read on `start` and of `RateLimitStore` on first use, no longer when the store is built, so `boto check` and `boto openapi` build an app whose production config names `REDIS_URL` without the variable.
- `boto-rb-redis`: `PubSubStore#start` works outside a Fiber scheduler, so `boto deploy` (one process or a pool) no longer stops with "No scheduler is available!": the reader is a thread, and a store started again after `stop` (the parent of a worker pool stops its apps before the fork) opens a new connection.

## [2.2.0] - 2026-12-09

### Added

- `boto-rb-data`: `Boto::Repository.test_transaction { ... }` isolates a test with a rollback (proposal 0061). A `publish` after an operation's commit runs inside it; a `publish` inside a `transaction` and `concurrently` are still refused, and it refuses to run inside another transaction. The generated repository test suggests it.
- `boto-rb`: `Boto::Boot#app(name, start: false)` builds an app without starting its plugins, for the commands that read only its API contract (proposal 0062).
- `boto-rb-security`: `plugin.use :auth, strategies: { admin: { strategy: :jwt, ... } }` declares strategies by name in `config/plugins.rb`, with the project env; an endpoint uses one with `authenticate :admin`, and `issue_token(..., strategy: :admin)` signs with it. OpenAPI documents it under its name (proposal 0063).

### Changed

- `boto-rb-security`: the `:auth` strategies read a secret given as a lambda when the plugin starts (or on first use), not when it is configured; a missing one stops the boot with `plugin :auth failed to start`. A `:jwt` `secret:` must be a non-empty String.

### Fixed

- `boto-rb`: `boto db`, `boto check` and `boto run` no longer fail with `uninitialized constant` when `config/plugins.rb` names a class of the project (an auth strategy, a rate limit key): `Boot#configuration` sets up the project's loaders while it reads the file.
- `boto-rb-web`: a page no longer misses a live refresh when an action re-signs its snapshot. The stream of the new snapshot opens before the previous one closes, and the refreshes already waiting are kept; before, a message published while the stream changed (often the action's own) was lost.
- `boto-rb-cli`: `boto openapi`, `boto client` and `boto check` no longer need a migrated database nor the project's secrets to read the API contract (proposal 0062).
- `boto-rb`: a `publish` after an operation's commit no longer raises `Boto::PubSub::TransactionError` in a test isolated by `test_transaction`; a test isolated with `transaction(rollback: :always)` still raises it.

- `boto-rb-gateway`: the `test/test_helper.rb` of the gateway template boots with a fixed test
  `BOTO_SECRET_KEY`, so the gateway tests no longer fail when it routes to a web project.

## [2.1.0] - 2026-12-09

### Added

- `boto-rb-web`: web projects serve images, icons and fonts from the top of `src/assets/` at `GET /boto-web/assets/:name` (proposal 0060). A layout writes their URL with `asset_path(name)`, with the gateway prefix and `?v=<digest>`; the versioned request is cached as `immutable`, every response carries `nosniff` and an SVG a sandboxing CSP. Files are read at boot (2 MiB each at most) and reloaded in development; `Boto::Web::MissingAssetError` for a name that is not served.
- `boto-rb-cli`: `boto check` warns about a file in `src/assets/` that a web project does not serve and fails on a layout asking `asset_path` for a name that is not served.

## [2.0.0] - 2026-12-09

### Added

- `boto-rb`: cookies in endpoints (proposal 0057). `cookie :name` and `sets_cookie :name, path:, domain:, same_site:, http_only:, secure:` declare them, checked at boot; `get_cookie`, `set_cookie(name, value, expires:, max_age:)` and `delete_cookie` read and write them, with `http_only: true`, `same_site: :lax` and `secure` outside development or on HTTPS by default. The `:sessions` cookie is refused, an undeclared cookie raises in development and test, and the `Set-Cookie` headers also go on an error response. The OpenAPI document describes them (`in: cookie`, `Set-Cookie`, `x-boto-cookies`).
- `boto-rb-cli`: the TypeScript client no longer takes cookie parameters as arguments; `boto check` warns about an undeclared endpoint cookie and about a state-changing endpoint that reads a cookie without `:csrf` or `same_site: :strict`.
- `boto-rb`: an endpoint with a view answers HTML to a browser (proposal 0058). `Builder#attach_view(endpoint, responder)` links a responder to a `get` or `query` endpoint with `returns`; a request that prefers `text/html` runs the endpoint and hands the serialized return to `responder.call(value, env)`, and any error of that request to `responder.error(status, env)`; other clients still get JSON. `Builder#invoke(endpoint, env, **params)` runs an endpoint in process (its `:auth`, `authorize`, `rate_limit` and params, serialized by `returns`) and `Builder#check_invocable!` checks a pair at boot. `Boto::ViewLayer` finds, with Prism, the operations, repositories and models a view or component references.
- `boto-rb-web`: `Boto::View` (proposal 0058), in `src/views/<feature>/<action>.rb` beside its template, mirrors the endpoint at `src/endpoints/<feature>/<action>.rb`: `mount(value)` receives the endpoint's return, the endpoint's params are its readers and stay signed in the snapshot, actions and `subscribe` run through the endpoint's plugins and middlewares, `reload` (and the browser's refresh) runs the endpoint again, and `call_endpoint(Endpoint, **params)` runs another one, an error arriving as `Boto::View::EndpointError` (`status`, `messages`). Errors of the page render a minimal error page.
- `boto-rb-web`: components declare `source Endpoint, **mapping` to mount with an endpoint's return, refreshed when their inputs change or when a channel of their `subscribe` is published (over the page's single stream), and have `call_endpoint`.
- `boto-rb-web`: browser objects in views and components: `state ..., store: :local | :session | :cookie`, `cookies[:name]` with `set_cookie` and `delete_cookie`, `browser` (`location`, `language`, `time_zone`, and `navigate`, `replace`, `back`, `copy`, `focus`, `scroll_to` from an action, run after the states; `navigate` stays on the same site), and `action def name(event)` with a `Boto::View::Event` whose `target.data` keys are snake_case symbols.
- `boto-rb-web`: in development and test, the boot raises `Boto::View::LayerError` for a view or component that references an operation, repository or model of the project or its refs.
- `boto-rb-cli`: `boto g view <feature>/<action>` writes the endpoint (with a schema and `returns`) when missing, the `Boto::View`, its template and tests; `boto g component --source <endpoint>`; `boto add web` starts with an endpoint and its view; `boto check` fails on the `view_layer` rule and its web warnings read `views/`.

### Changed

- **BREAKING** `boto-rb-web`: a page is a `Boto::Endpoint` with `returns` and a `Boto::View` (proposal 0058). To migrate each `Boto::PageEndpoint`: keep its route, params and plugins in a `Boto::Endpoint` under `src/endpoints/`, with the data its `mount` loaded returned by `call` through a schema in `returns`; move its states, actions and `subscribe` to a `Boto::View` at the mirrored path under `src/views/` whose `mount(value)` copies the return into states; replace operations and repositories in actions with `call_endpoint`, and `env`, `request` and `principal` (the view has none) with endpoint params, `cookies` and `browser`.
- **BREAKING** `boto-rb`: `.rb` files in `views/` load under `<Project>::Views`; `Boto::ViewsLayoutError` is gone.
- `boto-rb-web`: the runtime budget is 16 KB gzipped.

### Removed

- **BREAKING** `boto-rb-web`: `Boto::PageEndpoint`.

## [1.0.0] - 2026-12-09

### Added

- `boto-rb`: encrypted credentials per project (proposal 0055): `config/credentials.yml.enc` (AES-256-GCM, OpenSSL) with the key in `BOTO_MASTER_KEY` or `config/master.key`; top-level keys named after an environment apply only there, the others everywhere. Read with `app.credentials` (`config/app.rb`, endpoints, operations), `plugin.credentials` (`config/plugins.rb`) and `Boto::Plugin#project_credentials`; `Boto::Credentials#fetch` and `#dig`, with `inspect` showing only the keys. `Boto::App` and `Boto::App::Builder` take `credentials:`.
- `boto-rb-cli`: `boto credentials edit|show [project]`. `boto check` warns about a `config/master.key` git does not ignore and about credentials the local key does not open; `boto deploy prepare` never copies `*.key` files; `boto deploy` accepts a web project with credentials and no `BOTO_SECRET_KEY`.
- `boto-rb-data`: `credentials` in the ERB of `config/database.yml`; a missing key fails only in the chosen environment's block.
- `boto-rb-security` and `boto-rb-web`: without `BOTO_SECRET_KEY`, `secret_key` from the project's credentials is the secret of `:sessions`, `:csrf` and the views' snapshot.

### Changed

- `boto-rb-data`: `config/database.yml` accepts `url` together with separate fields (the fields win), `username` (instead of `user`), `pool_timeout`, the PostgreSQL options `sslmode`, `sslrootcert`, `connect_timeout`, `search_path`, `encoding` and `application_name`, and `driver_options` for the rest of libpq (proposal 0054).

### Removed

- `boto-rb-cli`: the `boto check` warnings about `app.use`, `config/environments/<env>.rb`, the plugin order before 0.26 and the middleware names outside `Middlewares`; the boot now fails on those forms (proposal 0054).
- `boto-rb-data`: the `url:` option of `plugin.use :database` (and its `warn_output:`); the connection lives only in `config/database.yml`, and `url:` now stops the boot (proposal 0054).
- `boto-rb`: `app.use` in a config file and the single file `config/environments/<env>.rb`; both now stop the boot with `Boto::Configuration::RemovedError`, which says where to move them. Code that builds a `Boto::Configuration` by hand declares plugins with `declare_plugin` (proposal 0054).
- `boto-rb`: the old middleware names outside `Middlewares` (`Pedidos::RequestId`); use `Pedidos::Middlewares::RequestId` (proposal 0054).
- `boto-rb-security`: the aliases `Boto::Plugins::Auth::Bearer`, `Basic`, `ApiKey`, `Jwt` and `Signature`; use `Boto::Authentication::*` (proposal 0054).

### Fixed

- `boto-rb-telemetry`: the trace sampler draws from Ruby's default generator, which each forked worker reseeds, instead of a `Random` built before the fork that gave every worker the same draws.

## [0.36.0] - 2026-12-05

### Added

- `boto-rb`: `App#route_labels` lists the routes a metric is counted under: the endpoints (with their `operationId`), the pages and raw routes an app extension adds, and the labels it declares with the new `Builder#label` (proposal 0053).
- `boto-rb-web`: each action, refresh, block and mount of a view or component is labeled `POST /_boto/web/<class>#<name>` (the class without the project's namespace, in snake_case), built at boot and written to `env["boto.route"]` once the snapshot and the action are checked.
- `boto-rb-telemetry`: the route series come from `App#route_labels`, so a web project gets one series per page and per action instead of the series without a route.
- `boto-rb-management-ui`: the Services tab lists the pages of a web project with a `page` badge, and `/services.json` gives each route a `kind`.

## [0.35.0] - 2026-12-05

### Added

- `boto-rb-web`: `Boto::PageEndpoint` reads the request, as `Boto::Endpoint` does (proposal 0052).
  - `env`, `request` (a `Rack::Request`: cookies, headers, `request.session`) and `principal`, in `mount` on the page's GET and in actions, refreshes and server blocks on `POST <base>/_boto/web`.
  - `set_cookie(name, value, **options)` and `delete_cookie(name, **options)` put a `set-cookie` on the HTML or JSON response, with `http_only: true`, `same_site: :lax`, `path: "/"` and `secure:` on HTTPS by default. The session cookie of `:sessions` is refused.
  - `build(env:)` builds a page with a request in tests; without it, the request is empty.
  - Components (`Boto::Component`) stay without a request: what they need comes as an input.
  - A `param` or `state` named `env` is refused.

### Changed

- **BREAKING** (`boto-rb-web`, `boto-rb`, `boto-rb-cli`): a page is an endpoint and `views/` holds only templates (proposal 0051).
  - `Boto::View` is now `Boto::PageEndpoint`, with the same DSL. Its class lives in `src/endpoints/<feature>/<action>.rb` under the project's namespace (`Painel::Orders::Index`, no `Views::`), and its template in the mirrored `src/views/<feature>/<action>.html.erb`, with its scoped `.css` beside it.
  - Components live in `src/components/` (a default folder, `paths: { components: }` in the Botofile), loaded under `Painel::Components`, with their template and `.css` in `src/views/_components/`.
  - A Ruby file anywhere in `views/` stops the boot with `Boto::ViewsLayoutError`, which lists a `git mv` per file. A page without its template, or under a version folder (`endpoints/v2/`), stops the boot too.
  - `boto add web`, `boto g view` and `boto g component` write the new layout, with tests in `test/endpoints/` and `test/components/`. `boto g endpoint` still writes a `Boto::Endpoint`, in a web project too.
  - `boto check` no longer warns about a top-level `components/` folder, and warns about a template in `views/` that no page renders.
  - Migrating a 0.34 web project:
    - move each page with `git mv src/views/<f>/<a>.rb src/endpoints/<f>/<a>.rb` and each component with `git mv src/views/_components/<n>.rb src/components/<n>.rb` (the boot error prints these commands);
    - rename `Boto::View` to `Boto::PageEndpoint` and drop `Views::` from the class names;
    - move the tests from `test/views/` to `test/endpoints/` and `test/components/`.
  - Snapshots signed by 0.34 no longer load: the class names changed.

### Fixed

- `boto-rb-web`: a click or a submit on a component whose module is still loading is no longer lost; it is held and runs once the component mounts.
- `boto-rb-web`: a `<select [(model)]>` shows the option of its state and keeps the one the user picks; it used to jump back to the first option, so the screen showed one option while the state held another.
- `boto-rb-web`: the actions, refreshes and server blocks of one component go one at a time, each built from the snapshot the previous answer brought; two quick clicks no longer start from the same state and lose the first change.
- `boto-rb-cli`, `boto-rb`, `boto-rb-data`: the Botofile, the Gemfiles, the `.env*`, the `database.yml` and the generated files are read as UTF-8; under a US-ASCII locale, an accented Gemfile broke `boto add` with `invalid byte sequence in US-ASCII`.
- `boto-rb-cli`: a migration generated in the same second as the latest one of the project gets the next second, so `create_orders` no longer shares the version of `create_products` and runs before it.
- `boto-rb-cli`: the test `boto g view` generates sends `HTTP_HOST`, so the page answers 200 instead of the 403 of `:hosts`.
- `boto-rb-cli`: `src/helpers/` of a web project no longer shows as an extra loaded folder in `boto check`.
- `boto-rb-web`: `not_found` exists in `Boto::PageEndpoint`, as the guide says; it answers 404 through the app's error response instead of a 500.
- `boto-rb-web`: a child component in a row the browser rendered mounts: the runtime asks the server for it with the new `mount` envelope, which checks its class against the templates, coerces its inputs and answers its HTML with a signed snapshot (proposal 0052). It used to stay empty until a reload.

## [0.34.1] - 2026-12-05

### Fixed

- `boto-rb-web`: text typed into a `[(model)]` field before its component mounts is no longer replaced by the snapshot's state; the mount keeps it and replays the field's event, so its handlers (a debounced save, say) run.

## [0.34.0] - 2026-12-05

### Added
- New gem `boto-rb-web`, experimental until 1.0: stateful views and components, rendered on the server and updated in the browser. `Boto::View` declares a page with the endpoint DSL (`get`, `param`, `layout`, `authorize`, `skip`) and `def mount`; `Boto::Component` declares `state`, `input`, `computed`, `arg`, `action def`, `selector` and `subscribe`; `Boto::Helper` declares `client def` methods shared by the project's views.
- The `web` template, experimental until 1.0: `boto add web <name> [--css tailwind]` creates a project with pages in `src/views/`, components in `src/views/_components/`, layouts in `src/views/_layouts/`, CSS in `src/assets/application.css` and browser hooks in `src/assets/hooks/`.
- Templates (`.html.erb`) compile the subset of Ruby they use to JavaScript for the browser; the rest renders on the server. Actions go to `POST <base>/_boto/web`, and the page state travels in a snapshot signed with HMAC-SHA256, under a key derived with HKDF from `BOTO_SECRET_KEY`.
- Views and components subscribed to events receive live updates over server-sent events at `GET <base>/_boto/web/events`, through the `:pubsub` plugin.
- A link to another view of the same project changes the page without a full reload; add `data-reload` to the link to force a normal navigation.
- Components can ship their own scoped CSS (`<name>.css` next to the template), and the project stylesheet can use Tailwind through `tailwindcss-ruby` in the project's `Gemfile`, minified outside development.
- `app.web snapshot_ttl:` in `config/app.rb` sets how long a signed snapshot stays valid (12 hours by default); `Boto::Configuration#web` and `Boto::Web::Settings` validate it.
- `app.web transport:` accepts `:http`, the only transport for now (actions by `POST` and live updates by SSE); the option is reserved for a WebSocket transport, and any other value stops the project at boot.
- `Boto::Component.render(instance)` returns the HTML of a view's or component's template, as the page renders it, for tests with no app, server or secret key.
- `:sessions` plugin, with an AES-256-GCM encrypted cookie named `_<project>_session` by default; options `key:`, `expire_after:`, `same_site:` and `secure:`.
- `:csrf` plugin, which runs on the endpoint: it checks a token masked per session, sent in the `X-CSRF-Token` header or the `authenticity_token` field, and checks the `Origin` header. Use `skip :csrf` to opt out.
- `:secure_headers` plugin, with a default Content Security Policy that works with the browser runtime, and HSTS only over https outside development.
- `Boto::Security::SecretKey` reads `BOTO_SECRET_KEY` and derives the subkeys the plugins use.
- `boto g view <project> <name>` and `boto g component <project> <name>` generate a page or a component with its test (`--skip-tests` and `--force` apply).
- `boto run` writes `BOTO_SECRET_KEY` to the `.env.development.local` of a web project and reloads it on changes to `.erb`, `.css` and `.js` files.
- `boto deploy` refuses a web project that has no `BOTO_SECRET_KEY`.
- `boto check` warns, in web projects, about a view without a route, components in a `components/` folder at the top of the code (they belong in `views/_components/`), each template read that runs on the server (file and line), a `client def` helper outside the browser subset, a Tailwind class built with an ERB output, a state that looks like a secret (states go to the browser in the snapshot) and a view that subscribes to events without `:pubsub`.
- The browser runtime is served at `/boto-web/`, with a budget of 15 KB gzipped.
- `views` is a project folder (`src/views/` by default), and `paths:` in the Botofile accepts a `views:` key; `Boto::ProjectLayout#views_root` gives its location.
- `Boto::ViewsLayoutError` is raised at boot when the views folder breaks the layout rules.
- `Boto::AppExtensions.register` lets a gem hook into `Boto::App::Builder` before the router compiles; `Boto::App::RackResponse` is a Rack response value that the app returns as is.
- `Boto::Stream::Writer#forward` accepts a `frame:` to send a ready-made server-sent event frame.
- `Boto::Template` has a `web` attribute and `Boto::Templates.web?` tells whether a template is the web one.

## [0.33.1] - 2026-12-04

### Changed

- `boto add spa` pins newer frontend packages: React 19.3.1, Vite 8.4.1, `@vitejs/plugin-react` 6.3.1, TypeScript 6.0.3, `@types/node` 26.6.11 and `web-vitals` 6.2.3 (the telemetry agent uses only `onLCP`, `onINP`, `onCLS`, `onFCP` and `onTTFB`, which 6.x keeps). The spa's `tsconfig.json` now references `tsconfig.app.json` (`src/`) and `tsconfig.node.json` (`vite.config.ts`, with the Node types), so `tsc -b` also type-checks the Vite config and keeps its build info in `node_modules/.tmp`. Existing spas keep their `package.json` and `tsconfig.json`; Vite 8 needs Node 20.19 or 22.12 and later.

## [0.33.0] - 2026-12-04

### Added

- `precision:` and `scale:` on `BigDecimal` fields of `Boto::Schema` and on endpoint params (proposal 0049): `field :price, BigDecimal, precision: 10, scale: 2` answers 422 for a value with more decimal places ("must have at most 2 decimal places") or more digits before the decimal point ("must have at most 8 digits before the decimal point"), without rounding; trailing zeros do not count. `precision:` without `scale:` means `scale: 0`. The OpenAPI field gains the matching `pattern` and the `x-boto-precision` and `x-boto-scale` extensions.
- `boto g schema` writes the constraints of the field specs, like `boto g model`: `name:string{120}` becomes `field :name, String, max: 120` and `price:decimal{10,2}` becomes `field :price, BigDecimal, precision: 10, scale: 2`. Schemas generated before keep their lines; add the options by hand.

### Changed

- `Boto::Model` checks `precision:` and `scale:` of a `BigDecimal` field: a value out of them raises `Boto::Model::Invalid`, where before it only shaped the database column (SQLite stored it as given, Postgres failed on insert). Raise the `precision` or round the value before building the model.

## [0.32.0] - 2026-12-04

### Added

- The src layout (proposal 0048): a project with a `src/` folder keeps its code there (`src/endpoints`, `src/models`, `src/operations`, `src/repositories`, `src/schemas`, `src/middlewares`), under the same namespaces (`src/models/order.rb` is still `Sales::Order`); `config/`, `db/` and `test/` stay at the project root, and `test/` mirrors `src/` without its name. `boto add webapi` and `boto add library` generate it, and `boto g` writes the code in `src/` and the test in `test/<kind>/`. A project without `src/` keeps the flat layout, with no warning; a project with `src/` and a code folder at its top (`endpoints/`, `models/`...) fails with `Boto::MixedLayoutError`. A spa's `src/` is unchanged.
- `boto` runs from any folder of the solution: it finds the `Botofile` in the folder or its parents, and inside a project's folder that project is the default project of `run`, `test`, `check`, `openapi`, `db`, `generate`, `console` and `deploy prepare`. The order is the project named in the command, then the folder, then `BOTO_PROJECT`. Relative paths in the arguments (`openapi -o`, `deploy prepare --out`) start from the folder the command was typed in; `boto run` prints the solution root it uses when started from another folder.
- The `boto` installed as a gem hands the command over to the solution's `bin/boto`, so it runs the framework version of the solution's `Gemfile.lock` (`BOTO_DISPATCHED` marks the handover).
- `boto check` warns about a `Gemfile.lock` inside a project: the solution reads only the one at the root.

### Changed

- `boto add` no longer writes `bin/boto` and `bin/console` in the project (webapi, library, spa and gateway): `boto` works from the project's folder. The scripts of existing projects keep working.
- The `bin/boto` of a new solution sets `BOTO_DISPATCHED`.

### Fixed

- `boto bundle` installs the gems a project adds: the child `bundle install` no longer inherits
  `RUBYOPT=-rbundler/setup` from the CLI, which made it resolve against the installed gems only and
  fail with "Could not find gems matching ... in locally installed gems".

## [0.31.0] - 2026-12-04

### Added

- The documentation site (proposal 0045) in `site/`, published to GitHub Pages: English by default and Portuguese under `/pt-BR/`, an 11-chapter getting started tutorial built from a real run (`site/_tutorial/`), the guide and a reference of every CLI command, plugin, `config/app.rb` method and environment variable. The README is now a short English page that points to it.
- Server-sent events (proposals 0043 and 0044). An endpoint declares `events status: StatusSchema, item: ItemSchema` and returns `stream(subscriptions) { |events| ... }`; the block calls `events.emit(:status, data, id:)`, `events.forward(subscription, after:)` (forwards what the channels receive, with a heartbeat while it waits) and `events.close(reconnect:)`. `events.last_id` is the client's `Last-Event-ID`. `events` cannot be combined with `returns`, `body` or `status`; an endpoint with `events` that returns anything but `stream` is a 500.
- `subscribe(*channels)` and `publish(channel, event, data, id:)` in endpoints, operations and middlewares. Subscribe before reading the snapshot so nothing published in between is lost; a subscription the stream does not adopt is closed when the request ends. `publish` inside a transaction raises `Boto::PubSub::TransactionError`. Data is written as the schemas write it (Time, Date, BigDecimal, models).
- The `:pubsub` plugin (`store:`, `on_publish_error: :raise | :log`, `error_output:`) with `Boto::PubSub::MemoryStore`, shared by every project of the solution in one process, and a `pubsub` health check.
- `Boto::Redis::PubSubStore` in `boto-rb-redis` (`url:`, `solution:`) for several processes: one subscription connection per process, `subscribe` waits for Redis to confirm, channels prefixed with `boto:pubsub:<solution>:` and connections named `boto-pubsub-<solution>` (`CLIENT LIST`), and after a connection loss the subscriptions close with `:pubsub` and the store reconnects with growing waits.
- `app.streams heartbeat: 15, max_duration: 3600, max_connections: 1_000, max_per_client: 20, queue_size: 100` in `config/app.rb`. Past the limits a new stream gets 503 (`max_connections`, draining) or 429 (`max_per_client`, by principal or client IP) with `Retry-After`. `App#streams` is the registry of open streams and `App#stream_observer=` receives their events.
- Shutdown with streams: `app.drain!` refuses new streams and closes the open ones; `Server#drain` waits for them within the same timeout and cuts the ones still running.
- The OpenAPI document describes an events endpoint with a `text/event-stream` response, `x-boto-events` and the 429 and 503 errors.
- The generated TypeScript client: `src/api/boto/events.ts` (a fetch reader that reconnects with backoff, sends `Last-Event-ID`, honors `Retry-After` and stops on `boto.end`), a typed `operation.subscribe(params, handlers, options)` for each events operation, and `createClient({ headers })` accepting a function read on every request.
- `:telemetry` measures the streams of each route (opened, resumed, refusals and closings by reason, duration, events, failures, overflows) and the open streams of the process; the gateway stores them and the monitor panel shows a Streams section and a `stream` badge on the route.
- `boto check` warns about an endpoint with `events` in a project without `:pubsub`, and about `:pubsub` in memory when production runs more than one process.
- The `sse` benchmark (`benchmarks/sse.rb`).
- `boto g repository <project> <name> --model <project>/<model>` stores a model of the project or of one it references (`entity Catalog::Product`, table from the model or `--table`) (proposal 0046).
- `boto g migration` accepts fields with the model's syntax when its name is `create_<table>` or it gets `--table`.
- `references` in `boto g model` and `boto g migration` finds the model in the project or its refs, in Botofile order; a model from a ref gets `belongs_to :name, model: "Ref::Name"`, and `ref/name:references` picks one when the name is in two refs. The foreign key is written only when a migration of the project creates the table; otherwise the column gets an index and a note.
- `boto db` notes the migrations of a project that is not HTTP (they are never applied), and `boto check` warns about `db/migrations/` or `config/database.yml` in such a project.
- The management UI (proposal 0047), in the new gem `boto-rb-management-ui`: the panel of the services and the monitor, moved out of the gateway. In development it is a companion of `boto run`, on `BOTO_MANAGEMENT_PORT` (`3900` by default), once the gem is in the bundle. In production, `boto deploy prepare management-ui` and `BOTO_PROJECT=management-ui boto deploy` serve it on its own, behind Basic auth (`BOTO_MANAGEMENT_USERS`), with the monitor's database (`DATABASE_URL`) and the variables `BOTO_MONITOR_TOKEN`, `BOTO_MONITOR_RETENTION` and `BOTO_MONITOR_PUBLIC_INGEST`.
- `boto run` exports `BOTO_MANAGEMENT_URL` to the projects; the gateway's `GET /` answers `{"status":"up","panel":"<url>"}` when it is set.
- `boto run` warns in development when a service uses `:telemetry` and the bundle has no management UI, since nothing would be monitored.

### Changed

- The internal classes of `boto-rb-cli` moved out of `lib/boto/cli/support/` into folders that name their namespace (proposal 0042): `Boto::CLI::Gemfiles`, `Generators`, `Server`, `Frontend`, `Deployment`, `Db`, `Warnings` and `Workspace` (e.g. `Boto::CLI::FrontendClientSync` is now `Boto::CLI::Frontend::ClientSync` and `Boto::CLI::Generator` is `Boto::CLI::Generators::Base`). The commands and the public API are unchanged; a plugin that reached into these classes needs the new names.
- The same reorganization in the other gems, with public names kept: the agent of `boto-rb-telemetry` is grouped under `Boto::Telemetry::Tracing`, `Instrumentation`, `Delivery` and `Metrics` (e.g. `Boto::Telemetry::Sampler` is now `Boto::Telemetry::Tracing::Sampler`); the gateway's panel pieces live under `Boto::Gateway::Panel::` and its routing under `Boto::Gateway::Routing::`, and the panel script and stylesheet are served from parts joined at boot (same `/_boto/monitor.js` and `/_boto/panel.css`); the migration DSL moves under `Boto::Migration::Dsl` and `Recorders`, and the repository's model mapping under `Boto::Repository::Mapping`. `Boto::App`, `Boto::Endpoint`, `Boto::Boot` and `Boto::Configuration` are split into smaller classes behind the same API.
- **BREAKING:** the gateway only routes in development. In production it mounts nothing and its `GET /` only answers the status. The panel (`/_boto`) and the monitor (`/_boto/monitor/...`) are the management UI's, and `:telemetry` sends its batches to `<BOTO_MONITOR_URL>/ingest` (it was `<url>/_boto/ingest`).
- **BREAKING:** `startTelemetry()` in the generated `src/api/boto/telemetry.ts` is `async` and returns a `Promise<void>`.

### Removed

- **BREAKING:** the `:gateway` options `panel:`, `retention:` and `public_ingest:`. Passing them fails at boot. Their replacements are `BOTO_MONITOR_RETENTION`, `BOTO_MONITOR_PUBLIC_INGEST` and the management UI's Basic auth (`BOTO_MANAGEMENT_USERS`).
- `boto add gateway` no longer generates the panel's `:auth` in `config/environments/production/plugins.rb` (with `PANEL_USERS`) nor `config/database.yml`, and the gateway's Gemfile no longer gets `boto-rb-security`, `boto-rb-data` and the database driver: a template that mounts its refs has no database (`Boto::Templates.database?`).

### Fixed

- Eager loading the core alone no longer raises `NameError` for `BigDecimal` in `Boto::Model::Strictness`.
- `boto g model` in a library, worker or spa no longer writes a repository and migration that never run: it writes the model and its test and names the HTTP project that should store it.
- `boto db migrate <project>` on a project that is not HTTP explains that it has no database instead of asking for `config/database.yml`.
- A `belongs_to` to a model of a referenced project (`model: "Catalog::Product"`) finds the repository that stores it in the declaring project (`Sales::ProductRepository` with `entity Catalog::Product`) when the conventional `Catalog::ProductRepository` does not exist, so the boot no longer fails.
- `boto add` no longer declares a template gem (`boto-rb-gateway`) in the project's Gemfile when the root Gemfile already has it, as `boto templates install` leaves it; `boto bundle` refused the duplicate.
- `boto deploy prepare` leaves out local SQLite databases (`*.sqlite3` and their `-wal`, `-shm` and `-journal` files), which carried this machine's data into the prepared folder.
- `boto run` and `boto deploy` write their output as it happens, so the banner and the request logs reach a pipe or `docker logs` without waiting for the buffer.

## [0.30.0] - 2026-12-02

### Added

- The `spa` template: `boto add spa painel --refs pedidos` creates a React frontend with Vite and TypeScript (`package.json`, `vite.config.ts`, `src/`, `bin/` and a `Dockerfile` that builds it with Node and serves it with `boto deploy`). It has no Gemfile and no group in `Gemfile.projects`. A spa references only HTTP projects: a library or a gateway is refused by the Botofile.
- `boto client [project] [--check]` writes a typed TypeScript client for each API a spa references in `src/api/<ref>/` (`types.ts` and `client.ts`, from the OpenAPI document, with no npm dependency). `--check` exits 1 and lists the stale files.
- `boto run` starts the Vite dev server of each spa it serves, writes its client first and again after each reload, and stops Vite on shutdown. With a gateway, the spa answers at `http://host:3000/<name>/` with HMR; its API calls go to `/<ref>` through the Vite proxy. Run `npm install` in the spa first.
- `boto deploy` serves the `dist/` of a lone spa (SPA fallback to `index.html`, immutable cache for `/assets/`), and `boto deploy prepare` writes a fresh `src/api/` into the reduced solution, so a contract change breaks the image build.
- `boto check` fails when the client of a spa is stale (`boto client <project>` fixes it) and warns about a `GET /` endpoint in a gateway project.
- `t.frontend true` in `Boto::Template.define` and `Boto::Templates.frontend?`.
- The gateway (`boto-rb-gateway`) mounts its spa refs at `/<name>` in development, proxied to Vite, and answers `GET /` with `{"status":"up","panel":"<url>/_boto"}` in every environment (no `panel` when the panel is off). The panel lists a spa with `vite`.
- `Boto::App` takes `frontends:` (the Vite URL of each spa ref of a gateway).
- Browser telemetry for spa projects (proposal 0041): `plugin.use :telemetry, browser: { sample:, trace_sample:, routes: }` in the spa's `config/plugins.rb`. The generated `src/api/boto/telemetry.ts` (`startTelemetry()`, `setRoute()`) sends Web Vitals (LCP, INP, CLS, FCP, TTFB), JavaScript errors and the latency of each generated-client call to `POST <base>_boto/rum` on the spa's own server, which checks the origin, size and rate, masks tokens, e-mails and long numbers, aggregates and ships to the gateway with the monitor token. The generated client sends `traceparent`, so a sampled trace goes from the page to the SQL. The only new npm dependency is `web-vitals`.
- The monitor panel shows a spa with its own tabs: Pages (Web Vitals p75 with good, needs improvement and poor ratings, and an info tooltip on each card), JS errors, APIs seen from the browser next to the service p95, Traces and Runtime.
- A new spa gets `config/plugins.rb` (`:health` and `:telemetry`) and, in a solution with `Gemfile.projects`, its own `Gemfile` and group. With `config/plugins.rb` the spa boots as a `Boto::App` with no endpoints whose plugins run in front of its `dist/`, and `boto deploy` serves it like any service. A spa made before keeps working as files, without telemetry.
- `Boto::App.new(fallback:)`: a Rack app that answers the paths no route claims (405 stays 405).
- `Boto::StaticSite` (moved from the CLI to the core) takes `meta:`, injected into `index.html` at boot, and never serves `*.map`.
- `Boto::ClientIp` (the client IP rule of `:rate_limit`, with `trusted_proxies:`), and `:rate_limit` exposes it as `client_ip`.
- `Boto::OpenAPI.operation_id(endpoint)`, and the `:telemetry` route series carry the `operation` of their endpoint.
- `boto run` listening beyond loopback in development generates a `BOTO_MONITOR_TOKEN` when none is set, so the gateway ingest is not open to the network.
- `plugin.use :gateway, public_ingest: true` lets batches reach `/_boto/ingest` through a public proxy; by default the ingest answers 403 when `X-Forwarded-For` or `Forwarded` carries a public address.
- `Boto::ClientIp::PRIVATE_NETWORKS` and `Boto::ClientIp.private?`, `Boto::Configuration#options_of` and `Boto::WebVitals` (the bucket bounds of the web vitals, shared by the agent and the gateway).
- `boto check` warns when a project samples every browser visit in production (`:telemetry, browser: { sample: 1.0 }`), and its production telemetry warnings now cover a spa with `config/plugins.rb`.

### Changed

- `boto check` also checks the plugin gems of a spa with `config/plugins.rb`, and the Botofile refuses a project named `boto` (it would clash with `src/api/boto/`).
- In production, do not publish `/_boto/ingest` on the ingress: point `BOTO_MONITOR_URL` at the gateway's internal address, so a leaked token is not enough to write from outside.
- The CLS buckets have finer bounds around its limits (0.1 and 0.25), so its p75 reads close to the value sent; the panel says the vitals' p75 are estimates.

### Fixed

- The CLI reports a boot error (such as a spa without `dist/`) as `boto: <message>`, without a backtrace.
- Without `:rate_limit`, the browser telemetry's limit per IP trusts the private networks as proxies, so visitors behind an ingress no longer share the ingress IP's limit.
- The service p95 of a browser call leaves out the `HEAD` requests of the same operation, and an empty one explains in the panel that the service must run the spa's Boto version.
- The Dockerfiles of webapi and spa install `libssl-dev` in the build stage: on `ruby:4.0.10-slim`, Bundler builds the `openssl` gem of the lock and failed without it.

- `boto add gateway` now writes `gem "boto-rb-gateway"` in the project's Gemfile, so a deployed gateway loads `:gateway`; a template from any gem adds that gem. A gateway made before needs the line by hand, and `boto check` points at it.
- A production worker that exits within 10 s of starting is replaced after a delay that starts at 0.5 s and doubles up to 30 s, and after 10 such exits in a row `boto deploy` and `boto run --processes` stop with status 1 instead of forking in a loop.

## [0.29.0] - 2026-12-01

### Added

- Authentication schemes in `Boto::Authentication` (`Bearer`, `Basic`, `ApiKey`, `Jwt` and `Signature`) to inherit from: a project subclass overrides `authenticate` and gets the data the scheme already extracted and validated (the token, `username, password`, the key, the verified JWT claims or the signed body). What it returns is the endpoint's `principal`, and `nil` answers 401. `strategy:` and the endpoint's `authenticate` take the subclass, and `strategy: :name` finds `Boto::Authentication::Name`. A new scheme inherits from `Boto::Authentication` itself.
- `authorize { |principal, **params| ... }` in endpoints: runs after `:auth`, a false result answers 403. Asking for an unknown param, `skip :auth` or a project without `:auth` fail at boot.
- `rate_limit limit:, period:, key:` in endpoints: a limit of its own, keyed by a param, a body field or a callable, on the store of the project's `:rate_limit` (or an in-memory one). It counts before `authorize`, stores the key as a digest and answers 429 with `Retry-After`.
- `unauthorized` in endpoints, next to `not_found` and the others.
- `Boto::Security::Password.hash` and `.verify`: scrypt from OpenSSL, with a random salt and the costs stored in the hash.
- `Boto::Security::Token.issue` and `.random`, and `issue_token(claims, expires_in:)` on the `:auth` plugin, which signs with the project's `:jwt`.
- `app.plugin(name)` returns the project's plugin instance, or `nil`.
- `Boto::Security::Secrets.digest` is public.
- `boto check` warns about each middleware file that still defines its class without `Middlewares`.

### Changed

- The middlewares folder (`middlewares/` or the one in `paths:`) loads under `<Project>::Middlewares`: `middlewares/request_id.rb` is `Pedidos::Middlewares::RequestId`. **Rename the class in each middleware file**; the boot fails with the fix otherwise, and `boto check` lists the files. References to the old name (`Pedidos::RequestId`, in `config/app.rb` or endpoints) keep working with a warning until 1.0.
- `Boto::Plugins::Auth::Jwt` (and the other strategies) now take the extracted data in `authenticate` and read the request in `call(env)`. Code that subclassed them and overrode `authenticate(env)` must move to the new contract.

### Deprecated

- `Boto::Plugins::Auth::Basic`, `Bearer`, `ApiKey`, `Jwt` and `Signature`: use `Boto::Authentication::*`. Removed in 1.0.
- Referencing a project middleware without `Middlewares` (`Pedidos::RequestId`). Removed in 1.0.

### Fixed

- The `:auth` that `authenticate` builds for an endpoint now gets the project's env, like the one in `config/plugins.rb`.

## [0.28.0] - 2026-12-01

### Added

- `:telemetry` option `http:` (default `true`): outgoing calls made with `Net::HTTP`, and with `Async::HTTP` when its gem is loaded before the agent starts, become `http` spans named `GET host:port/path status`. The query and the userinfo stay out of the name, and numeric or UUID segments become `:id`.
- `:telemetry` option `propagate:` (`:all`, `:none` or an Array of hosts; default `:all`): sends the `traceparent` header on the outgoing calls to those hosts. The trace of the called service then hangs under the `http` span in the monitor, and a sampled incoming `traceparent` keeps the trace with reason `parent`.
- `:telemetry` option `n_plus_one:` (Integer of 2 or more, or `false`; default `5`): a statement that repeats this many times in one request is an N+1. The monitor groups them by route and statement, and the panel shows an N+1 tab and a badge on the routes. The trace of the request is kept with reason `n_plus_one`.
- `plugin` spans in the traces: each plugin that runs inside a traced request, with its own time (the time of the plugins it calls is taken out).
- `wrap_plugin(plugin, app)` in the core: a plugin can wrap the other plugins of the app, without global state. The `:telemetry` plugin uses it for the `plugin` spans.
- `boto-rb-gateway`: N+1 tab in each service's Monitor view, the distributed trace (the `children` of a trace), `GET /_boto/monitor/services/:service/n_plus_ones.json` and the `boto_monitor_n_plus_ones` table, applied on first use like the others.
- `paths:` in the Botofile, as a keyword or a `paths` block in `project`: moves the code folders of a project (`endpoints`, `middlewares`, `operations`, `models`, `repositories`, `schemas` and `migrations`), and `ignore:` lists the folders that are not code. `boto g`, `boto db` and `boto run` follow the declared folders.
- Free folders: each folder of a project with `.rb` files is loaded under the project's namespace, so `utils/money.rb` is `Pedidos::Utils::Money`. The reserved folders (`config`, `db`, `test`, `bin`, `tmp`, `log`, `vendor`, `public`, `node_modules`, `script` and `scripts`) and the `.rb` files at the project root are never loaded. `boto run` reloads the extra folders in development.
- `boto check` warns about each extra folder that is loaded as a namespace, and suggests `paths ignore:` when it is not code.

### Changed

- Extra folders are now loaded. A folder of a project that is not one of the default ones is loaded as code at boot. Before updating, run `boto check`: a folder that is not code, or a `.rb` file that does not define the constant its path implies, fails the boot. Fix it by adding the folder to `paths ignore:` in the Botofile.
- Outgoing calls of a traced request send the `traceparent` header to every host by default (`propagate: :all`). Use `propagate: :none` or a list of hosts to change that.
- Requests with an N+1 are kept as traces by default, with reason `n_plus_one`, even when the sampler did not draw them.

### Fixed

- Code in folders such as `utils/` was never loaded: the boot passed and the request that used the constant failed with a 500 `NameError`. These folders now load.

## [0.27.0] - 2026-12-01

### Added

- Monitor for the solution, without OpenTelemetry. The `:telemetry` plugin is now an agent that collects request metrics per route and status (count, sum and duration histogram), requests in flight, metrics per operation and result (`success`, `failure` or `error`), errors that became `500` grouped by class and location, traces (with operation and SQL spans, the SQL without values) and runtime (CPU, memory, container limits, GC and database pool). Traces are kept by `sample:` (default `0.05`), by error and by `slow:` (default `0.5` s); in development, all of them.
- `BOTO_MONITOR_URL`, `BOTO_MONITOR_TOKEN` and `BOTO_MONITOR_INTERVAL`: the agent sends batches to the gateway over HTTP, with gzip and `Authorization: Bearer`. In development, the batch goes straight to the gateway of the same process.
- `boto-rb-gateway` receives batches at `POST /_boto/ingest` (token checked in constant time; 413 above 1 MiB decompressed; 429 with 64 batches in progress).
- `boto-rb-gateway` in production: does not mount services; stores the monitor in the project database (SQLite by default, Postgres through `config/database.yml`), with the `boto_monitor_*` tables applied automatically on first use (under an advisory lock on Postgres), and retention through `retention:` (default 7 days for metrics, 3 for traces and errors), purged every hour.
- **Monitor** tab in the `/_boto` panel: a view of the solution and of each service (routes, errors, traces and runtime), with the data served as JSON by `GET /_boto/monitor/...`. In production, the panel sits behind the `:auth` of the gateway project.
- The `gateway` template generates `config/environments/production/plugins.rb` with the panel's `:auth` (users in `PANEL_USERS`) and the `Dockerfile`.
- `boto run` warns, in development, when `:telemetry` is used and the solution has no gateway.
- `boto check` warns when a project uses `:telemetry` and production does not set `BOTO_MONITOR_URL`.
- `Boto::Database::QueryHook` in `boto-rb-data`: `subscribe` and `unsubscribe` receive the SQL and the duration of each query. Without a subscriber, the query is not measured. `:database` turns the hook on by itself.

### Changed

- **BREAKING:** `:telemetry` no longer uses OpenTelemetry. The data goes to the gateway monitor, and there is no OTLP export anymore.
- **BREAKING:** in production, `:gateway` no longer refuses to boot; it only receives batches and serves the panel. It does not route traffic; the ingress still does that. Boot fails without `:auth` in `config/plugins.rb`, without `BOTO_MONITOR_TOKEN` and without `:database`.
- In development, `:telemetry` always collects, and the batch goes to the gateway of the same process every 2 s (`BOTO_MONITOR_INTERVAL` does not apply there).
- The request log line carries `trace_id` and `span_id` only when the request has a trace.
- Migration: replace `plugin.use :telemetry, instrument: ..., metrics: ...` with `plugin.use :telemetry, ...` keeping only `filter:`, `log:`, `sample:` or `slow:`; remove `OTEL_*` from the environment and the `.env`; and remove the `opentelemetry-*` gems from the project's Gemfile, if declared, then run `boto bundle`.

### Removed

- **BREAKING:** `instrument:`, `metrics:`, `span_processor:` and `metric_reader:` of `:telemetry`. Using them fails at boot with the migration message.
- **BREAKING:** the `OTEL_*` variables are no longer read, and export to Jaeger, Grafana, Datadog or any OTLP backend is dropped in this version.
- **BREAKING:** the `opentelemetry-*` and `google-protobuf` gems are removed from the `boto-rb-telemetry` dependencies.

### Fixed

- `boto g model` with a string field without size (`name:string`) wrote `max: ` with no value and the model failed to load.
- `boto deploy prepare` of a gateway copied the services it references, so `boto deploy` refused a solution with several HTTP projects. The gateway now ships alone (its refs only route services in development), and `boto run` of a gateway without refs takes the `PORT` of the process.

## [0.26.1] - 2026-11-30

### Added

- `BOTO_HOST`: the host `boto run` binds when `--host` is not given (default `127.0.0.1`).

### Fixed

- The dev container of `boto new --dev-container` did not expose the services: `boto run` listened on `127.0.0.1`, which only the container reaches, and `devcontainer.json` forwarded no port. The Dockerfile now sets `BOTO_HOST=0.0.0.0` and `devcontainer.json` forwards ports 3000 to 3004. Solutions created before can add both lines by hand.

## [0.26.0] - 2026-11-30

### Added

- `boto new --dev-container`: generates `.devcontainer/` with the official `ruby` image of the solution, a non-root `boto` user and `bin/setup` on create; with `--database postgres` or `mysql`, a `compose.yaml` runs the database next to it (development only: no password, no published port).
- `config/plugins.rb` declares the plugins with `Boto::Plugin.configure do |plugin|`: `plugin.use` (options are merged when a plugin is redeclared in an environment), `plugin.remove`, `plugin.env` and `plugin.env_name`. The order of the lines is the order of execution.
- `config/environments/<env>/app.rb` and `config/environments/<env>/plugins.rb`, optional, loaded after the global files, for the settings and plugins of one environment.
- `boto check` warns (without failing) about `app.use`, about `config/environments/<env>.rb`, and about a plugin order that differs from the one before this change.
- `env["boto.route"]` (the matched route, e.g. `/users/:id`, absent when no route matches) and `env["boto.error"]` (the exception behind a `500`) are set in the Rack env, for plugins and middlewares that wrap the app.
- Gem `boto-rb-telemetry` with the `:telemetry` plugin (`plugin.use :telemetry`, declared after `:health`): one OpenTelemetry span per request, named after the matched route (`GET /users/:id`) and continuing the caller's `traceparent`, with the status and the exception of a `500`; one child span per `Boto::Operation` call, with `boto.operation.result` (`success` or `failure`); one JSON log line per request on stdout, with the `trace_id`; OpenTelemetry metrics exported over OTLP: `http.server.request.duration` (histogram in seconds, with `http.request.method`, `http.route` when a route matches, `http.response.status_code`, `error.type` on 5xx and `boto.project`), `http.server.active_requests` (up-down counter by method and project) and `boto.operation.duration` (histogram in seconds, with `boto.operation`, `boto.operation.result` and `boto.project`), using the HTTP semantic convention buckets (5 ms to 10 s) and `_OTHER` for unknown HTTP methods; the metrics go to `<endpoint>/v1/metrics` every `OTEL_METRIC_EXPORT_INTERVAL` milliseconds (default `60000`), and the shutdown exports what is left; each process exports its own `service.instance.id` (`<host>-<pid>`), in traces and metrics, so each forked worker is a separate instance. Parameters with sensitive names in the query string are masked (`password`, `token`, `secret`, `api_key`, `cookie`, `session` and variations; `filter:` adds names). Without an exporter and with `log: false` the plugin adds no work to the request. Options: `filter:`, `log:` (default `true`), `metrics:` (default `true`) and `instrument:` (`:pg`, `:mysql2`, `:trilogy`, `:net_http`, `:redis`, `:faraday`, each needing its `opentelemetry-instrumentation-<name>` gem in the project's Gemfile). Configured by the standard variables, read from the environment and the project's `.env`: `OTEL_EXPORTER_OTLP_ENDPOINT` (without it nothing is exported and no connection is opened; the logs still work), `OTEL_EXPORTER_OTLP_HEADERS` and `OTEL_SERVICE_NAME` (default: the project's folder name).

### Changed

- Plugins run in declaration order within the global group and within the endpoint group. The global plugins still run before routing and the endpoint plugins (`:auth`, `:rate_limit`) still run after it and accept `skip`. The fixed order (`health → hosts → cors → ...`) is gone.
- The `webapi`, `gateway` and `boto plugin new` templates generate `config/plugins.rb` and `config/environments/<env>/plugins.rb`; `config/app.rb` keeps the project settings (`api_version`, `middleware`, `uploads`).
- Migration: move each `app.use` from `config/app.rb` to `config/plugins.rb` as `plugin.use`; move `config/environments/<env>.rb` to the folder `config/environments/<env>/`; then run `boto check` and review the plugin order it reports, since plugins now run in the order of the lines.

### Deprecated

- `app.use` in `Boto.configure` (in `config/app.rb` or in an environment file) and the `config/environments/<env>.rb` file still work and warn at boot. Both are removed in 1.0.

### Removed

- `Boto::Plugin::ORDER` and `Boto::Plugin.order_index`: a plugin from another gem that read them must stop reading them.

### Fixed

- `bin/boto bundle` after a `boto add` that brings a new gem: `bin/boto` loaded the bundle before anything else and failed with `Bundler::GemNotFound`, so the gems could never be installed through it. It now runs `bundle install` first (once) when the command is `bundle`, and the other commands say to run `bin/boto bundle`. Solutions created before keep their `bin/boto`; copy the new one from a fresh `boto new` to get the fix.

## [0.25.0] - 2026-11-30

### Added

- `concurrently(*callables, timeout: nil)` in endpoints, operations and middlewares, and `Boto.concurrently`: the `Promise.all` of Boto. Under a fiber scheduler (Falcon) the blocks run side by side on fibers; results come back in block order, and the first error by that order is raised after every block finished. Without a scheduler (tests, console) they run in sequence. `timeout:` raises `Boto::Concurrency::Timeout`; inside `Repository.transaction` it raises `Boto::Concurrency::TransactionError`.
- `--processes N|auto` in `boto run` (outside development) and `boto deploy`, and `BOTO_PROCESSES`: the main process boots once, binds the ports and forks the workers, which open their own connections and share the ports. A worker that exits is replaced; `TERM` or `INT` drains every worker.
- `boto run` warns in development when the reactor is blocked for more than 100 ms.
- `boto check` warns about known blocking drivers in `Gemfile.lock` (`mysql2`: use `trilogy`).

### Changed

- `boto deploy` serves with one process per CPU by default (`BOTO_PROCESSES=auto`). State kept in memory is now per worker: the `:memory` store of `:rate_limit` counts separately in each one. Use the Redis store, or `BOTO_PROCESSES=1` to keep a single process.
- The `:health` readiness checks run on fibers under a fiber scheduler, instead of one thread per check.

## [0.24.0] - 2026-11-30

### Added

- `Boto::Middleware`: project middlewares outside the plugin format. A subclass implements `call(env)` and continues with `call_next(env)`; `request(env)` wraps the env in a `Rack::Request`, and options are validated at boot in a private `configure`.
- `app.middleware [A, B]` in `config/app.rb` runs project middlewares in array order, after the global plugins and before routing; `middleware A, **options` in an endpoint runs it for that endpoint only, after `:auth` and `:rate_limit`.
- Projects load a `middlewares/` folder under their namespace (`apps/pedidos/middlewares/request_id.rb` -> `Pedidos::RequestId`).
- Each project declares its gems in its own `Gemfile`. `boto bundle [args]` merges them into `Gemfile.projects`, which the root `Gemfile` loads with `eval_gemfile`: each gem appears once, in a Bundler group per project (`Project#bundle_group`, `boto_project_<name>`), with one `Gemfile.lock` for the solution. Compatible requirements are combined; conflicting versions, sources or options, and gems the root `Gemfile` already declares, are refused with their file and line. Boto gems declared without a version get the solution's version.
- `boto deploy prepare <project> --out DIR` copies a project, its refs and the solution files into a directory, with a Botofile of only those projects, and installs only their gems. `boto deploy` serves the only HTTP project of that reduced solution with production defaults (`BOTO_ENV=production`, host `0.0.0.0`, the `PORT` of the environment, no reload, graceful shutdown).
- `boto add webapi` writes a `Dockerfile` for the project, built from the solution root (`docker build -f apps/<name>/Dockerfile .`), and `boto new` writes a `.dockerignore`.
- `boto check` reports a `Gemfile.projects` that `boto bundle` would change, and a plugin whose gem the project and its refs do not declare.
- `BOTO_PROJECT` is the default project of `run`, `test`, `check`, `openapi`, `db`, `generate`, `console` and `deploy prepare`; a project given on the command line wins.
- `boto console [project]` opens IRB with the solution's code loaded, or with one project and its refs only.
- `boto new` writes `bin/boto` (the solution's `boto` without `bundle exec`), `bin/setup` (bundle, `.env` from `.env.example`, migrations), `bin/console` and `bin/dev`; `boto add` writes `bin/boto` and `bin/console` in the project, which set `BOTO_PROJECT`.
- `Boto::Configuration#plugin_classes` lists the declared plugins without building them.

### Changed

- New solutions: the root `Gemfile` declares only `boto-rb`, `boto-rb-cli` and the `test` group, and loads `Gemfile.projects`. `boto add` writes `boto-rb-security`, `boto-rb-data` and the database driver to the project's `Gemfile` instead of the root one. Solutions whose root `Gemfile` does not load `Gemfile.projects` keep the previous behavior.

- Every layer of the request now answers the errors raised inside it: the endpoint run, each middleware and each plugin. A `Boto::Error` (such as `not_found`, a `422` from the schema, or one raised by a middleware or plugin) or an unexpected error (a `500`, logged once) comes back to the layer outside as `[status, headers, body]` instead of an exception, so `call_next` and a plugin's `app.call` always return a response. Global plugins such as `:cors` now add their headers to these error responses too. The response body and status are unchanged.

## [0.23.1] - 2026-11-29

### Fixed

- Running `boto` outside `bundle exec` with several `boto-rb` versions installed no longer fails with "template :library is official and cannot be redefined": template discovery only reads the latest version of each gem and skips the official templates of other `boto-rb` copies.

## [0.23.0] - 2026-11-29

### Added

- File uploads: a `Boto::FormFile` field in a body schema makes the endpoint accept `multipart/form-data`. `types:` (required) takes any MIME type or wildcard (`image/*`), checked against the type sniffed from the bytes with `marcel` (never the client's name or `Content-Type`); `min:`/`max:` count bytes, and `[Boto::FormFile]` takes several files. Errors: 413 above `app.uploads max_size:` (default 10 MiB; a value above Rack's multipart limit, 10 GiB unless `RACK_MULTIPART_PARSER_BYTESIZE_LIMIT` changes it, fails at boot), 415 for a non-multipart body, 422 per field. Tempfiles are removed after the request, and file names come sanitized.
- `app.file_type` (by `signature:` or `check:`, with optional `extensions:`) for types `marcel` does not know, and `app.file_types` for named sets of types, also from env values. Unknown types fail at boot.
- OpenAPI describes bodies with files as `multipart/form-data`, with an `encoding` per file field and the 415 response, so Swagger UI and Scalar show a file picker.

### Changed

- `boto-rb` depends on `marcel` (`~> 2.1`, MIT and Apache-2.0, no runtime dependencies) for file type detection.

## [0.22.1] - 2026-11-29

### Added

- `boto new` writes an `AGENTS.md` (in English) for coding agents: imperative guidelines per topic (solution and references, Ruby and Zeitwerk, CLI and generators, endpoints and API versions, configuration, models, repositories and migrations, operations, tests), with invalid and valid examples of the common mistakes.

## [0.22.0] - 2026-11-29

### Added

- API versions by folder: endpoints under `endpoints/vN/` (module `VN`) answer at `/vN/...` without the prefix in their declared route; a route that repeats it fails at boot. Unversioned endpoints stay as they are.
- `app.api_version :v1, deprecated: true, sunset: "YYYY-MM-DD"` marks a version deprecated: its responses carry `Deprecation: true` and `Sunset`, and its operations are `deprecated` in OpenAPI. Declaring a version with no endpoints fails at boot.
- One OpenAPI document per version (`/openapi/vN.json`, next to the `:openapi` path and behind the same `auth:`), with that version and the unversioned endpoints; `/openapi.json` keeps them all. Swagger UI and Scalar show a version picker, newest first.
- `boto openapi <project> --api vN`; `boto g endpoint <project> vN/...` leaves the version out of the declared route, looks for schemas in `schemas/vN/` first and prints the effective route.

## [0.21.0] - 2026-11-29

### Added

- New gem `boto-rb-scalar` with the `:scalar` plugin: the Scalar API reference at `/scalar` (`path:`), vendored in the gem (no CDN), with Scalar's telemetry, proxy, AI agent, MCP and developer toolbar turned off. It needs `:openapi`, follows `SCRIPT_NAME` behind the gateway and lives alongside `:swagger_ui`; two plugins on one path fail at boot. The `/_boto` panel links it.

## [0.20.0] - 2026-11-28

### Added

- `Boto::Model`: typed, strict and immutable entities (`class Catalogo::Product < Boto::Model`), with the schema `field` types and constraints, `Boto::Model::Invalid` listing every error, implicit `id`, `created_at` and `updated_at`, `belongs_to` and `has_many` declared by name and resolved at boot, and `Boto::Model::NotLoadedError` for a relationship that was not loaded.
- Repositories take a `Boto::Model` as `entity`: rows become validated models, `create` and `update` validate before SQL and fill the id (UUID v7, v4 or autoincrement) and timestamps, `includes:` loads relationships with one query each, and the boot checks column types.
- `Boto::Migration.define` with `create_table`, `alter_table`, `references`, `up`/`down` and `execute`, over a type catalog for Postgres, SQLite and MySQL. Pending migrations are checked (types, options, names, tables, columns, foreign key types, reversibility) before any SQL runs. `Sequel.migration` files keep running.
- `config/database.yml` per project (ERB with the project env); the `:database` plugin turns on by itself when the file exists. Gems can register automatic plugins in `boto/auto_plugins/*.rb`.
- Botofile: `database :sqlite | :postgres | :mysql` and `ids :integer | :uuid_v7 | :uuid_v4`, for the solution and in a project block (`project "x", ... do ... end`, which also takes `generators`).
- `boto new --database` (SQLite by default) writes `boto-rb-data` and the driver to the Gemfile; `boto add` writes the project `config/database.yml` and adds missing database gems.
- `boto g model` writes the model (with a test of its validation), the repository and the migration from one list of fields (`string{n}`, `text`, `decimal{p,s}`, `json`, `uuid`, `bigint`, `references`), with `--skip-repository` and `--skip-migration`.
- `Boto::Uuid`, `BigDecimal` and `Boto::Json` types for params, schemas and models.
- Tables without id: a model without `id` or timestamps declarations takes them from its table (no `id` column, no id; no `created_at` and `updated_at`, no timestamps), so `id false` and `timestamps false` are only needed for a model without a database or to be explicit; `create_table ..., id: false` with `t.primary_key [...]` for a composite key, repositories that refuse `find`, `update` and `delete` with `Boto::Repository::MissingIdError`, and `boto g model --no-id --no-timestamps` (which writes the migration and leaves the model without declarations).
- `delete_where(**filters)` in every repository; it needs at least one filter.

### Changed

- `boto run <project>` takes the process `PORT` when it serves one project that is not a gateway (`--port` first, then `PORT`, then the project `.env`).
- `boto g migration` writes `Boto::Migration.define`; `boto g repository` names the table with the plural of the last segment (`categories`); an endpoint `:id` follows a uuid model.

### Deprecated

- `app.use :database, url:` in `config/app.rb`: move the connection to `config/database.yml`.

## [0.19.0] - 2026-11-27

### Added

- `boto generate endpoint` derives verb, route and schemas from a known action: `boto g endpoint catalogo products/update` gives `PATCH /products/:id` with `--body product_input` and `--returns product` when those schemas exist (`index`, `show`, `create`, `update`, `destroy`, `search`; nested folders become the route). A missing deduced schema is skipped with a notice; `--no-body` and `--no-returns` turn the deduction off. The output ends with a summary line, and the help lists the actions. The explicit `<verb> <path>` form is unchanged.

### Changed

- A path param without a type is `Integer` when it is `id` or ends in `_id` (it was always `String`).

## [0.18.0] - 2026-11-27

### Added

- New gem `boto-rb-gateway`: the template `gateway` (`boto add gateway borda --refs catalogo,users`) and the plugin `:gateway` (`prefixes:`, `panel:`). In development and test, the gateway mounts the apps of its HTTP refs in the same process, each under `/<project>`, so the solution answers on one port. Refuses to boot in production.
- The `/_boto` panel (development only by default): each service with its prefix, port, health probed in-process, routes, OpenAPI and Swagger links and env variables (sensitive values masked), plus `/_boto/services.json`.
- `boto run`: `PORT` in a project's own `.env` files fixes its port; `PORT=0`, or no `PORT` on a gateway ref, picks a free one. Every service of a gateway also answers on its own port. Other projects keep the sequence from `--port`, skipping fixed ports. Invalid and repeated ports are errors.
- `PORT` is always in `app.env` of a project served by `boto run`, with the port it listens on.
- `Template#mounts_refs`, `Boto::Templates.mounts_refs?`, `App#services`, `App#env`, `App#port`, `Boot.new(ports:)`, `Env#source(key)`, `Env#file_keys`, `Boto::Plugins::SwaggerUi#path`.

### Changed

- The OpenAPI document (development `/openapi.json` and `:openapi`) and the Swagger UI page follow `SCRIPT_NAME`: an app mounted under a prefix gets `servers: [{ url: prefix }]` and prefixed links.
- `Boot#app` returns the app already built for the same project and environment.

## [0.17.0] - 2026-11-27

### Added

- Templates as gems: `Boto::Template.define :name { |t| t.folder; t.http; t.files; t.summary }` in `lib/boto/templates/<name>/template.rb`. `Boto::Templates` loads the official ones and every such file in the bundle's gems, once; a duplicate, a redefined official name or an invalid declaration is an error. `boto add`, `boto run`, `boto openapi` and `boto generate` follow the registry, so a gem's HTTP template is generated, served and gets endpoints.
- `boto templates list | install <gem>`, and `boto add --refs a,b`.
- `boto plugin new <gem> [--plugin NAME] [--template NAME] [--http] [--folder FOLDER] [--name NAME]`: generates a gem that extends Boto with a plugin, a project template or both, wired so `app.use` and `boto templates list` find it.

### Changed

- `Boto::Project::TEMPLATE_DIRS` and `HTTP_TEMPLATES` are gone; use `Boto::Templates.fetch(:name).folder` and `.http`.

## [0.16.0] - 2026-11-27

### Added

- New gem `boto-rb-data` (namespace `Boto::Database`, on Sequel):
  - `Boto::Repository`: `entity` (a `Data`) and `table`; `find`, `find!`, `all(order:, limit:, offset:)`, `where(**filters, order:, limit:, offset:)` (equality, Range, Array, nil), `find_by_<field>` defined at boot, `exists?`, `count`, `create`, `update`, `delete`, `transaction(**options)` and a private `query { |dataset| }`. Only entity fields are accepted, `id` and `created_at`/`updated_at` are managed, values go through Sequel parameters, and unique and foreign key violations become `Boto::Repository::UniqueViolation` and `ForeignKeyViolation`.
  - `app.use :database, url:, pool:`: one connection per project with fiber concurrency, a `database` health check, every repository of the project checked against its table at start, the URL password never shown, times stored and read in UTC.
  - `Boto::Database::Migrator` and `boto db migrate|rollback|status [project]`; `boto generate migration` and `boto generate repository`; `boto test` migrates each project's test database first.
- `repositories/` is a code folder, loaded under the project namespace. `Boto::Project::CODE_DIRS` is the single list of code folders.
- `Boot#configuration(name, env_name:)` and `Configuration#build_only(name)`.
- Plugins without `#call` (lifecycle only) stay out of the request stack.

### Fixed

- `Boot#app` reads the configuration before eager loading the project, so project code can inherit from classes of plugin gems required by `app.use`.

### Added

- `config/environments/<env>.rb`: read after `config/app.rb` for the current `BOTO_ENV`. `app.use` of a plugin already declared in `config/app.rb` merges its options, a new plugin is added, and `app.remove :name` drops one. Plugins are built once, with the final options, so a production-only lambda in `config/app.rb` does not run when the environment file replaces it.
- `.env` files are read at boot with this precedence: process variables, `.env.<env>.local`, `.env.local` (skipped in test), `.env.<env>`, `.env`. The solution's files also reach `ENV` without overwriting it; each project's files stay in its own `app.env`, so two projects can have different values for the same key in one `boto run`. The parser takes `KEY=value`, `export`, comments and quotes, with no interpolation or command substitution.
- `app.env` in `config/` files, `#app` in endpoints and operations, and `<Project>.app` anywhere in the project (`env`, `env_name`, `name`).
- `boto new` ignores every `.env*` file except `.env.example`. Existing solutions can add these lines to `.gitignore`:
  ```
  .env
  .env.local
  .env.*
  !.env.example
  ```

### Changed

- The `webapi` template writes `config/environments/{development,test,production}.rb` instead of `if app.env_name == ...` in `config/app.rb`, and its `test_helper.rb` no longer sets `API_TOKENS`.
- `BOTO_ENV` must match `[a-z][a-z0-9_]*`; any other value fails the boot.

## [0.15.0] - 2026-11-27

### Added

- `Boto::Operation`: base class of operations. `.call(...)` builds the instance (`new` is private) and always returns a `Boto::Operation::Result`; inside, `success(value)` and `failure(code, message, **details)` build it, and any other return is wrapped as success. Exceptions are not caught.
- `Boto::Operation::Result` (`success?`, `failure?`, `value`, `failure`, `value!`, pattern matching), `Boto::Operation::Failure` (`code`, `message`, `details`) and `Boto::Operation::FailedError`.
- An endpoint can return a `Result`: success goes through `returns` and `status`; failure answers problem+json with the status of its code (`not_found` 404, `conflict` 409, `unauthorized` 401, `forbidden` 403, anything else 422) and a `code` member. `details` never reach the response.

### Changed

- `boto generate operation` writes a subclass of `Boto::Operation`.

## [0.14.0] - 2026-11-27

### Fixed

- An endpoint that raises `NotImplementedError` (a `ScriptError`) answers `500` problem JSON instead of escaping the error handling.

### Added

- `boto generate <schema|model|endpoint|operation> <project> <name>` (alias `boto g`) writes the file in the right folder, under the project namespace, with its test in `test/`. Fields are `name:type` (`string`, `integer`, `float`, `boolean`, `date`, `time`, `[type]`, or a schema of the project), with `?` for optional. Generated tests fail with `flunk` until they are written. `--skip-tests` skips the test, `--force` overwrites, and a name that would collide with another constant of the project is refused.
- Botofile: `generators tests: false` turns generated tests off for the solution, and `project ..., generators: { tests: true }` overrides it per project.

## [0.13.0] - 2026-11-26

### Added

- `app.use :openapi` takes `title:` (default: the project namespace) and `description:` (left out when not given) for the document's `info`.
- The `:swagger_ui` page shows the Swagger UI topbar (document URL and Explore) with a ruby drawn for Boto and the Boto name instead of the Swagger logo, and takes its title from the `:openapi` `title:`. `swagger-ui-standalone-preset.js` (swagger-ui-dist 5.36.0) is now vendored too.
- The `:swagger_ui` topbar ruby is the minimal Boto mark (two flat tones and four facet lines), the same as the README logo.
- The Boto name on the `:swagger_ui` topbar uses a display font that ships with the OS (Avenir Next, Segoe UI Variable Display, Montserrat...), with no font download.

### Fixed

- `:swagger_ui` asset URLs carry the gem version next to the Swagger UI version (`/docs/assets/5.36.0-0.13.0/`), so a new `boto.css` or `ruby.svg` reaches browsers that cached the old one as immutable.

## [0.12.0] - 2026-11-26

### Added

- `boto run` reloads code changes in development: the first request after a change in `endpoints/`, `schemas/`, `operations/`, `models/` or `config/` of any project rebuilds the solution in the same process (isolation check, `config/app.rb`, plugins and routes included). A failed reload answers `500` problem JSON with the error until the next change. A `Botofile` that adds, removes or retemplates a project, or a `Gemfile` change, prints a restart notice instead. `--no-reload` turns it off; outside development it is always off.

### Fixed

- `Boto::ProjectLoader#unload` removes the constants it eager-loaded (Zeitwerk reloading is enabled), so a failed boot no longer leaks them and a reboot loads the current code.

## [0.11.2] - 2026-11-26

Same code as 0.11.1, which reached RubyGems for every gem except `boto-rb-swaggerui`. This is the first published version of `boto-rb-swaggerui`.

### Fixed

- The release job drops the first RubyGems key before configuring the owner of a new gem; `configure-rubygems-credentials` refuses to overwrite it.

## [0.11.1] - 2026-11-26

Published for every gem except `boto-rb-swaggerui` (see 0.11.2). Same code as 0.11.0, which reached RubyGems only for `boto-rb`, `boto-rb-security` and `boto-rb-redis`: the first push of `boto-rb-swaggerui` failed, and `boto-rb-cli` 0.11.0 was never published.

### Fixed

- Releases publish a new gem through its pending trusted publisher on RubyGems, and skip versions already published, so a release that failed halfway can run again.

## [0.11.0] - 2026-11-26

Published only in part; see 0.11.1.

### Added

- `app.use :openapi` (core) serves the OpenAPI document in every environment: `path:` (default `/openapi.json`), `version:` (default `"0.0.0"`) and `auth:` (default `true`, so the project's `:auth` guards it; `auth: false` makes it public). The document is generated once at boot; an endpoint on the same `GET` path fails the boot. Without the plugin, `/openapi.json` still exists only in development.
- New gem `boto-rb-swaggerui`: `app.use :swagger_ui` (`path:`, default `/docs`) serves Swagger UI 5.36.0, vendored in the gem (no CDN, no inline script), for the `:openapi` document. The page follows the `:openapi` guard; the boot fails without `:openapi`, or when the document is guarded by an `:auth` strategy the browser cannot send by itself (anything but `:basic`).
- `app.use :name` finds a plugin from any gem: after `boto-rb-security`, it requires `boto/<name>`. `Boto::INFLECTIONS` keeps plugin names and Zeitwerk constants in sync.
- `:openapi` and `:swagger_ui` in `Boto::Plugin::ORDER`, between `:csrf` and `:auth`.

## [0.10.0] - 2026-11-26

### Changed

- **Breaking:** `webapi` and `microservice` projects live in `apps/`, next to `web` and `spa`; the `services/` folder is gone. A solution whose HTTP project is still in `services/<name>` fails at boot and in every CLI command with the command that fixes it. To migrate, run `git mv services/<name> apps/<name>` for each project.
- `boto new` no longer creates empty `apps/`, `libs/`, `services/` and `workers/` folders; `boto add` creates the folder a project needs.

### Added

- `Boto::Layout.check!(solution, root:)` and `Boto::LegacyLayoutError`.

## [0.9.1] - 2026-11-26

### Fixed

- `boto run` graceful shutdown no longer hangs on Ruby 3.4 or with keep-alive connections: the server tasks are stopped once the requests in flight are done, and a shutdown that starts before the listeners are bound closes them as they come up.

## [0.9.0] - 2026-11-26

Tagged but never published: its CI test job hung on Ruby 3.4 (fixed in 0.9.1).

### Added

- `app.use :health` (core): `GET /health/live` answers 200 while the process serves, and `GET /health/ready` answers 200 or 503 after running the project checks (`checks:`, with `timeout:`) and the checks plugins expose. It runs before every other plugin, so probes need no credentials and pass `:hosts`. Failures are logged and never exposed in the response, and readiness answers 503 once the app drains.
- Plugin hooks `attach(app)`, `drain` and `health_checks`, and `Boto::App#drain!` and `#plugins`.
- `Boto::Redis::RateLimitStore#healthy?` pings Redis, and the `:rate_limit` plugin exposes it as the `rate_limit_store` check.
- `boto run --shutdown-timeout N` (default 25) and `--drain-delay N` (default 0).

### Changed

- `boto run` shuts down gracefully: the first TERM or INT drains the apps (readiness answers 503), keeps serving for the drain delay, stops accepting connections and waits for the requests in flight up to the shutdown timeout, then stops the plugins. A second signal stops at once with exit status 1.
- New `webapi` projects use `app.use :health` instead of a generated `Health` endpoint and schema. Existing projects keep their `/health` endpoint.

### Fixed

- `boto test` says "1 project tested" instead of "1 projects tested".

## [0.8.0] - 2026-11-26

### Added

- `boto -v` (also `--version` and `version`) prints the boto and Ruby versions. `boto help <command>` and `-h`/`--help` after any command print that command's usage, summary and described options without running it. An unknown command suggests a close one (`chek` -> `check`).
- `Boto::Plugin#error_statuses` (empty by default) lets a plugin declare the statuses it can answer, and `Boto::App#plugins_for(endpoint)` lists the plugins that run on an endpoint.
- Plugin lifecycle: `Boto::Plugin#start` and `#stop` (no-ops by default). `Boto::App#start` starts every plugin of the app in the fixed order, including the `:auth` instances built by `authenticate`; a failing start stops the plugins already started and raises `Boto::App::BootError`. `Boto::App#stop` stops them in reverse order and logs failures. Both are idempotent.
- `Boto::Redis::RateLimitStore#close` shuts down the pool built from `url:` (an injected `client:` stays open), and the `:rate_limit` plugin closes its store on stop.
- `Boto::RequestBody.read(env, limit:)` returns the raw request body under the same size limit as JSON parsing (1 MB by default) and raises `Boto::Error::PayloadTooLarge` (413) above it.

### Changed

- The general help (`boto`, `boto -h`, `boto help`) shows the version, the commands in workflow order with aligned columns, the global options and where to find command help. Usage lines start with `Usage:`.
- The OpenAPI document lists every error the framework can answer for an operation: 400 and 413 when the core reads the body, 401 for `:auth` plus 413 for `:signature`, 429 for `:rate_limit` and 503 for a Redis store with `on_error: :deny`. Codes declared with `errors` are not repeated.
- Invalid type constraints fail when the schema is declared: `min` greater than `max`, NaN or infinite bounds, negative or fractional length bounds, repeated `enum` values and `enum` values that break `min`, `max` or `pattern`.
- `Boto::Boot#load` rolls back the loaders it created when `setup` or `eager_load` fails, so the same `Boot` can load again. `Boto::Boot#shutdown` tries every loader, logs each failure to `warn_output` and always clears its state.
- `Boto::Boot#app` returns a started app, and `Boto::Boot#shutdown` stops the apps it built before unloading the project code. Code that builds `Boto::App.new` directly calls `start` and `stop` itself.

### Fixed

- Auth strategies keep deep frozen copies of their settings (keys, credentials, tokens, algorithms, secrets, header and prefix). Changing the caller's objects after boot no longer changes authentication, and `:jwt` no longer freezes the caller's `algorithms` array.
- The `:signature` auth strategy no longer reads an unbounded body: it reads through `Boto::RequestBody.read` and answers 413 above the limit. An input without `rewind` is replaced with the body it read, so the endpoint can still read it.
- The Botofile rejects two projects whose names map to the same Ruby namespace (`foo_bar` and `foo__bar` both give `FooBar`), which would make them share one module and break isolation.
- A schema whose compile failed is no longer reported as compiled: the next `compile!` retries and raises the same error, instead of `serialize` recursing until `SystemStackError`. Field names that shadow public `Object` methods (`object_id`, `send`...), `initialize` or the generated `__boto` methods are rejected. Ruby keywords such as `end` stay valid field names.

## [0.7.3] - 2026-11-26

### Changed

- The CI publishes to RubyGems only after every test job passes, in parallel with the benchmark, which now compares a version tag with the previous one. No code changes from 0.7.2.

## [0.7.2] - 2026-11-26

### Changed

- Releases are published to RubyGems by the `Release` workflow when a `v*` tag is pushed, using trusted publishing. No code changes from 0.7.1.

## [0.7.1] - 2026-11-26

### Fixed

- `boto new` adds Minitest to the generated Gemfile. Without it, `boto test` failed in a new solution with `cannot load such file -- minitest/autorun`, because Minitest is a bundled gem and Bundler only loads gems the Gemfile lists. Existing solutions can add `gem "minitest", "~> 6.0"` to a `:test` group.

## [0.7.0] - 2026-11-26

First release published on RubyGems.

### Added

- Each gem ships the MIT license and links to the source code and changelog.

### Changed

- Gems are published under the `boto-rb` prefix, because the name `boto` is already taken on RubyGems: `boto-rb` (core), `boto-rb-cli`, `boto-rb-security` and `boto-rb-redis`. Require paths (`require "boto"`, `"boto/security"`, `"boto/redis"`), the `Boto` module and the `boto` executable stay the same. Solutions generated by `boto new` declare each gem with its `require:`; update existing Gemfiles to match.
- The isolation check (`boto check` and boot) also reports constants declared at the top level of a project file outside the project's namespace, such as `TOKENS = ...` or `class Helpers` in `config/app.rb`. In dev every project shares one process, so these constants would leak into `Object` and clash between projects. Files under `test/` are not checked for this rule, since each project runs its tests in its own process.

## [0.6.0] - 2026-11-26

### Added

- Project isolation check: a project may only use the namespaces of the projects it references directly. `Boto::Boot` checks each project before loading it and raises `Boto::IsolationError` listing file, line, constant and the `boto ref` command that fixes it. `BOTO_SKIP_ISOLATION=1` skips the boot check with a warning.
- `boto check [project]` reports isolation violations and exits 1 when any is found.

### Changed

- `Boto::Redis::RateLimitStore` uses a pool of 20 connections by default (was 5; connections open on demand) and reuses the fixed part of the counter key, cutting two allocations per request.

## [0.5.0] - 2026-11-26

### Added

- New gem `boto-redis` with `Boto::Redis::RateLimitStore`: a rate limit store shared by every process and instance through Redis, counting with one atomic Lua script per request. It uses a connection pool, a 100 ms timeout, `on_error: :allow` (default, fail-open with one log line per window) or `:deny` (503), and never logs the Redis URL. Load it with `require "boto/redis"` in `config/app.rb`.
- `Boto::Error::ServiceUnavailable` (503), and the rate limit plugin answers errors raised by its store.

### Fixed

- `boto run` no longer serves GET responses from Falcon's built-in HTTP cache, which skipped the app (and so auth and rate limits) on repeated requests.

### Changed

- The rate limit memory store keeps at most `max_keys` keys per window (100,000 by default, configurable with `app.use :rate_limit, max_keys:`) and evicts the oldest keys first, so memory stays bounded under a flood of distinct clients.

## [0.4.0] - 2026-11-26

### Added

- `Boto.configure` in each project's `config/app.rb`, with `app.use :plugin, options`. Plugins are global (run before routing) or per endpoint (compiled per route at boot), in a fixed order: hosts, cors, auth, rate_limit.
- New gem `boto-security` with the `:hosts`, `:cors`, `:auth` and `:rate_limit` plugins. Auth strategies: `basic`, `bearer`, `api_key`, `jwt` (algorithm allowlist, never `none`) and `signature` (HMAC of the raw body with optional timestamp tolerance).
- Endpoint DSL `skip` and `authenticate`, and the `principal` helper.
- 401, 403 and 429 problem responses with `WWW-Authenticate`, `Retry-After` and `RateLimit-*` headers.
- OpenAPI `securitySchemes`, per-operation `security` and 401 responses.
- The `webapi` template enables cors, bearer auth and rate limiting, with a public health endpoint and a development token.
- Boto-only `db_auth` benchmark scenario.

### Changed

- `boto openapi` boots the app in development, so it does not need production secrets.

## [0.3.0] - 2026-11-26

### Added

- HTTP QUERY verb: `query "/path"` declares a safe, idempotent endpoint that reads its input from the body, usually with `body Schema`.
- OpenAPI documents use version 3.2.0 and its `query` operation when the app has QUERY endpoints; other apps keep 3.1.0.

## [0.2.0] - 2026-11-26

### Added

- `Boto::Schema`: declare fields once to validate input into frozen instances and to serialize output through an allowlist of fields. Nested schemas, lists and self-referencing schemas are supported.
- Shared types for params and schema fields: `Date`, `Time` (ISO 8601 with time zone) and lists such as `[Integer]`, besides String, Integer, Float and `Boto::Boolean`, with `min`, `max`, `enum` and anchored `pattern` constraints.
- Endpoint DSL `body`, `returns` (schema or `[schema]`), `summary` and `errors`. Validation errors report the full field path, such as `address.zip` and `tags[2]`.
- `Boto::OpenAPI.generate` builds OpenAPI 3.1 documents; `GET /openapi.json` is served in development only, and `boto openapi <project> [-o FILE]` prints or writes the document.
- Projects load `schemas/`, and the `webapi` template returns a `HealthSchema`.
- Boto-only `db_schema` benchmark scenario that measures the cost of `returns`.

### Changed

- Fewer allocations per request: 76 instead of 88 in the database benchmark scenario and 9 instead of 12 in hello world, with no change to the public API.
- Params are built on the shared types, and the internal `Boto::Params::COERCERS` constant was removed.

## [0.1.0] - 2026-11-26

### Added


- Monorepo with the boto and boto-cli gems.
- Botofile DSL (`solution`, `project`) with validation of names, templates and references, and cycle detection with the full path.
- `Boto::Endpoint`: one endpoint per class with `get`/`post`/`put`/`patch`/`delete`, typed `param` (String, Integer, Float, `Boto::Boolean`), `status` and `not_found`/`bad_request`/`unprocessable` helpers.
- `Boto::App`: Rack 3 app with endpoint discovery under the project namespace, radix router, JSON bodies up to 1 MB and RFC 9457 problem+json errors (400, 404, 405, 413, 422, 500).
- `Boto::Boot`: loads each project with its own Zeitwerk loader, referenced projects first.
- CLI commands `boto new`, `add` (webapi and library skeletons), `ref`, `graph`, `test` (with `--affected`) and `run` (one Falcon reactor, one port per service).
- Benchmarks against Roda and Sinatra, and CI on Ruby 3.4, 4.0 and head with YJIT on and off.
