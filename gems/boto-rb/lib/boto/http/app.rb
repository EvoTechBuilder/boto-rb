# frozen_string_literal: true

require "json"
require "rack/utils"

module Boto
  # Rack app for one project. Discovers the endpoints under a namespace at boot and
  # dispatches each request through a router compiled once.
  class App
    class BootError < StandardError; end

    Entry = Data.define(
      :endpoint, :status, :needs_input, :needs_query, :body_schema, :return_schema, :returns_list, :handler,
      :deprecation, :form_files, :route, :guard
    )

    # check! runs before every call: the limiter first, so a call that authorize denies still counts,
    # then the authorize block with the keywords it declared.
    Guard = Data.define(:limiter, :key_reader, :block, :keys) do
      def check!(env, args)
        limiter.check!(key_reader.call(args)) if limiter
        authorize!(env, args) if block
      end

      private

      def authorize!(env, args)
        principal = env[Endpoint::PRINCIPAL_KEY]
        raise Boto::Error::Unauthorized.new unless principal
        raise Boto::Error::Forbidden.new unless block.call(principal, **keyword_args(args))
      end

      def keyword_args(args)
        keys == Endpoint::ALL_KEYWORDS ? args : args.slice(*keys)
      end
    end

    JSON_HEADERS_TYPE = "application/json"
    NO_CONTENT = 204
    INTERNAL_ERROR = 500
    UNPROCESSABLE = 422
    FAILURE_STATUSES = {
      invalid: 422,
      unprocessable: 422,
      unauthorized: 401,
      forbidden: 403,
      not_found: 404,
      conflict: 409
    }.freeze
    EMPTY = {}.freeze
    NO_INPUT = [EMPTY, EMPTY].freeze
    HEAD = "HEAD"
    ROOT_PATH = "/"
    DEVELOPMENT = "development"
    BODY_PARAM = "body"
    GET = "GET"
    OPENAPI_PATH = "/openapi.json"
    OPENAPI_VERSION = "development"
    NO_DOCUMENTS = [].freeze
    NO_MIDDLEWARES = [].freeze
    PATH_PARAMS_KEY = "boto.path_params"
    ROUTE_KEY = "boto.route"
    GLOBAL_SCOPE = :global
    AUTH_PLUGIN = :auth
    RATE_LIMIT_PLUGIN = :rate_limit
    AUTHORIZE_AUTH_MESSAGE = "authorize needs the :auth plugin"
    OPENAPI_PLUGIN = :openapi
    NO_VERSION_NAMES = "none"
    VERSION_LIST_SEPARATOR = ", "
    VERSION_MISSING_MESSAGE = "api_version :%<name>s has no endpoints (found: %<found>s)"
    VERSION_PREFIX_MESSAGE = "route %<path>s already starts with %<prefix>s; the folder adds it, declare %<rest>s"

    attr_reader :endpoints, :title, :services, :frontends, :port, :env

    # middlewares: the [klass, options] of the project middlewares, run after the global plugins.
    # services: the apps of the referenced HTTP projects, by project name, when this app is a gateway.
    # frontends: the base URL of the referenced frontends running under `boto run`, by project name.
    # port: the port the project runs on under `boto run`, nil otherwise. env: the project's Boto::Env.
    # api_versions: the options of each `app.api_version` declaration, by version name.
    # upload_max_size: the largest multipart body accepted. file_types: the TypeRegistry that resolves file types.
    # fallback: a Rack app that answers the paths no route claims (a spa's static files); nil keeps the 404.
    def initialize(namespace:, plugins: [], middlewares: NO_MIDDLEWARES,
                   env_name: ENV.fetch("BOTO_ENV", "production"), error_output: $stderr,
                   services: EMPTY, frontends: EMPTY, port: nil, env: nil, api_versions: EMPTY,
                   upload_max_size: Configuration::DEFAULT_UPLOAD_MAX_SIZE, file_types: FormFile::TypeRegistry::DEFAULT,
                   fallback: nil)
      @env_name = env_name
      @fallback = fallback
      @port = port
      @env = env
      @error_output = error_output
      @upload_max_size = upload_max_size
      @file_types = file_types
      @services = services.dup.freeze
      @frontends = frontends.dup.freeze
      @title = namespace.name.freeze
      @on_error = method(:error_response)
      @global_plugins, @endpoint_plugins = plugins.partition { |plugin| plugin.class.scope == GLOBAL_SCOPE }
      @plugin_wrapper = plugins.find { |plugin| plugin.respond_to?(:wrap_plugin) }
      @auth_by_endpoint = {}
      @plugins_by_endpoint = {}
      @versions_by_endpoint = {}
      @routes = {}
      @router = Router.new
      found = discover(namespace)
      @versions = build_versions(found, namespace, api_versions)
      @endpoints = found.each { |endpoint| register(endpoint, namespace) }.freeze
      @router.compile
      @handler = build_handler(middlewares)
      @openapi = build_openapi
    end

    def call(env)
      response = handle(env)
      env["REQUEST_METHOD"] == HEAD ? [response[0], response[1], []] : response
    end

    # The route the endpoint answers to: its declared route, with /vN in front when it lives in a version folder.
    def route_for(endpoint)
      @routes.fetch(endpoint)
    end

    # Every version found in the endpoint folders, from the lowest number to the highest.
    def api_versions
      @versions.values
    end

    # The API version the endpoint lives in, or nil when it is unversioned.
    def api_version_for(endpoint)
      @versions_by_endpoint[endpoint]
    end

    # The OpenAPI documents served in development (name, path, deprecated), newest version first.
    def documents
      @openapi ? @openapi.listing : NO_DOCUMENTS
    end

    # The instance of :auth that guards the endpoint, or nil when the endpoint is not authenticated.
    def auth_for(endpoint)
      @auth_by_endpoint[endpoint]
    end

    # The global plugins plus the endpoint plugins that run on the endpoint (not skipped, including its own :auth).
    def plugins_for(endpoint)
      @global_plugins + @plugins_by_endpoint.fetch(endpoint, [])
    end

    # Every plugin the app runs at boot and shutdown: the declared ones plus the :auth instances of endpoints.
    def plugins
      declared = @global_plugins + @endpoint_plugins
      declared + extra_auth_plugins(declared)
    end

    # Idempotent. A plugin that fails to start stops the ones already started, then the boot fails.
    def start
      return if @started_plugins

      @started_plugins = []
      lifecycle = plugins
      lifecycle.each { |plugin| plugin.attach(self) }
      lifecycle.each { |plugin| start_plugin(plugin) }
    end

    # Idempotent. Tells every plugin the app is draining (shutdown in progress); requests are not touched.
    def drain!
      return if @draining

      @draining = true
      plugins.each(&:drain)
    end

    # Idempotent. Stops the started plugins in reverse order; a failing stop is logged, not raised.
    def stop
      return unless @started_plugins

      @started_plugins.reverse_each { |plugin| stop_plugin(plugin) }
      @started_plugins = nil
    end

    # [key, resolved patterns, list?] per file field, or nil when the endpoint takes no files.
    # A bad type name raises at boot (register names the endpoint); the OpenAPI document reads it too.
    def form_files_for(endpoint)
      schema = endpoint.body_schema
      return nil unless schema&.form_file?

      schema.form_file_fields.map { |key, types, list| [key, @file_types.resolve(types), list] }.freeze
    end

    private

    def start_plugin(plugin)
      plugin.start
      @started_plugins << plugin
    rescue StandardError => e
      stop
      raise BootError, "plugin :#{plugin.class.plugin_name} failed to start: #{e.class}: #{e.message}"
    end

    def stop_plugin(plugin)
      plugin.stop
    rescue StandardError => e
      log_error(e)
    end

    # The :auth instances built by `authenticate` are not in the plugin lists, so they are started here.
    def extra_auth_plugins(declared)
      @auth_by_endpoint.values.compact.uniq(&:object_id).reject do |auth|
        declared.any? { |plugin| plugin.equal?(auth) }
      end
    end

    def handle(env)
      @handler.call(env)
    rescue Boto::Error => e
      e.to_response
    # NotImplementedError is a ScriptError, so it is named here: an endpoint still to be written answers 500.
    rescue StandardError, NotImplementedError => e
      internal_error_response(ErrorBoundary.remember(env, e))
    end

    def discover(namespace)
      found = []
      collect(namespace, "#{namespace.name}::", Set[namespace], found)
      found.sort_by(&:name)
    end

    def collect(mod, prefix, visited, found)
      mod.constants(false).each do |const_name|
        value = mod.const_get(const_name, false)
        next unless inside_namespace?(value, prefix) && visited.add?(value)

        found << value if endpoint?(value)
        collect(value, prefix, visited, found)
      end
    end

    def inside_namespace?(value, prefix)
      value.is_a?(Module) && value.name&.start_with?(prefix)
    end

    def endpoint?(value)
      value < Boto::Endpoint && !value.route.nil?
    end

    def register(endpoint, namespace)
      check_path_params!(endpoint)
      endpoint.compile!
      check_skips!(endpoint)
      version = @versions[ApiVersion.of(endpoint, namespace)]
      route = route_for_version(endpoint, version)
      plugins = endpoint_plugins_for(endpoint)
      @versions_by_endpoint[endpoint] = version
      @routes[endpoint] = route
      @plugins_by_endpoint[endpoint] = plugins
      @auth_by_endpoint[endpoint] = plugins.find { |plugin| plugin.class.plugin_name == AUTH_PLUGIN }
      @router.add(*route, entry_for(endpoint, plugins, version&.deprecation_headers))
    rescue Router::DuplicateRouteError, ArgumentError => e
      raise BootError, "#{endpoint.name}: #{e.message}"
    end

    # The folder already names the version, so a declared route that repeats it would be served twice.
    def route_for_version(endpoint, version)
      return endpoint.route unless version

      verb, path = endpoint.route
      prefix = "/#{version.name}"
      check_no_prefix!(path, prefix)
      [verb, path == ROOT_PATH ? prefix : "#{prefix}#{path}"].freeze
    end

    def check_no_prefix!(path, prefix)
      return unless path == prefix || path.start_with?("#{prefix}/")

      rest = path.delete_prefix(prefix)
      raise ArgumentError, format(VERSION_PREFIX_MESSAGE, path: path, prefix: prefix, rest: rest.empty? ? ROOT_PATH : rest)
    end

    # Versions come from the endpoint folders; a declared version without any endpoint is a typo or a leftover.
    def build_versions(endpoints, namespace, declared)
      versions = endpoints.filter_map { |endpoint| ApiVersion.of(endpoint, namespace) }.uniq.map do |name|
        ApiVersion.build(name, **declared.fetch(name, EMPTY))
      end
      versions.sort_by!(&:number)
      check_declared!(declared, versions)
      versions.to_h { |version| [version.name, version] }.freeze
    end

    def check_declared!(declared, versions)
      missing = declared.keys - versions.map(&:name)
      return if missing.empty?

      found = versions.empty? ? NO_VERSION_NAMES : versions.map(&:name).join(VERSION_LIST_SEPARATOR)
      raise BootError, format(VERSION_MISSING_MESSAGE, name: missing.first, found: found)
    end

    def check_path_params!(endpoint)
      missing = endpoint.path_param_names - endpoint.params.names
      return if missing.empty?

      raise BootError, "#{endpoint.name}: path param :#{missing.first} is not declared"
    end

    def check_skips!(endpoint)
      endpoint.skipped_plugins.each { |name| check_skip!(endpoint, name) }
    end

    def check_skip!(endpoint, name)
      raise BootError, "#{endpoint.name}: cannot skip global plugin :#{name}" if plugin_named?(@global_plugins, name)
      return if plugin_named?(@endpoint_plugins, name)

      raise BootError, "#{endpoint.name}: skip :#{name} but plugin :#{name} is not enabled"
    end

    def plugin_named?(plugins, name)
      plugins.any? { |plugin| plugin.class.plugin_name == name }
    end

    def endpoint_plugins_for(endpoint)
      plugins = @endpoint_plugins.reject { |plugin| endpoint.skipped_plugins.include?(plugin.class.plugin_name) }
      return plugins unless endpoint.authentication

      with_endpoint_auth(plugins, endpoint_auth(endpoint))
    end

    # The endpoint's :auth takes the project's :auth slot; with no project :auth (or it is skipped), the first slot.
    def with_endpoint_auth(plugins, auth)
      index = plugins.index { |plugin| plugin.class.plugin_name == AUTH_PLUGIN } || 0
      plugins.reject { |plugin| plugin.class.plugin_name == AUTH_PLUGIN }.insert(index, auth)
    end

    def endpoint_auth(endpoint)
      strategy, options = endpoint.authentication
      Configuration.new(env_name: @env_name, env: @env).use(AUTH_PLUGIN, strategy: strategy, **options).plugin(AUTH_PLUGIN)
    end

    def entry_for(endpoint, plugins, deprecation)
      needs_query = needs_query?(endpoint)
      base = Entry.new(
        endpoint: endpoint, status: endpoint.default_status,
        needs_input: needs_query || !endpoint.body_schema.nil?, needs_query: needs_query,
        body_schema: endpoint.body_schema, return_schema: endpoint.return_schema,
        returns_list: endpoint.returns_list?, handler: nil, deprecation: deprecation,
        form_files: form_files_for(endpoint), route: route_for(endpoint).last.freeze,
        guard: guard_for(endpoint, plugins)
      )
      return base if plugins.empty? && endpoint.middlewares.empty?

      base.with(handler: endpoint_stack(endpoint, plugins, base))
    end

    # Built at boot; endpoints with neither rate_limit nor authorize get nil and pay one nil test per request.
    def guard_for(endpoint, plugins)
      return nil unless endpoint.authorization || endpoint.rate_limit_rule
      raise ArgumentError, AUTHORIZE_AUTH_MESSAGE if endpoint.authorization && !plugin_named?(plugins, AUTH_PLUGIN)

      Guard.new(
        limiter: rate_limiter_for(endpoint), key_reader: key_reader_for(endpoint),
        block: endpoint.authorization, keys: endpoint.authorization_keys
      )
    end

    def rate_limiter_for(endpoint)
      rule = endpoint.rate_limit_rule
      return nil unless rule

      rate_limit_plugin(rule).endpoint_limiter(limit: rule.limit, period: rule.period, scope: endpoint.name)
    end

    # The project's :rate_limit shares its store; without one, the endpoint gets a plugin with a store of its own.
    def rate_limit_plugin(rule)
      @endpoint_plugins.find { |plugin| plugin.class.plugin_name == RATE_LIMIT_PLUGIN } || standalone_rate_limit(rule)
    end

    def standalone_rate_limit(rule)
      Configuration.new(env_name: @env_name, env: @env)
                   .use(RATE_LIMIT_PLUGIN, limit: rule.limit, period: rule.period)
                   .plugin(RATE_LIMIT_PLUGIN)
    end

    # Resolved at boot, so a request only calls a lambda. A nil or empty key reaches the limiter as "", one shared counter.
    def key_reader_for(endpoint)
      rule = endpoint.rate_limit_rule
      return nil unless rule
      return rule.key if rule.key.respond_to?(:call)
      return ->(args) { args[rule.key] } if endpoint.params.names.include?(rule.key)

      reader = endpoint.body_schema.instance_method(rule.key)
      ->(args) { reader.bind_call(args[:body]) }
    end

    # Every layer answers the errors raised inside it, so the one outside always gets a Rack triple back.
    def build_handler(middlewares)
      inner = Boto::Middleware.chain(middlewares, method(:dispatch), on_error: @on_error)
      Boto::Plugin::Stack.build(@global_plugins, inner, on_error: @on_error, wrapper: @plugin_wrapper)
    end

    # The endpoint plugins wrap its middlewares, which wrap the endpoint run.
    def endpoint_stack(endpoint, plugins, entry)
      inner = Boto::Middleware.chain(endpoint.middlewares, endpoint_handler(entry), on_error: @on_error)
      Boto::Plugin::Stack.build(plugins, inner, on_error: @on_error, wrapper: @plugin_wrapper)
    end

    def endpoint_handler(entry)
      lambda do |env|
        run(entry, env[PATH_PARAMS_KEY], env)
      rescue StandardError, NotImplementedError => e
        error_response(ErrorBoundary.remember(env, e))
      end
    end

    # A Boto::Error answers with its own status; anything else is a logged 500.
    def error_response(error)
      return error.to_response if error.is_a?(Boto::Error)

      internal_error_response(error)
    end

    def needs_query?(endpoint)
      !(endpoint.params.names - endpoint.path_param_names).empty?
    end

    def dispatch(env)
      verb = env["REQUEST_METHOD"]
      path = request_path(env)
      match = @router.match(verb, path)
      return unmatched_response(verb, path, env) unless match

      respond(match, env)
    rescue Boto::Error => e
      e.to_response
    rescue StandardError => e
      internal_error_response(ErrorBoundary.remember(env, e))
    end

    def respond(match, env)
      entry = match.target
      return run_matched(entry, match, env) unless entry.deprecation

      deprecated_response(entry, match, env)
    end

    def run_matched(entry, match, env)
      env[ROUTE_KEY] = entry.route
      return run(entry, match.params, env) unless entry.handler

      env[PATH_PARAMS_KEY] = match.params
      entry.handler.call(env)
    end

    # Errors raised by the endpoint or its plugins are answered here too, so they carry the headers as well.
    def deprecated_response(entry, match, env)
      with_headers(run_matched(entry, match, env), entry.deprecation)
    rescue Boto::Error => e
      with_headers(e.to_response, entry.deprecation)
    end

    def with_headers(response, headers)
      [response[0], response[1].merge(headers), response[2]]
    end

    def build_openapi
      return nil unless @env_name == DEVELOPMENT
      return nil if plugin_named?(@global_plugins, OPENAPI_PLUGIN)

      Boto::OpenAPI::Documents.new(self, path: OPENAPI_PATH, title: title, version: OPENAPI_VERSION)
    rescue ArgumentError => e
      raise BootError, e.message
    end

    def openapi_entry(verb, path)
      return nil unless @openapi && (verb == GET || verb == HEAD)

      @openapi.find(path)
    end

    def openapi_response(entry, env)
      [200, { "content-type" => JSON_HEADERS_TYPE }, [entry.prefixed.json_for(env["SCRIPT_NAME"])]]
    end

    def request_path(env)
      path = env["PATH_INFO"].to_s
      path.empty? ? ROOT_PATH : path
    end

    # Runs only when no route matched, so a user endpoint on a document path wins and matched requests pay nothing.
    def unmatched_response(verb, path, env)
      entry = openapi_entry(verb, path)
      return openapi_response(entry, env) if entry

      allowed = @router.allowed_verbs(path)
      return not_found(env) if allowed.empty?

      Boto::Error::MethodNotAllowed.new(allowed).to_response
    end

    # Only a path no route claims reaches the fallback; a path with another verb is still 405.
    def not_found(env)
      return Boto::Error::NotFound.new.to_response unless @fallback

      @fallback.call(env)
    end

    def run(entry, path_params, env)
      return run_multipart(entry, path_params, env) if entry.form_files

      args = entry.body_schema ? body_args(entry, path_params, env) : plain_args(entry, path_params, env)
      entry.guard&.check!(env, args)
      success_response(entry, entry.endpoint.new(env).call(**args))
    end

    # The tempfiles outlive the endpoint call, so they are removed even when it raises.
    def run_multipart(entry, path_params, env)
      files, tempfiles = MultipartBody.parse(env, max_size: @upload_max_size, extra_types: @file_types.extra_types)
      args = body_args(entry, path_params, env, files)
      entry.guard&.check!(env, args)
      success_response(entry, entry.endpoint.new(env).call(**args))
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
    end

    def plain_args(entry, path_params, env)
      query, body = entry.needs_input ? read_input(env) : NO_INPUT
      entry.endpoint.params.call(path: path_params, query: query, body: body)
    end

    # The body is read once, through the schema; params only see the query, so they never touch the body.
    def body_args(entry, path_params, env, files = nil)
      query = entry.needs_query ? query_hash(env) : EMPTY
      args = entry.endpoint.params.call(path: path_params, query: query, body: EMPTY)
      args.merge(body: files ? form_body(entry, files) : json_body(entry, env))
    end

    def json_body(entry, env)
      coerce_body(entry.body_schema, Boto::RequestBody.parse(env))
    end

    def read_input(env)
      [query_hash(env), Boto::RequestBody.parse(env)]
    end

    def query_hash(env)
      Rack::Utils.parse_query(env["QUERY_STRING"].to_s)
    end

    def coerce_body(schema, input)
      schema.coerce(input)
    rescue Types::Invalid => e
      raise Boto::Error::Unprocessable.new(body_errors(e.errors))
    end

    def form_body(entry, files)
      body = coerce_body(entry.body_schema, files)
      errors = file_type_errors(entry.form_files, files)
      raise Boto::Error::Unprocessable.new(errors) if errors.any?

      body
    end

    def file_type_errors(form_files, files)
      form_files.flat_map do |key, patterns, list|
        named = list ? indexed_files(key, files[key]) : [[key, files[key]]]
        named.filter_map { |name, file| file_type_error(name, patterns, file) }
      end
    end

    def indexed_files(key, files)
      Array(files).each_with_index.map { |file, index| ["#{key}[#{index}]", file] }
    end

    def file_type_error(name, patterns, file)
      return if file.nil? || FormFile::Sniffer.match?(file.content_type, patterns)

      { param: name, message: "must be one of: #{patterns.join(", ")}" }
    end

    def body_errors(errors)
      errors.map { |error| { param: error_param(error[:path]), message: error[:message] } }
    end

    def error_param(path)
      path.empty? ? BODY_PARAM : path
    end

    def success_response(entry, result)
      return operation_response(entry, result) if result.is_a?(Boto::Operation::Result)
      return [NO_CONTENT, {}, []] if result.nil?

      payload = entry.return_schema ? serialize_result(entry, result) : result
      [entry.status, { "content-type" => JSON_HEADERS_TYPE }, [JSON.generate(payload)]]
    end

    def operation_response(entry, result)
      return failure_response(result.failure) unless result.success?

      success_response(entry, result.value)
    end

    # Details stay out of the response on purpose: they may hold internal data.
    def failure_response(failure)
      Boto::Problem.response(
        FAILURE_STATUSES.fetch(failure.code, UNPROCESSABLE),
        detail: failure.message,
        code: failure.code
      )
    end

    def serialize_result(entry, result)
      return entry.return_schema.serialize(result) unless entry.returns_list

      serialize_list(entry, result)
    end

    def serialize_list(entry, result)
      # Any collection with map (Array, ORM relation) is accepted; a Hash would iterate pairs.
      if result.is_a?(Hash) || !result.respond_to?(:map)
        raise Boto::Schema::OutputError, "#{entry.endpoint.name} must return a list"
      end

      result.map { |item| entry.return_schema.serialize(item) }
    end

    def internal_error_response(error)
      log_error(error)
      detail = "#{error.class}: #{error.message}" if @env_name == DEVELOPMENT
      Boto::Problem.response(INTERNAL_ERROR, detail: detail)
    end

    def log_error(error)
      @error_output.puts(["#{error.class}: #{error.message}", *error.backtrace])
    end
  end
end
