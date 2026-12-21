# taskboard

This is a solution written using the Boto framework (Boto 3.1.0, Ruby 4.0.10).
A solution holds several Ruby projects (APIs, workers, shared libraries) in one
repository, with explicit references between them. In development the whole
solution runs in one process; in production each service runs on its own,
without code changes.

## Solution guidelines

- The `Botofile` at the root declares every project, its template and its `refs`. It is the source of truth for the dependency graph
- Run commands through `boto` (or `bin/boto`) from any folder of the solution, with no `bundle exec`. The project is the one of the folder you are in: `cd apps/pedidos && boto test`. `bin/setup` prepares a fresh clone, `bin/console` opens IRB with the code loaded
- Projects live in `apps/` (HTTP: `webapi`, `gateway`...), `libs/` (`library`) and `workers/`
- Every project has its **own namespace**, derived from its name: `apps/catalogo` is `Catalogo::`
- A project may **only** use the namespaces of the projects in its `refs`. Using any other one is an error caught by `boto check`
- **Never** edit a project's `Gemfile` or gemspec to share code between projects, and **never** `require` another project's files by path. **Always** add a reference instead:

      boto ref pedidos catalogo

- The default database is sqlite (`database` in the `Botofile`)
- Each project declares the gems it uses in its own `Gemfile` (`apps/<project>/Gemfile`). Boto gems go there **without** a version (`gem "boto-rb-security"`); the solution's version applies. After changing it, run `boto bundle`
- **Never** edit `Gemfile.projects`: `boto bundle` writes it. The root `Gemfile` holds only what the whole solution uses (the framework, tools, the `test` group); a gem never goes both there and in a project
- Every gem has one version for the whole solution (one `Gemfile.lock`). If `boto bundle` reports conflicting versions, align the requirement in every project instead of forcing one

## Ruby guidelines

- **Always** start every `.rb` file with `# frozen_string_literal: true`
- Code is loaded by Zeitwerk: **one constant per file**, and the path **must** match the constant. `apps/catalogo/src/endpoints/products/show.rb` defines `Catalogo::Products::Show`
- **Never** `require` or `require_relative` files of the project itself; Zeitwerk loads them. `require` is only for gems
- File, folder, class, method and variable names are **always** snake_case/CamelCase English
- **Never** call `send`, `public_send`, `constantize`-like lookups or `instance_variable_get` with user input
- Prefer guard clauses over nested `if`, and small methods that do one thing

## Boto CLI guidelines

- **Always** prefer the generators over writing files by hand: they pick the right folder, namespace and test file

      boto add webapi <name> [--refs a,b]
      boto g endpoint <project> products/show
      boto g model <project> product 'name:string{120}' 'price:decimal{10,2}' category:references
      boto g schema|operation|repository|migration <project> <name>

- **Always** quote fields that use `{...}` (`'price:decimal{10,2}'`); the shell expands the braces otherwise
- `boto g endpoint` deduces verb, route and schemas from `index`, `show`, `create`, `update`, `destroy` and `search` (`products/show` is `GET /products/:id`)
- Run `boto help <command>` to read the options of a command before guessing them
- `boto test [project | --affected]` runs Minitest per project; `boto check` checks isolation, `Gemfile.projects` and plugin gems; `boto run [project]` starts the solution; `boto db migrate|rollback|status [project]` manages migrations; `boto openapi <project> [--api vN]` prints the OpenAPI document
- Each HTTP project has a `Dockerfile`, built from the solution root (`docker build -f apps/<project>/Dockerfile .`). It runs `boto deploy prepare` and `boto deploy`; **never** copy `.env*` files or secrets into an image

## Boto endpoint guidelines

- There is **one endpoint per class**, inheriting from `Boto::Endpoint`, in `src/endpoints/`. Routes are discovered automatically: **there is no routes file**, never create one
- Each endpoint declares its verb and route, typed params, `body` and `returns` schemas, and keeps the logic in `call`, with params as keyword args:

      class Catalogo::Products::Show < Boto::Endpoint
        get "/products/:id"
        param :id, Integer
        returns Catalogo::ProductSchema

        def call(id:)
          Catalogo::ProductRepository.find(id) or not_found
        end
      end

- Only declared params reach `call`, already coerced. **Never** read `request.params` to get around a missing `param` declaration
- Errors leave as JSON problems through the framework. **Never** build an error response by hand

  **Never do this (invalid)**:

      def call(id:)
        product = Catalogo::ProductRepository.find(id)
        return [404, {}, ['{"error":"not found"}']] unless product
        product
      end

  Instead **always** raise through the helpers (`not_found`, `bad_request`, `unprocessable(errors)`):

      def call(id:)
        Catalogo::ProductRepository.find(id) or not_found
      end

- Verbs are `get`, `post`, `put`, `patch`, `delete` and `query` (HTTP QUERY: safe like GET, with the search in the `body`). `HEAD` answers from `get` automatically
- **Keep endpoints thin**: parsing in schemas, business rules in operations, persistence in repositories
- Code is async by default: plain sequential Ruby does not block other requests while it waits on IO. **Never** add threads, `Async` blocks or a thread pool to an endpoint. To run IO side by side, use `concurrently` (results in block order, first error raised):

      user, orders = concurrently(-> { Catalogo::UserRepository.find!(id) }, -> { Catalogo::OrderRepository.where(user_id: id) })

- **Never** block the reactor: no long CPU loops inside a request and no blocking database drivers (the databases are SQLite and PostgreSQL through `boto-rb-data`). `concurrently` cannot run inside a repository `transaction`

### API versions

- An endpoint in `src/endpoints/v2/` answers at `/v2/...`. The declared route **never** repeats the version: inside `src/endpoints/v2/`, `get "/v2/products"` is a boot error. **Always** declare `get "/products"`
- Every `src/endpoints/vN/` folder is an active version without any declaration. Use `app.api_version :v1, deprecated: true, sunset: "2027-06-30"` in `config/app.rb` only to mark an old version
- Schemas of a version may live in `src/schemas/v2/` (`Catalogo::V2::ProductSchema`)

### File uploads

- A `Boto::FormFile` field in the `body` schema makes the endpoint accept `multipart/form-data`. **Always** declare `types:` (MIME types or `image/*`) and a `max:` in bytes
- The type is checked from the file's bytes. **Never** trust `filename` or the client's content type to decide what a file is
- The tempfile is deleted after the request: to keep the file, store it with `storage.put(body.image)` (see Storage below)
- Files are only allowed in top-level fields of the body schema

### Storage

- Files are stored in the named services of `config/storage.yml` (`Disk`, `Memory`, `S3`, `R2`, `Mirror`), and `app.storage :name` in `config/app.rb` (or `config/environments/<env>/app.rb`) picks the default. In an endpoint or operation, `storage.put(body.image)` returns a `Boto::Attachment`: store it in a model field (`field :image, Boto::Attachment, required: false`) and never build the key or the path yourself

## Boto configuration guidelines

- Plugins (auth, cors, rate_limit, openapi, swagger_ui...) are **always** turned on in the project's `config/plugins.rb` with `Boto::Plugin.configure` and `plugin.use`, in the order they run (the order of the lines), and `config/environments/<env>/plugins.rb` changes their options or removes them per environment. **Never** configure a plugin inside an endpoint
- An endpoint may only opt out of a plugin with `skip :auth` or ask for a strategy with `authenticate`
- Project code that wraps requests (request id, timing, audit) is a `Boto::Middleware` subclass in the project's `src/middlewares/` folder, named `<Project>::Middlewares::<Name>` (e.g. `Pedidos::Middlewares::RequestId`), turned on with `app.middleware [A, B]` (runs in array order, before routing) or with `middleware A, **options` in one endpoint (after `:auth`). Its `call(env)` returns `call_next(env)` or a `[status, headers, body]` triple; **never** keep request state in instance variables
- Read settings with `app.env.fetch("NAME")`. Variables come from the project's `.env*` files or the process; `PORT` always exists
- **Never** commit `.env*` files (except `.env.example`), `*.key` files or decrypted credentials, and **never** hardcode secrets

## Boto model guidelines

- Models are `Boto::Model` classes in `src/models/`: typed, strict and immutable. `id`, `created_at` and `updated_at` are implicit; **never** declare them

      class Catalogo::Product < Boto::Model
        field :name, String, max: 120
        field :price, BigDecimal, min: 0, precision: 10, scale: 2
        belongs_to :category
      end

- Models validate **without coercion**: `price: "12.5"` raises `Boto::Model::Invalid`. Schemas coerce input at the edge; models validate again. **Always** keep both layers, never remove a validation to make a call pass
- Relationships are **only** `belongs_to` and `has_many`, declared **by name** (`belongs_to :category`), in the model
- Reading a relationship that was not loaded raises `Boto::Model::NotLoadedError`. **Always** load it with `includes:` in the repository call

  **Never do this (invalid)**:

      product = Catalogo::ProductRepository.find(id)
      product.category.name # raises Boto::Model::NotLoadedError

  Instead **always** do this:

      product = Catalogo::ProductRepository.find(id, includes: :category)
      product.category.name

## Boto repository and migration guidelines

- Database access goes **only** through `Boto::Repository` classes in `src/repositories/` (`entity` and `table`). **Never** query the database from endpoints or operations directly
- Repositories offer `find`, `find!`, `find_by`, `all`, `where`, `count`, `exists?`, `create`, `update`, `delete`, `delete_where` and `transaction`; reads take `order:`, `limit:`, `offset:` and `includes:`
- Write repository methods without `self.` (`def search(term)`), called through the class (`Catalogo::ProductRepository.search(term)`); inside them, `query` is a chained builder: `query.where(category_id: id).where(query[:name].contains(term)).order(query[:name].asc).limit(20).all`. It takes no block and there is no Sequel
- In an operation, endpoint or middleware, declare `repository :product_repository` (or `repositories :product_repository, :category_repository`) and call `product_repository.find(id)`
- The schema changes **only** through migrations in `db/migrations/`, written with `Boto::Migration.define` and generated by `boto g migration` or `boto g model`
- **Never** edit or delete a migration that has already run; write a new one
- The database of each environment lives in the project's `config/database.yml` (ERB with the project env). Having that file turns the `:database` plugin on; **never** add `plugin.use :database` by hand

## Operation guidelines

- Business rules live in `Boto::Operation` subclasses in `src/operations/`. Call them with `.call(input)`; they **always** return a `Result`
- Return `success(value)` or `failure(:code, "message")`, and check with `result.success?` / `result.failure?`. **Never** raise for an expected business failure
- Operations do no HTTP work: they never read the request and never build responses

## Test guidelines

- Tests use Minitest and live in each project's `test/`, mirroring its `src/` folders without the `src` (`src/endpoints/products/show.rb` -> `test/endpoints/products/show_test.rb`)
- Generated tests start with `flunk`. **Always** replace it with real assertions; **never** delete the test or leave the `flunk`
- Test operations, models and repositories without HTTP; test endpoints through the request helper the generated test already uses, without starting a server
- **Never** use the network or `sleep` in tests, and never depend on test order
- Run `boto test <project>` while working, and `boto test` before finishing

## Project guidelines

- When you are done with all changes, run `boto test` and `boto check`, and fix every failure
- After adding or changing endpoints or schemas, check the contract with `boto openapi <project>`
- Before adding a gem to a project, check whether Boto or a `boto-rb-*` gem already covers it (`boto-rb-security` for auth, cors, rate_limit and hosts; `boto-rb-data` for the database)
