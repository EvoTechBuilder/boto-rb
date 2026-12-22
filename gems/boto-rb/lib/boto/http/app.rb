# frozen_string_literal: true

require "forwardable"
require "json"
require "rack/utils"

module Boto
  # Rack app for one project. Discovers the endpoints under a namespace at boot and
  # dispatches each request through a router compiled once.
  class App
    extend Forwardable

    class BootError < StandardError; end

    Entry = Data.define(
      :endpoint, :status, :needs_input, :needs_query, :body_schema, :return_schema, :returns_list, :handler,
      :deprecation, :form_files, :route, :guard, :events, :view, :form_body, :socket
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
    NO_EXTENSIONS = [].freeze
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

    # client_ip: the Boto::ClientIp of the app, the :rate_limit's rule when it has its own, else the project's.
    attr_reader :title, :services, :frontends, :port, :env, :upload_max_size, :client_ip
    # Seconds between the comments that keep an idle SSE stream open; the server's IO timeout must be longer.
    attr_reader :stream_heartbeat

    def_delegator :@stream_response, :observer, :stream_observer
    def_delegator :@stream_response, :observer=, :stream_observer=

    # middlewares: the [klass, options] of the project middlewares, run after the global plugins.
    # services: the apps of the referenced HTTP projects, by project name, when this app is a gateway.
    # frontends: the base URL of the referenced frontends running under `boto run`, by project name.
    # port: the port the project runs on under `boto run`, nil otherwise. env: the project's Boto::Env.
    # api_versions: the options of each `app.api_version` declaration, by version name.
    # upload_max_size: the largest multipart body accepted. file_types: the TypeRegistry that resolves file types.
    # fallback: a Rack app that answers the paths no route claims (a spa's static files); nil keeps the 404.
    # client_ip_rule: the Boto::ClientIp of the project (app.trusted_proxies), unless the :rate_limit has its own.
    # streams: the SSE settings of the project (heartbeat, limits); the open streams are App#streams.
    # sockets: the WebSocket settings of the project (origins, message limits); see Configuration::Sockets.
    # extensions: objects that add routes at boot (see Builder); extension_options: their raw settings, by name.
    # project_layout: the ProjectLayout of the project, for the extensions' folders (nil without a project).
    # view_layers: the ViewLayer::Owner of the project and its refs, the project first (empty without a project).
    # credentials: the project's Boto::Credentials for the extensions (empty without a project).
    def initialize(namespace:, plugins: [], middlewares: NO_MIDDLEWARES,
                   env_name: ENV.fetch("BOTO_ENV", "production"), error_output: $stderr,
                   services: EMPTY, frontends: EMPTY, port: nil, env: nil, api_versions: EMPTY,
                   upload_max_size: Configuration::DEFAULT_UPLOAD_MAX_SIZE, file_types: FormFile::TypeRegistry::DEFAULT,
                   fallback: nil, streams: Configuration::Streams::DEFAULTS,
                   sockets: Configuration::Sockets::DEFAULTS,
                   client_ip_rule: ClientIp.new(trusted_proxies: ClientIp::PRIVATE_NETWORKS),
                   extensions: NO_EXTENSIONS, extension_options: EMPTY, project_layout: nil, view_layers: EMPTY,
                   credentials: Credentials.empty(project: nil))
      @env_name = env_name
      @port = port
      @env = env
      @error_output = error_output
      @services = services.dup.freeze
      @frontends = frontends.dup.freeze
      @title = namespace.name.freeze
      @upload_max_size = upload_max_size
      @on_error = method(:error_response)
      @global_plugins, @endpoint_plugins = plugins.partition { |plugin| plugin.class.scope == GLOBAL_SCOPE }
      @plugin_wrapper = plugins.find { |plugin| plugin.respond_to?(:wrap_plugin) }
      @client_ip = resolve_client_ip(plugins, client_ip_rule)
      @stream_heartbeat = streams.heartbeat
      @stream_response = StreamResponse.new(settings: streams, error_output: error_output,
                                            client_ip: @client_ip)
      socket_response = SocketResponse.new(settings: streams, sockets: sockets, stream_response: @stream_response,
                                           error_output: error_output)
      @endpoint_runner = EndpointRunner.new(upload_max_size: upload_max_size, file_types: file_types,
                                            stream_response: @stream_response, socket_response: socket_response,
                                            env_name: env_name)
      @entry_builder = EntryBuilder.new(
        endpoint_plugins: @endpoint_plugins, env_name: env_name, env: env, file_types: file_types,
        plugin_wrapper: @plugin_wrapper, on_error: @on_error, runner: @endpoint_runner, sockets: sockets
      )
      @router = Router.new
      @catalog = EndpointCatalog.new(
        namespace: namespace, api_versions: api_versions, global_plugins: @global_plugins,
        endpoint_plugins: @endpoint_plugins, env_name: env_name, env: env,
        router: @router, entry_builder: @entry_builder
      )
      in_process = InProcessCall.new(catalog: @catalog, env_name: env_name)
      builder = Builder.new(namespace: namespace, env: env, env_name: env_name, options: extension_options,
                            catalog: @catalog, router: @router, runner: @endpoint_runner,
                            project_layout: project_layout, view_layers: view_layers, credentials: credentials,
                            in_process: in_process)
      builder.install(extensions)
      @catalog.seal
      @route_labels = build_route_labels(builder.labels)
      @router.compile
      @handler = build_handler(middlewares)
      @openapi = build_openapi
      @unmatched = Unmatched.new(router: @router, openapi: @openapi, fallback: fallback)
      @lifecycle = PluginLifecycle.new(
        global_plugins: @global_plugins, endpoint_plugins: @endpoint_plugins,
        auth_by_endpoint: @catalog.auth_by_endpoint, log_error: method(:log_error)
      )
    end

    def endpoints
      @catalog.endpoints
    end

    # Every route a metric can be counted under: the endpoints first (with their operationId), then the routes and
    # labels the extensions added. Built at boot.
    attr_reader :route_labels

    def call(env)
      response = handle(env)
      return response unless env["REQUEST_METHOD"] == HEAD

      # A HEAD never reads the body: closing it releases the stream's slot and subscriptions.
      response[2].close if response[2].respond_to?(:close)
      [response[0], response[1], []]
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

    # The SSE streams open in this app: their count, and the limits and the drain that apply to them.
    def streams
      @stream_response.registry
    end

    def start
      @lifecycle.start(self)
    end

    # Streams close before the plugins drain, so their subscriptions leave the stores first.
    def drain!
      @stream_response.drain!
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

    # The :rate_limit's rule when it was given its own trusted_proxies; otherwise the project's (app.trusted_proxies).
    def resolve_client_ip(plugins, configured)
      rate_limit = plugins.find { |plugin| plugin.respond_to?(:client_ip) }
      rate_limit&.client_ip || configured
    end

    def plugin_named?(plugins, name)
      plugins.any? { |plugin| plugin.class.plugin_name == name }
    end

    def build_route_labels(extension_labels)
      endpoint_labels = endpoints.map { |endpoint| endpoint_label(endpoint) }
      (endpoint_labels + extension_labels).freeze
    end

    def endpoint_label(endpoint)
      verb, route = route_for(endpoint)
      RouteLabel.new(verb: verb.freeze, route: route.freeze, operation: Boto::OpenAPI.operation_id(endpoint),
                     kind: :endpoint, endpoint: endpoint)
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
      return @unmatched.call(verb, path, env) unless match

      @endpoint_runner.respond(match, env)
    rescue Boto::Error => e
      e.to_response
    rescue StandardError => e
      internal_error_response(ErrorBoundary.remember(env, e))
    end

    def request_path(env)
      path = env["PATH_INFO"].to_s
      path.empty? ? ROOT_PATH : path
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
