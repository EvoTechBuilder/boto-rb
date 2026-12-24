# frozen_string_literal: true

# rack itself (not only its parts) declares the autoloads of Rack::Deflater and Rack::ETag, used by plugin.rack in config files.
require "rack"
require "rack/multipart"
require "ipaddr"

module Boto
  # Plugins declared by the config files of a project (config/plugins.rb and the environment files). Declarations
  # are kept until the first read of #plugins, which builds every plugin once with its final options.
  class Configuration
    class OutsideBootError < StandardError; end

    # Kept as data (not an instance) so a later file can merge options into it.
    Declaration = Struct.new(:klass, :options, :phase, keyword_init: true)

    CURRENT_KEY = :boto_configuration
    OUTSIDE_BOOT_MESSAGE = "config blocks must run while a project boots (config/app.rb, config/plugins.rb)"
    APP_PHASE = :app
    PLUGINS_PHASE = :plugins
    ENVIRONMENT_APP_PHASE = :environment_app
    ENVIRONMENT_PLUGINS_PHASE = :environment_plugins
    PHASES = [APP_PHASE, PLUGINS_PHASE, ENVIRONMENT_APP_PHASE, ENVIRONMENT_PLUGINS_PHASE].freeze
    APP_USE_REMOVED_MESSAGE = "app.use was removed in 1.0 (%<location>s)\n" \
                              "Fix: declare the plugin in config/plugins.rb with " \
                              "Boto::Plugin.configure { |plugin| plugin.use %<name>s }"
    BUILT_MESSAGE = "configuration is already built"
    DEFAULT_UPLOAD_MAX_SIZE = 10 * 1024 * 1024
    UPLOAD_SIZE_MESSAGE = "uploads: max_size must be a positive Integer"
    # Rack stops multipart bodies above this size (nil: no limit); above it a request would fail with 400, not 413.
    RACK_MULTIPART_LIMIT = Rack::Multipart::Parser.const_get(:PARSER_BYTESIZE_LIMIT)
    RACK_LIMIT_MESSAGE = "uploads: max_size %<max_size>d is above Rack's multipart limit (%<limit>d bytes); " \
                         "raise RACK_MULTIPART_PARSER_BYTESIZE_LIMIT or send large files straight to storage"
    NO_OPTIONS = {}.freeze
    # (plugin name, declared options) -> extra options for that plugin; the declared ones win on a clash.
    NO_PLUGIN_DEFAULTS = ->(_plugin_name, _options) { NO_OPTIONS }
    MIDDLEWARE_LIST_MESSAGE = "middleware expects an Array of Boto::Middleware subclasses"
    MIDDLEWARE_CLASS_MESSAGE = "middleware %<klass>s is not a Boto::Middleware subclass"
    MIDDLEWARE_DUPLICATE_MESSAGE = "middleware %<klass>s already added"
    RACK_CLASS_MESSAGE = "plugin.rack expects a class, got %<value>s"
    RACK_DUPLICATE_MESSAGE = "plugin.rack %<klass>s already declared (%<location>s)"
    RACK_NOT_DECLARED_MESSAGE = "plugin.rack %<klass>s is not declared"
    STORAGE_NAME_MESSAGE = "app.storage expects the name of a service in config/storage.yml, got %<value>s"
    TRUSTED_PROXIES_LIST_MESSAGE = "trusted_proxies expects an Array of IP addresses or CIDR ranges"
    TRUSTED_PROXY_MESSAGE = "trusted_proxies: %<value>s is not an IP address or CIDR range"
    # Tells "no argument" (a read) apart from an explicit nil, which is an invalid name.
    NOT_GIVEN = Object.new.freeze
    private_constant :NOT_GIVEN

    attr_reader :env_name, :env, :project_dir, :credentials
    # The Boto::ClientIp of app.trusted_proxies (the private networks when the app does not declare any).
    attr_reader :client_ip_rule

    # paths lists the config files in PHASES order; missing files are skipped.
    def self.load(paths, env_name:, env: nil, project_dir: nil, plugin_defaults: NO_PLUGIN_DEFAULTS,
                  credentials: Credentials.empty(project: nil))
      paths = Array(paths)
      raise ArgumentError, "expected at most #{PHASES.size} config files" if paths.size > PHASES.size

      config = new(env_name: env_name, env: env, project_dir: project_dir, plugin_defaults: plugin_defaults,
                   credentials: credentials)
      paths.zip(PHASES).each do |path, phase|
        next unless File.file?(path)

        config.with_phase(phase) { evaluate(path, config) }
      end
      config
    end

    def self.capture
      Thread.current[CURRENT_KEY] || raise(OutsideBootError, OUTSIDE_BOOT_MESSAGE)
    end

    # The thread-local is set only while the file runs, so nested loads restore the outer one.
    def self.evaluate(path, config)
      previous = Thread.current[CURRENT_KEY]
      Thread.current[CURRENT_KEY] = config
      Kernel.load(path)
    ensure
      Thread.current[CURRENT_KEY] = previous
    end
    private_class_method :evaluate

    # env is the Boto::Env of the project and project_dir its folder; nil until the loader passes them.
    # credentials are the project's Boto::Credentials, read at boot (empty when the project has none).
    def initialize(env_name:, env: nil, project_dir: nil, plugin_defaults: NO_PLUGIN_DEFAULTS,
                   credentials: Credentials.empty(project: nil))
      @env_name = env_name
      @env = env
      @project_dir = project_dir
      @credentials = credentials
      @plugin_defaults = plugin_defaults
      @declarations = {}
      @api_versions = {}
      @uploads = Uploads.new
      @streams = Streams.new
      @sockets = Sockets.new
      @web_options = {}.freeze
      @storage = nil
      @client_ip_rule = ClientIp.new(trusted_proxies: ClientIp::PRIVATE_NETWORKS)
      @middlewares = MiddlewareList.new
      # nil outside a config file: the auto plugins are declared there, in the app phase.
      @phase = nil
    end

    # app.use inside a config file was removed in 1.0: the error names the line that called it.
    def use(plugin_ref, **)
      location = caller_locations(1, 1).first
      raise RemovedError, format(APP_USE_REMOVED_MESSAGE, location: "#{location.path}:#{location.lineno}",
                                                          name: plugin_ref.inspect)
    end

    def declare_plugin(plugin_ref, **options)
      ensure_not_built!
      declare(PluginLookup.resolve(plugin_ref), options)
      self
    end

    # plugin.rack: the class is the key, so a later file replaces the whole declaration and keeps its position.
    def declare_rack(middleware, args: [], options: {}, block: nil, location: nil)
      ensure_not_built!
      check_rack_declaration!(middleware, location)
      @declarations[middleware] = Declaration.new(klass: Plugin::RackMiddleware, phase: current_phase,
                                                  options: { middleware: middleware, args: args, options: options,
                                                             block: block, location: location })
      self
    end

    # Runs after the plugins, in declaration order: the first class is the outermost and sees the request first.
    def middleware(classes)
      ensure_not_built!
      @middlewares.add(classes)
      self
    end

    # Pairs of [klass, options] in the order the app wraps them; options are empty for now.
    def middlewares = @middlewares.to_pairs

    # Declared once per version: a second declaration is a mistake, not an override.
    def api_version(name, deprecated: false, sunset: nil)
      ensure_not_built!
      ApiVersion.check_declaration!(name, deprecated: deprecated, sunset: sunset)
      key = name.to_sym
      raise ArgumentError, "api_version :#{key} already declared" if @api_versions.key?(key)

      @api_versions[key] = { deprecated: deprecated, sunset: sunset }.freeze
      self
    end

    # Name (Symbol) => options of each declared version, read by the App at boot.
    def api_versions
      @api_versions.dup.freeze
    end

    # Largest accepted upload in bytes. Later declarations (the environment app.rb) replace the earlier one.
    def uploads(max_size:)
      ensure_not_built!
      @uploads.declare_max_size(max_size)
      self
    end

    def upload_max_size = @uploads.max_size

    # app.streams(**options) declares the SSE settings; with no options it returns them (a Streams::Settings).
    def streams(**options)
      return @streams.settings if options.empty?

      ensure_not_built!
      @streams.declare(**options)
      self
    end

    # app.sockets(**options) declares the WebSocket settings; with no options it returns them (a Sockets::Settings).
    def sockets(**options)
      return @sockets.settings if options.empty?

      ensure_not_built!
      @sockets.declare(**options)
      self
    end

    # app.web(**options) declares the boto-rb-web settings. The core keeps them raw; the gem validates them at boot.
    def web(**options)
      return @web_options if options.empty?

      ensure_not_built!
      @web_options = @web_options.merge(options).freeze
      self
    end

    # app.storage :name picks the default service of config/storage.yml; with no argument it returns it (nil by default).
    def storage(name = NOT_GIVEN)
      return @storage if name.equal?(NOT_GIVEN)

      ensure_not_built!
      @storage = validate_storage_name(name)
      self
    end

    # app.trusted_proxies lists the proxies whose X-Forwarded-For counts, for the client IP of the whole project.
    def trusted_proxies(list)
      ensure_not_built!
      @client_ip_rule = ClientIp.new(trusted_proxies: validate_trusted_proxies(list))
      self
    end

    def file_type(mime, signature: nil, offset: 0, check: nil, extensions: [])
      ensure_not_built!
      @uploads.declare_type(mime, signature: signature, offset: offset, check: check, extensions: extensions)
      self
    end

    # A named set of types (strings or wildcards like image/*), validated by file_type_registry.
    def file_types(name, types)
      ensure_not_built!
      @uploads.declare_set(name, types)
      self
    end

    def file_type_registry = @uploads.type_registry

    def declared?(name) = @declarations.key?(name.to_sym)

    # The options a plugin was declared with, merged across the files; nil when it is not declared. Nothing is built.
    def options_of(name) = @declarations[name.to_sym]&.options

    def remove(name)
      ensure_not_built!
      removed = @declarations.delete(name.is_a?(Module) ? name : name.to_sym)
      raise ArgumentError, not_enabled_message(name) unless removed

      self
    end

    # Runs the block as if its declarations came from the given file phase.
    def with_phase(name)
      previous = @phase
      @phase = name
      yield
    ensure
      @phase = previous
    end

    def plugins
      @plugins ||= build_plugins
    end

    def global_plugins
      plugins_in(:global)
    end

    def endpoint_plugins
      plugins_in(:endpoint)
    end

    def plugin(name)
      plugins.find { |instance| instance.class.plugin_name == name.to_sym }
    end

    # Builds only the named plugin, or nil when it is not declared. Tools such as boto db read one plugin without
    # building the others, whose secrets (API tokens, for instance) the task does not need.
    def build_only(name)
      declaration = @declarations[name.to_sym]
      declaration && build(declaration)
    end

    # Classes of the declared plugins, read without building them (the tools that list gems must not need secrets).
    def plugin_classes = @declarations.values.map(&:klass)

    private

    # Re-declaring in a later phase merges options (the later file wins per key); in the same phase it is a mistake.
    def declare(klass, options)
      name = klass.plugin_name
      existing = @declarations[name]
      raise ArgumentError, "plugin :#{name} already enabled" if existing&.phase == current_phase

      merged = existing ? existing.options.merge(options) : options
      @declarations[name] = Declaration.new(klass: klass, options: merged, phase: current_phase)
    end

    # Same phase twice is a mistake (two lines of one file); a class declared in an earlier phase is replaced.
    def check_rack_declaration!(middleware, location)
      raise ArgumentError, format(RACK_CLASS_MESSAGE, value: middleware.inspect) unless middleware.is_a?(Class)
      return unless @declarations[middleware]&.phase == current_phase

      raise ArgumentError, format(RACK_DUPLICATE_MESSAGE, klass: middleware, location: location)
    end

    def not_enabled_message(name)
      return format(RACK_NOT_DECLARED_MESSAGE, klass: name) if name.is_a?(Module)

      "plugin :#{name} is not enabled"
    end

    # Outside a config file (direct calls, auto plugins) declarations count as the app phase, as they always did.
    def current_phase = @phase || APP_PHASE

    def validate_storage_name(name)
      valid = name.is_a?(Symbol) || (name.is_a?(String) && !name.empty?)
      raise ArgumentError, format(STORAGE_NAME_MESSAGE, value: name.inspect) unless valid

      name.to_sym
    end

    # Each entry becomes an IPAddr (CIDR or single address); anything else is an error naming the entry.
    def validate_trusted_proxies(list)
      raise ArgumentError, TRUSTED_PROXIES_LIST_MESSAGE unless list.is_a?(Array)

      list.map do |entry|
        trusted_proxy_range(entry) || raise(ArgumentError, format(TRUSTED_PROXY_MESSAGE, value: entry.inspect))
      end
    end

    def trusted_proxy_range(entry)
      return entry if entry.is_a?(IPAddr)

      IPAddr.new(entry) if entry.is_a?(String)
    rescue IPAddr::Error
      nil
    end

    def build_plugins
      @declarations.values.map { |declaration| build(declaration) }.freeze
    end

    def build(declaration)
      options = declaration.options
      defaults = @plugin_defaults.call(declaration.klass.plugin_name, options)
      declaration.klass.new(env_name: env_name, env: env, project_dir: project_dir, project_credentials: credentials,
                            app_storage: @storage, **defaults, **options)
    end

    def ensure_not_built!
      raise ArgumentError, BUILT_MESSAGE if @plugins
    end

    def plugins_in(scope)
      plugins.select { |plugin| plugin.class.scope == scope }.freeze
    end
  end
end
