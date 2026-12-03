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
      :deprecation, :form_files, :route, :guard, :events
    )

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

    attr_reader :title, :services, :frontends, :port, :env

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
      @entry_builder = EntryBuilder.new(
        endpoint_plugins: @endpoint_plugins, env_name: env_name, env: env, file_types: file_types,
        plugin_wrapper: @plugin_wrapper, on_error: @on_error, runner: method(:run)
      )
      @router = Router.new
      @catalog = EndpointCatalog.new(
        namespace: namespace, api_versions: api_versions, global_plugins: @global_plugins,
        endpoint_plugins: @endpoint_plugins, env_name: env_name, env: env,
        router: @router, entry_builder: @entry_builder
      )
      @router.compile
      @handler = build_handler(middlewares)
      @openapi = build_openapi
      @lifecycle = PluginLifecycle.new(
        global_plugins: @global_plugins, endpoint_plugins: @endpoint_plugins,
        auth_by_endpoint: @catalog.auth_by_endpoint, log_error: method(:log_error)
      )
    end

    def endpoints
      @catalog.endpoints
    end

    def call(env)
      response = handle(env)
      env["REQUEST_METHOD"] == HEAD ? [response[0], response[1], []] : response
    end

    # The route the endpoint answers to: its declared route, with /vN in front when it lives in a version folder.
    def route_for(endpoint)
      @catalog.routes.fetch(endpoint)
    end

    # Every version found in the endpoint folders, from the lowest number to the highest.
    def api_versions
      @catalog.versions.values
    end

    # The API version the endpoint lives in, or nil when it is unversioned.
    def api_version_for(endpoint)
      @catalog.versions_by_endpoint[endpoint]
    end

    # The OpenAPI documents served in development (name, path, deprecated), newest version first.
    def documents
      @openapi ? @openapi.listing : NO_DOCUMENTS
    end

    # The instance of :auth that guards the endpoint, or nil when the endpoint is not authenticated.
    def auth_for(endpoint)
      @catalog.auth_by_endpoint[endpoint]
    end

    # The global plugins plus the endpoint plugins that run on the endpoint (not skipped, including its own :auth).
    def plugins_for(endpoint)
      @global_plugins + @catalog.plugins_by_endpoint.fetch(endpoint, [])
    end

    # Every plugin the app runs at boot and shutdown: the declared ones plus the :auth instances of endpoints.
    def plugins
      @lifecycle.plugins
    end

    def start
      @lifecycle.start(self)
    end

    def drain!
      @lifecycle.drain!
    end

    def stop
      @lifecycle.stop
    end

    # [key, resolved patterns, list?] per file field, or nil when the endpoint takes no files.
    # A bad type name raises at boot (register names the endpoint); the OpenAPI document reads it too.
    def form_files_for(endpoint)
      @entry_builder.form_files_for(endpoint)
    end

    private

    def plugin_named?(plugins, name)
      plugins.any? { |plugin| plugin.class.plugin_name == name }
    end

    def handle(env)
      @handler.call(env)
    rescue Boto::Error => e
      e.to_response
    # NotImplementedError is a ScriptError, so it is named here: an endpoint still to be written answers 500.
    rescue StandardError, NotImplementedError => e
      internal_error_response(ErrorBoundary.remember(env, e))
    end

    # Every layer answers the errors raised inside it, so the one outside always gets a Rack triple back.
    def build_handler(middlewares)
      inner = Boto::Middleware.chain(middlewares, method(:dispatch), on_error: @on_error)
      Boto::Plugin::Stack.build(@global_plugins, inner, on_error: @on_error, wrapper: @plugin_wrapper)
    end

    def build_openapi
      return nil unless @env_name == DEVELOPMENT
      return nil if plugin_named?(@global_plugins, OPENAPI_PLUGIN)

      Boto::OpenAPI::Documents.new(self, path: OPENAPI_PATH, title: title, version: OPENAPI_VERSION)
    rescue ArgumentError => e
      raise BootError, e.message
    end

    # A Boto::Error answers with its own status; anything else is a logged 500.
    def error_response(error)
      return error.to_response if error.is_a?(Boto::Error)

      internal_error_response(error)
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

      args = if entry.body_schema
               RequestInput.body_args(entry, path_params, env)
             else
               RequestInput.plain_args(entry, path_params, env)
             end
      entry.guard&.check!(env, args)
      ResponseBuilder.success_response(entry, entry.endpoint.new(env).call(**args))
    end

    # The tempfiles outlive the endpoint call, so they are removed even when it raises.
    def run_multipart(entry, path_params, env)
      files, tempfiles = MultipartBody.parse(env, max_size: @upload_max_size, extra_types: @file_types.extra_types)
      args = RequestInput.body_args(entry, path_params, env, files)
      entry.guard&.check!(env, args)
      ResponseBuilder.success_response(entry, entry.endpoint.new(env).call(**args))
    ensure
      MultipartBody.cleanup(tempfiles) if tempfiles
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
