# frozen_string_literal: true

require "rack/multipart"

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
    # The single-file environment form (config/environments/<env>.rb), kept for old projects.
    LEGACY_ENVIRONMENT_PHASE = :legacy_environment
    ENVIRONMENT_APP_PHASE = :environment_app
    ENVIRONMENT_PLUGINS_PHASE = :environment_plugins
    PHASES = [APP_PHASE, PLUGINS_PHASE, LEGACY_ENVIRONMENT_PHASE,
              ENVIRONMENT_APP_PHASE, ENVIRONMENT_PLUGINS_PHASE].freeze
    BUILT_MESSAGE = "configuration is already built"
    DEFAULT_UPLOAD_MAX_SIZE = 10 * 1024 * 1024
    UPLOAD_SIZE_MESSAGE = "uploads: max_size must be a positive Integer"
    # Rack stops multipart bodies above this size (nil: no limit); above it a request would fail with 400, not 413.
    RACK_MULTIPART_LIMIT = Rack::Multipart::Parser.const_get(:PARSER_BYTESIZE_LIMIT)
    RACK_LIMIT_MESSAGE = "uploads: max_size %<max_size>d is above Rack's multipart limit (%<limit>d bytes); " \
                         "raise RACK_MULTIPART_PARSER_BYTESIZE_LIMIT or send large files straight to storage"
    NO_OPTIONS = {}.freeze
    MIDDLEWARE_LIST_MESSAGE = "middleware expects an Array of Boto::Middleware subclasses"
    MIDDLEWARE_CLASS_MESSAGE = "middleware %<klass>s is not a Boto::Middleware subclass"
    MIDDLEWARE_DUPLICATE_MESSAGE = "middleware %<klass>s already added"

    attr_reader :env_name, :env, :project_dir

    # paths lists the config files in PHASES order; missing files are skipped.
    def self.load(paths, env_name:, env: nil, project_dir: nil)
      paths = Array(paths)
      raise ArgumentError, "expected at most #{PHASES.size} config files" if paths.size > PHASES.size

      config = new(env_name: env_name, env: env, project_dir: project_dir)
      paths.zip(PHASES).each do |path, phase|
        next unless File.file?(path)

        config.with_phase(phase) { evaluate(path, config) }
        config.mark_loaded(phase)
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
    def initialize(env_name:, env: nil, project_dir: nil)
      @env_name = env_name
      @env = env
      @project_dir = project_dir
      @declarations = {}
      @api_versions = {}
      @upload_max_size = DEFAULT_UPLOAD_MAX_SIZE
      @extra_types = {}
      @file_type_sets = {}
      @middlewares = []
      @loaded_phases = []
      @legacy_use = false
      # nil outside a config file: the auto plugins are declared there, so they are not legacy declarations.
      @phase = nil
    end

    # The legacy form (app.use inside a config file). config/plugins.rb declares through Boto::Plugin.configure instead.
    def use(plugin_ref, **options)
      declare_plugin(plugin_ref, **options)
      @legacy_use = true unless @phase.nil?
      self
    end

    def declare_plugin(plugin_ref, **options)
      ensure_not_built!
      declare(PluginLookup.resolve(plugin_ref), options)
      self
    end

    # True when a config file declared a plugin with app.use; the boot warns about it.
    def legacy_use? = @legacy_use

    # True when config/environments/<env>.rb was loaded; the boot warns about it.
    def legacy_environment_file? = @loaded_phases.include?(LEGACY_ENVIRONMENT_PHASE)

    # Called by .load after a file ran, so the phases that loaded are known.
    def mark_loaded(phase) = @loaded_phases << phase

    # Runs after the plugins, in declaration order: the first class is the outermost and sees the request first.
    def middleware(classes)
      ensure_not_built!
      validate_middleware!(classes)
      @middlewares.concat(classes)
      self
    end

    # Pairs of [klass, options] in the order the app wraps them; options are empty for now.
    def middlewares
      @middlewares.map { |klass| [klass, NO_OPTIONS] }.freeze
    end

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
      raise ArgumentError, UPLOAD_SIZE_MESSAGE unless max_size.is_a?(Integer) && max_size.positive?
      if RACK_MULTIPART_LIMIT && max_size > RACK_MULTIPART_LIMIT
        raise ArgumentError, format(RACK_LIMIT_MESSAGE, max_size:, limit: RACK_MULTIPART_LIMIT)
      end

      @upload_max_size = max_size
      self
    end

    def upload_max_size = @upload_max_size

    # A MIME type Marcel does not know; repeating the same type is a mistake, as with api_version.
    def file_type(mime, signature: nil, offset: 0, check: nil, extensions: [])
      ensure_not_built!
      raise ArgumentError, "file_type #{mime} already declared" if @extra_types.key?(mime)

      @extra_types[mime] = FormFile::ExtraType.new(mime: mime, signature: signature, offset: offset,
                                                   check: check, extensions: extensions)
      self
    end

    # A named set of types (strings or wildcards like image/*), validated by file_type_registry.
    def file_types(name, types)
      ensure_not_built!
      key = name.to_sym
      raise ArgumentError, "file_types :#{key} already declared" if @file_type_sets.key?(key)

      @file_type_sets[key] = Array(types).map(&:to_s).freeze
      self
    end

    # Built on each call, so types declared after a set still count. Raises if a set names an unknown type.
    def file_type_registry
      registry = FormFile::TypeRegistry.new(extra_types: @extra_types.values, sets: @file_type_sets)
      @file_type_sets.each_key { |name| registry.resolve(name) }
      registry
    end

    def declared?(name) = @declarations.key?(name.to_sym)

    # The options a plugin was declared with, merged across the files; nil when it is not declared. Nothing is built.
    def options_of(name) = @declarations[name.to_sym]&.options

    def remove(name)
      ensure_not_built!
      removed = @declarations.delete(name.to_sym)
      raise ArgumentError, "plugin :#{name} is not enabled" unless removed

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

    # Checks the whole list before anything is added, so a failed call leaves the declarations as they were.
    def validate_middleware!(classes)
      raise ArgumentError, MIDDLEWARE_LIST_MESSAGE unless classes.is_a?(Array) && !classes.empty?

      classes.each { |klass| validate_middleware_class!(klass) }
      all = @middlewares + classes
      duplicate = all.find { |klass| all.count(klass) > 1 }
      raise ArgumentError, format(MIDDLEWARE_DUPLICATE_MESSAGE, klass: duplicate.inspect) if duplicate
    end

    def validate_middleware_class!(klass)
      return if klass.is_a?(Class) && klass < Boto::Middleware

      raise ArgumentError, format(MIDDLEWARE_CLASS_MESSAGE, klass: klass.inspect)
    end

    # Re-declaring in a later phase merges options (the later file wins per key); in the same phase it is a mistake.
    def declare(klass, options)
      name = klass.plugin_name
      existing = @declarations[name]
      raise ArgumentError, "plugin :#{name} already enabled" if existing&.phase == current_phase

      merged = existing ? existing.options.merge(options) : options
      @declarations[name] = Declaration.new(klass: klass, options: merged, phase: current_phase)
    end

    # Outside a config file (direct calls, auto plugins) declarations count as the app phase, as they always did.
    def current_phase = @phase || APP_PHASE

    def build_plugins
      @declarations.values.map { |declaration| build(declaration) }.freeze
    end

    def build(declaration)
      declaration.klass.new(env_name: env_name, env: env, project_dir: project_dir, **declaration.options)
    end

    def ensure_not_built!
      raise ArgumentError, BUILT_MESSAGE if @plugins
    end

    def plugins_in(scope)
      plugins.select { |plugin| plugin.class.scope == scope }.freeze
    end
  end
end
