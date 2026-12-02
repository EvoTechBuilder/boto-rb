# frozen_string_literal: true

require "pathname"
require "set"

module Boto
  # Loads a solution's projects in dependency order and builds the Rack app of one project.
  class Boot
    class InvalidEnvironmentError < ArgumentError; end

    CONFIG_FILE = File.join("config", "app.rb")
    PLUGINS_FILE = File.join("config", "plugins.rb")
    ENVIRONMENTS_DIR = File.join("config", "environments")
    ENVIRONMENT_APP_FILE = "app.rb"
    ENVIRONMENT_PLUGINS_FILE = "plugins.rb"
    LEGACY_USE_KEY = :legacy_use
    LEGACY_ENVIRONMENT_KEY = :legacy_environment
    LEGACY_USE_WARNING = "[boto] %<name>s: app.use is deprecated; declare plugins in config/plugins.rb " \
                         "(Boto::Plugin.configure)"
    LEGACY_ENVIRONMENT_WARNING = "[boto] %<name>s: config/environments/%<env_name>s.rb is deprecated; " \
                                 "move it to config/environments/%<env_name>s/app.rb and plugins.rb"
    ENV_NAME_KEY = "BOTO_ENV"
    DEFAULT_ENV_NAME = "production"
    # Keeps BOTO_ENV safe to use in a file path (no "../").
    ENV_NAME_PATTERN = /\A[a-z][a-z0-9_]*\z/
    INVALID_ENV_NAME_MESSAGE = "invalid environment name %<name>s: use lowercase letters, digits and _"
    SKIP_ENV = "BOTO_SKIP_ISOLATION"
    SKIP_VALUE = "1"
    SKIP_WARNING = "Boto: project isolation check skipped (BOTO_SKIP_ISOLATION=1)"
    UNLOAD_WARNING = "Boto: failed to unload project %<name>s (%<error>s): %<message>s"
    NOT_HTTP_REF_MESSAGE = "%<template>s %<name>s: ref %<ref>s is not an HTTP project"
    PORT_KEY = "PORT"
    FRONTEND_HOST = "127.0.0.1"
    RUN_SOURCE = "boto run"
    NO_LAYER = {}.freeze
    SITE_DIST_DIR = "dist"
    SITE_BASE = "/"
    TELEMETRY_PLUGIN = :telemetry

    # process_env: the variables set before any .env was read. A process that boots again (the dev reload) passes
    # the snapshot it took first, so solution values a previous boot wrote to ENV do not count as process values.
    # ports: project name => port. The port overrides PORT for that project, even over the process value.
    def initialize(solution, root:, env: ENV, process_env: nil, warn_output: $stderr, ports: {})
      @solution = solution
      @root = root
      @env = env
      @process_env = process_env&.to_h&.dup&.freeze
      @ports = ports.dup.freeze
      @warn_output = warn_output
      @loaders = {}
      @apps_by_key = {}
      @checked = Set.new
      @skip_warned = false
      @warned = Set.new
    end

    def checked_projects
      @checked.dup.freeze
    end

    # The block runs after the autoloads are set up and before the eager load (see #app).
    def load(name, &before_eager_load)
      Layout.check!(@solution, root: @root)
      verify_isolation(name)
      created = load_order(name).reject { @loaders.key?(_1) }
      load_loaders(load_order(name), created, &before_eager_load)
      loader_for(name).namespace
    end

    # Keyed by environment too: one Boot can build the same project for several environments.
    def app(name, **app_options)
      key = [name, environment_name(app_options)]
      @apps_by_key[key] ||= build_app(name, **app_options)
    end

    # Builds the project's Configuration without loading its code or starting its plugins, so the CLI can
    # read plugin options (e.g. a database URL) before the tables exist.
    # Auto plugins are applied after all config files, so an environment file can still remove one.
    def configuration(name, env_name:)
      env_name = validate_environment_name(env_name)
      env = project_env(name, env_name)
      dir = project_dir(name)
      config = Configuration.load(config_paths(name, env_name), env_name: env_name, env: env, project_dir: dir)
      warn_legacy_formats(name, config)
      AutoPlugins.apply(config, dir)
    end

    # Stops the apps before unloading, so plugins still see the project code. Safe to call twice.
    def shutdown
      @apps_by_key.values.reverse_each(&:stop)
      @apps_by_key.clear
      unload_all
    end

    private

    def build_app(name, **app_options)
      env_name = environment_name(app_options)
      project = @solution.project(name)
      mounts = mount_options(project, env_name)
      config = nil
      # The configuration is read before the eager load: plugin.use :database requires boto-rb-data, whose
      # Boto::Repository the project's repositories inherit from. Constants named in config files still autoload.
      namespace = load(name) { config = configuration(name, env_name: env_name) }
      context = ProjectContext.new(name: name, env_name: env_name, env: config.env, plugins: config.plugins)
      namespace.extend(ProjectApp::Namespace).bind_app(context)
      app = App.new(**app_options, **mounts, **site_options(project, context), env_name: env_name, namespace: namespace,
                    plugins: config.plugins, middlewares: config.middlewares, port: @ports[name], env: config.env,
                    api_versions: config.api_versions, upload_max_size: config.upload_max_size,
                    file_types: config.file_type_registry)
      app.start
      load_order(name).each { compile_models(_1) }
      app
    end

    # Only gateway templates get services and frontends; the other apps are built exactly as before.
    def mount_options(project, env_name)
      return {} unless Templates.mounts_refs?(project.template)

      project.refs.each { |ref| check_ref!(project, ref) }
      { services: mount_refs(project, env_name), frontends: frontend_urls(project) }
    end

    # A frontend with config/plugins.rb (spa of proposal 0041) is an app without endpoints: its dist/ answers the
    # paths no route claims. The check is the file, not the Gemfile, because older solutions have a spa without one.
    def site_options(project, context)
      return {} unless site?(project)

      dist = File.join(project_dir(project.name), SITE_DIST_DIR)
      { fallback: StaticSite.new(dist, base: SITE_BASE, meta: site_meta(context)) }
    end

    def site?(project)
      Templates.frontend?(project.template) && File.file?(File.join(project_dir(project.name), PLUGINS_FILE))
    end

    def site_meta(context)
      telemetry = context.plugin(TELEMETRY_PLUGIN)
      telemetry.browser_meta(base: SITE_BASE) if telemetry.respond_to?(:browser_meta)
    end

    def mount_refs(project, env_name)
      project.refs.select { http_ref?(_1) }.to_h { |ref| [ref, app(ref, env_name: env_name)] }
    end

    # A frontend without a port was not started by `boto run`, so it is left out instead of failing the boot.
    def frontend_urls(project)
      project.refs.select { frontend_ref?(_1) && @ports[_1] }.to_h { |ref| [ref, frontend_url(ref)] }
    end

    def frontend_url(ref) = "http://#{FRONTEND_HOST}:#{@ports.fetch(ref)}"

    def check_ref!(project, ref)
      return if http_ref?(ref) || frontend_ref?(ref)

      message = format(NOT_HTTP_REF_MESSAGE, template: project.template, name: project.name, ref: ref.inspect)
      raise App::BootError, message
    end

    def http_ref?(ref) = Templates.http?(template_of(ref))

    def frontend_ref?(ref) = Templates.frontend?(template_of(ref))

    def template_of(ref) = @solution.project(ref).template

    def load_loaders(names, created)
      loaders = names.map { loader_for(_1) }
      loaders.each(&:setup)
      yield if block_given?
      loaders.each(&:eager_load)
      names.each { prepare_models(_1) }
    rescue Zeitwerk::NameError => error
      discard(created)
      raise loaders.filter_map { _1.misnamed_middleware(error) }.first || error
    rescue StandardError
      discard(created)
      raise
    end

    # Key types come from the project's ids, so its models are prepared once its code is loaded. They compile
    # later, after the plugins had the chance to give them their id and timestamps from the database.
    def prepare_models(name)
      ids = @solution.project(name).ids
      Model::Discovery.models_in(loader_for(name).namespace).reject(&:compiled?).each { _1.prepare!(ids:) }
    end

    def compile_models(name)
      Model::Discovery.models_in(loader_for(name).namespace).each(&:compile!)
    end

    def discard(names)
      names.each { |name| unload_quietly(name, @loaders.delete(name)) }
    end

    def unload_all
      @loaders.each { |name, loader| unload_quietly(name, loader) }
    ensure
      @loaders.clear
    end

    def unload_quietly(name, loader)
      loader.unload
    rescue StandardError => e
      @warn_output.puts(format(UNLOAD_WARNING, name: name, error: e.class, message: e.message))
    end

    def verify_isolation(name)
      pending = load_order(name).reject { @checked.include?(_1) }
      return if pending.empty?
      return warn_skipped if skip_isolation?

      violations = Isolation.check(@solution, root: @root, projects: pending)
      raise IsolationError.new(violations) unless violations.empty?

      @checked.merge(pending)
    end

    def skip_isolation?
      @env[SKIP_ENV] == SKIP_VALUE
    end

    def warn_skipped
      return if @skip_warned

      @skip_warned = true
      @warn_output.puts(SKIP_WARNING)
    end

    def load_order(name)
      @solution.dependencies_of(name) + [name]
    end

    def loader_for(name)
      @loaders[name] ||= ProjectLoader.new(@solution.project(name), root: @root)
    end

    def environment_name(app_options)
      validate_environment_name(app_options.fetch(:env_name) { @env.fetch(ENV_NAME_KEY, DEFAULT_ENV_NAME) })
    end

    def validate_environment_name(env_name)
      return env_name if env_name.is_a?(String) && ENV_NAME_PATTERN.match?(env_name)

      raise InvalidEnvironmentError, format(INVALID_ENV_NAME_MESSAGE, name: env_name.inspect)
    end

    def project_dir(name)
      File.join(@root, @solution.project(name).path)
    end

    # In the order of Configuration::PHASES; each file is evaluated after the ones before it.
    def config_paths(name, env_name)
      dir = project_dir(name)
      env_dir = File.join(dir, ENVIRONMENTS_DIR, env_name)
      [File.join(dir, CONFIG_FILE), File.join(dir, PLUGINS_FILE), File.join(dir, ENVIRONMENTS_DIR, "#{env_name}.rb"),
       File.join(env_dir, ENVIRONMENT_APP_FILE), File.join(env_dir, ENVIRONMENT_PLUGINS_FILE)]
    end

    def warn_legacy_formats(name, config)
      warn_once([name, LEGACY_USE_KEY], format(LEGACY_USE_WARNING, name: name)) if config.legacy_use?
      return unless config.legacy_environment_file?

      message = format(LEGACY_ENVIRONMENT_WARNING, name: name, env_name: config.env_name)
      warn_once([name, LEGACY_ENVIRONMENT_KEY], message)
    end

    def warn_once(key, message)
      return if @warned.include?(key)

      @warned << key
      @warn_output.puts(message)
    end

    # Precedence is port > process > project > solution. The process snapshot is taken before solution values reach ENV.
    def project_env(name, env_name)
      load_solution_env(env_name)
      project_values, project_paths = Env::Files.read_with_origin(project_dir(name), env_name: env_name)
      port = port_layer(name)
      Env.new(port, @process_env, project_values, @solution_env,
              sources: sources_for(port, project_values, project_paths),
              file_keys: @solution_paths.keys | project_paths.keys | port.keys)
    end

    def port_layer(name)
      port = @ports[name]
      return NO_LAYER unless port

      { PORT_KEY => port.to_s }
    end

    # Later merges win: solution files, then project files, then the process, then the port layer on top.
    def sources_for(port, project_values, project_paths)
      sources = @solution_paths.transform_values { relative_path(_1) }
      sources.merge!(project_paths.transform_values { relative_path(_1) })
      sources.merge!(@process_env.keys.to_h { [_1, Env::PROCESS_SOURCE] })
      sources[PORT_KEY] = port_source(port, project_values, project_paths) if port.key?(PORT_KEY)
      sources
    end

    # A file that already declares this exact port stays the origin; any other port was chosen by the run.
    def port_source(port, project_values, project_paths)
      return RUN_SOURCE unless project_values[PORT_KEY] == port[PORT_KEY]

      relative_path(project_paths[PORT_KEY])
    end

    def relative_path(path)
      Pathname.new(path).relative_path_from(Pathname.new(File.expand_path(@root))).to_s
    end

    # Solution values reach @env (ENV by default) for gems that read it directly, without overwriting it.
    def load_solution_env(env_name)
      return if @solution_env

      @process_env ||= @env.to_h.dup.freeze
      @solution_env, @solution_paths = Env::Files.read_with_origin(@root, env_name: env_name)
      @solution_env.each { |key, value| @env[key] = value unless @env.key?(key) }
    end
  end
end
