# frozen_string_literal: true

module Boto
  # Loads a solution's projects in dependency order and builds the Rack app of one project.
  class Boot
    class InvalidEnvironmentError < ArgumentError; end

    CONFIG_FILE = File.join("config", "app.rb")
    PLUGINS_FILE = File.join("config", "plugins.rb")
    ENVIRONMENTS_DIR = File.join("config", "environments")
    ENVIRONMENT_APP_FILE = "app.rb"
    ENVIRONMENT_PLUGINS_FILE = "plugins.rb"
    REMOVED_ENVIRONMENT_MESSAGE = %(project "%<project>s": config/environments/%<env>s.rb was removed in 1.0\n) +
                                  "Fix: move it to config/environments/%<env>s/app.rb (app settings) " \
                                  "and config/environments/%<env>s/plugins.rb (plugins)"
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
    PUB_SUB_PLUGIN = :pubsub
    PUB_SUB_STORE_OPTION = :store

    # process_env: the variables set before any .env was read. A process that boots again (the dev reload) passes
    # the snapshot it took first, so solution values a previous boot wrote to ENV do not count as process values.
    # ports: project name => port. The port overrides PORT for that project, even over the process value.
    def initialize(solution, root:, env: ENV, process_env: nil, warn_output: $stderr, ports: {})
      @solution = solution
      apply_time_zones
      @root = root
      @env = env
      @ports = ports.dup.freeze
      @apps_by_key = {}
      warnings = Warnings.new(warn_output)
      @warnings = warnings
      @loaders = {}
      @project_loaders = Loaders.new(solution:, root:, warnings:, registry: @loaders)
      @isolation = IsolationCheck.new(solution:, root:, env:, warnings:)
      @env_sources = EnvSources.new(root:, env:, process_env: process_env&.to_h&.dup&.freeze, ports: @ports)
      @mounts = Mounts.new(solution:, ports: @ports, project_dir: method(:project_dir), app: method(:app))
      @credentials_by_key = {}
    end

    def checked_projects = @isolation.checked

    # The block runs after the autoloads are set up and before the eager load (see #app).
    def load(name, &)
      Layout.check!(@solution, root: @root)
      names = load_order(name)
      @isolation.verify(names)
      created = names.reject { @loaders.key?(it) }
      @project_loaders.load_projects(names, created, &)
      loader_for(name).namespace
    end

    # Keyed by environment too: one Boot can build the same project for several environments. start: false
    # skips the plugins' start (the CLI reads only the API contract), but a started app is still reused.
    def app(name, start: true, **app_options)
      env_name = environment_name(app_options)
      started_key = [name, env_name, true]
      return @apps_by_key[started_key] if @apps_by_key.key?(started_key)

      @apps_by_key[[name, env_name, start]] ||= build_app(name, start:, **app_options)
    end

    # Builds the project's Configuration without eager loading its code or starting its plugins, so the CLI can
    # read plugin options (e.g. a database URL) before the tables exist.
    # Auto plugins are applied after all config files, so an environment file can still remove one.
    def configuration(name, env_name:)
      env_name = validate_environment_name(env_name)
      with_project_constants(name) { load_configuration(name, env_name) }
    end

    # Stops the apps before unloading, so plugins still see the project code. Safe to call twice.
    def shutdown
      @apps_by_key.values.reverse_each(&:stop)
      @apps_by_key.clear
      @project_loaders.unload_all
    end

    private

    # config/plugins.rb may name the project's classes (an auth strategy, a rate limit key), so the loaders this
    # boot does not have yet are set up while it is read, and removed after: a later boot starts from clean.
    def with_project_constants(name)
      created = load_order(name).reject { @loaders.key?(it) || @project_loaders.managed_elsewhere?(it) }
      @project_loaders.setup_projects(created)
      yield
    ensure
      @project_loaders.discard(created) if created
    end

    def load_configuration(name, env_name)
      env = @env_sources.project_env(name, project_dir(name), env_name)
      dir = project_dir(name)
      reject_removed_environment_file!(name, dir, env_name)
      config = Configuration.load(config_paths(name, env_name), env_name: env_name, env: env, project_dir: dir,
                                                                plugin_defaults: method(:plugin_defaults),
                                                                credentials: credentials(name, env:, env_name:, dir:))
      AutoPlugins.apply(config, dir)
    end

    def build_app(name, start:, **app_options)
      env_name = environment_name(app_options)
      project = @solution.project(name)
      mounts = @mounts.options_for(project, env_name)
      config = nil
      # The configuration is read before the eager load: plugin.use :database requires boto-rb-data, whose
      # Boto::Repository the project's repositories inherit from. Constants named in config files still autoload.
      namespace = load(name) { config = configuration(name, env_name: env_name) }
      context = ProjectContext.new(name: name, env_name: env_name, env: config.env, plugins: config.plugins,
                                   streams: config.streams, credentials: config.credentials)
      namespace.extend(ProjectApp::Namespace).bind_app(context)
      app = App.new(**app_options, **mounts, **@mounts.site_options(project, context), env_name: env_name,
                                                                                       namespace: namespace, plugins: config.plugins, middlewares: config.middlewares,
                                                                                       port: @ports[name], env: config.env, api_versions: config.api_versions,
                                                                                       upload_max_size: config.upload_max_size, file_types: config.file_type_registry,
                                                                                       streams: config.streams, sockets: config.sockets,
                                                                                       client_ip_rule: config.client_ip_rule, extensions: AppExtensions.all, extension_options: { web: config.web },
                                                                                       project_layout: Boto::ProjectLayout.new(project, dir: project_dir(name)),
                                                                                       view_layers: ViewLayer.owners(project, solution: @solution, root: @root),
                                                                                       credentials: config.credentials)
      app.start if start
      load_order(name).each { @project_loaders.compile_models(it) }
      app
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

    # Decrypted once per project and environment: app and configuration both boot the same config files.
    def credentials(name, env:, env_name:, dir:)
      @credentials_by_key[[name, env_name]] ||= Credentials::Store.load(
        project: name, dir:, env:, env_name:, environment_names: credential_environment_names(dir, env_name)
      )
    end

    # Each folder in config/environments/ is a block name, so a block for a new environment needs no code change.
    def credential_environment_names(dir, env_name)
      environments_dir = File.join(dir, ENVIRONMENTS_DIR)
      folders = Dir.glob("*", base: environments_dir).select { File.directory?(File.join(environments_dir, it)) }
      (Credentials::Environments::DEFAULT_NAMES + folders + [env_name]).uniq
    end

    # In the order of Configuration::PHASES; each file is evaluated after the ones before it.
    def config_paths(name, env_name)
      dir = project_dir(name)
      env_dir = File.join(dir, ENVIRONMENTS_DIR, env_name)
      [File.join(dir, CONFIG_FILE), File.join(dir, PLUGINS_FILE),
       File.join(env_dir, ENVIRONMENT_APP_FILE), File.join(env_dir, ENVIRONMENT_PLUGINS_FILE)]
    end

    # The single-file environment form was removed in 1.0; the error runs before any config file is read.
    def reject_removed_environment_file!(name, dir, env_name)
      return unless File.file?(File.join(dir, ENVIRONMENTS_DIR, "#{env_name}.rb"))

      raise Configuration::RemovedError, format(REMOVED_ENVIRONMENT_MESSAGE, project: name, env: env_name)
    end

    # One store for the whole Boot, made on first use: every :pubsub without store: publishes and subscribes on it.
    def plugin_defaults(plugin_name, options)
      return Configuration::NO_OPTIONS unless plugin_name == PUB_SUB_PLUGIN && !options.key?(PUB_SUB_STORE_OPTION)

      { PUB_SUB_STORE_OPTION => pub_sub_store }
    end

    def pub_sub_store = @pub_sub_store ||= Boto::PubSub::MemoryStore.new

    def loader_for(name) = @project_loaders.loader_for(name)

    def load_order(name)
      @solution.dependencies_of(name) + [name]
    end

    # Global (the application zone and the database zone), so set before any project code loads.
    def apply_time_zones
      application = Boto::TimeZone.find(@solution.time_zone || Boto::TimeZone::DEFAULT_APPLICATION)
      Boto::TimeZone.application = application
      Boto.database_time_zone = @solution.database_time_zone ? Boto::TimeZone.find(@solution.database_time_zone) : application
    end
  end
end
