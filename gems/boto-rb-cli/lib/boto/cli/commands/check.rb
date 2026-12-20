# frozen_string_literal: true

require "stringio"

module Boto
  module CLI
    module Commands
      class Check < Command
        SUMMARY = "Check that projects only use the projects they reference"
        USAGE = "Usage: boto check [project]"
        POSITION = 6
        # The routes do not depend on production secrets, so the gateway's app boots as in development (as in openapi).
        ROUTES_ENV_NAME = "development"
        # The columns are read from the development database, the one `boto db` migrates by default.
        SCHEMA_ENV_NAME = "development"
        DATABASE_CONFIG = File.join("config", "database.yml")
        CONFIG_FOLDER = "config"
        OIDC_PLUGIN = :oidc

        # document_for: the OpenAPI source of the spa client check; nil uses the real boot (tests inject one).
        def initialize(argv, document_for: nil, **)
          super(argv, **)
          @document_for = document_for
        end

        def call
          plan = solution
          names = requested_names(plan)
          warn_monitor_url(plan, names)
          warn_loaded_folders(plan, names)
          warn_gateway_root(plan, names)
          warn_booted_endpoints(plan, names)
          warn_memory_pub_sub(plan, names)
          warn_sessions_lifetime(plan, names)
          warn_production_plugins(plan, names)
          http_projects(plan, names).flat_map { endpoint_cookie_warnings(plan, it) }.each { err.puts it }
          warn_database_outside_http(plan, names)
          warn_project_lockfile(plan, names)
          warn_sequel_usage(plan, names)
          warn_mysql_database(plan, names)
          warn_time_zone(plan, names)
          warn_nullable_required(plan, names)
          warn_credentials_key(plan, names)
          warn_env_fallback(plan, names)
          warn_oidc(plan, names)
          warn_oidc_login_forms(plan, names)
          web_failures = warn_web(plan, names)
          storage_failures = warn_storage(plan, names)
          problems = problems(plan, names) + web_failures + storage_failures
          return report_problems(problems) if problems.any?

          count = (names || plan.projects).size
          out.puts "No isolation violations in #{count} #{count == 1 ? 'project' : 'projects'}"
          SUCCESS
        end

        private

        def problems(plan, names)
          gems = Gemfiles::GemCheck.new(plan, root: cwd)
          checked = ruby_projects(plan, names).map(&:name)
          isolation_problems(plan, checked) + gems.gemfile_problems +
            gems.plugin_problems(checked + site_apps(plan, names)) + client_problems(plan, names) +
            Warnings::ViewLayer.for_projects(selected_projects(plan, names), plan:, root: cwd) +
            Warnings::MissingAsset.for_projects(selected_projects(plan, names), root: cwd)
        end

        # A spa with config/plugins.rb runs plugins too, so their gems are checked like any project's.
        def site_apps(plan, names)
          selected_projects(plan, names).select { Frontend::AppFile.with_app?(it, root: cwd) }.map(&:name)
        end

        # Frontends have no Ruby code, so the isolation, folder and middleware rules skip them.
        def ruby_projects(plan, names)
          selected_projects(plan, names).reject { Boto::Templates.frontend?(it.template) }
        end

        def selected_projects(plan, names)
          plan.projects.select { names.nil? || names.include?(it.name) }
        end

        def client_problems(plan, names)
          sync = Frontend::ClientSync.new(root: cwd, solution: plan, err: err, document_for: @document_for)
          selected_projects(plan, names).select { Boto::Templates.frontend?(it.template) }
                                        .flat_map { Frontend::StaleClientCheck.new(project: it, sync: sync).problems }
        end

        def isolation_problems(plan, names)
          violations = Boto::Isolation.check(plan, root: cwd, projects: names)
          violations.any? ? [Boto::IsolationError.new(violations).message] : []
        end

        def requested_names(plan)
          raise Error, USAGE if argv.size > 1

          explicit = argv.first
          name = explicit || default_project
          return unless name

          verify_project(plan, name, explicit: explicit)
          [name]
        end

        def verify_project(plan, name, explicit:)
          plan.project(name)
        rescue KeyError
          raise Error, self.class.unknown_project_message(name, explicit: explicit)
        end

        def warn_monitor_url(plan, names)
          monitored_projects(plan, names).flat_map { monitor_url_warnings(plan, it) }.each { err.puts it }
        end

        def warn_loaded_folders(plan, names)
          ruby_projects(plan, names).flat_map { loaded_folder_warnings(it) }.each { err.puts it }
        end

        def warn_gateway_root(plan, names)
          selected_projects(plan, names).select { Boto::Templates.mounts_refs?(it.template) }
                                        .flat_map { gateway_root_warnings(plan, it) }
                                        .each { err.puts it }
        end

        def warn_booted_endpoints(plan, names)
          http_projects(plan, names).flat_map { booted_endpoint_warnings(plan, it) }.each { err.puts it }
        end

        def warn_memory_pub_sub(plan, names)
          http_projects(plan, names).flat_map { memory_pub_sub_warnings(plan, it) }.each { err.puts it }
        end

        def warn_sessions_lifetime(plan, names)
          http_projects(plan, names).flat_map { sessions_lifetime_warnings(plan, it) }.each { err.puts it }
        end

        def sessions_lifetime_warnings(plan, project)
          Warnings::SessionsLifetime.new(project: project.name, configuration: configuration_for(plan, project.name)).warnings
        end

        def warn_production_plugins(plan, names)
          http_projects(plan, names).flat_map { production_plugin_warnings(plan, it) }.each { err.puts it }
        end

        def production_plugin_warnings(plan, project)
          configuration = configuration_for(plan, project.name)
          [Warnings::MemoryRateLimit, Warnings::SignatureTolerance, Warnings::JwtClaims].flat_map do |warning|
            warning.new(project: project.name, configuration:).warnings
          end
        end

        def warn_database_outside_http(plan, names)
          selected_projects(plan, names).flat_map { database_outside_http_warnings(it) }.each { err.puts it }
        end

        def database_outside_http_warnings(project)
          Warnings::DatabaseOutsideHttp.new(project: project, dir: File.join(cwd, project.path)).warnings
        end

        def warn_project_lockfile(plan, names)
          selected_projects(plan, names).flat_map { project_lockfile_warnings(it) }.each { err.puts it }
        end

        def project_lockfile_warnings(project)
          Warnings::ProjectLockfile.new(project: project, dir: File.join(cwd, project.path)).warnings
        end

        def warn_sequel_usage(plan, names)
          ruby_projects(plan, names).flat_map { sequel_usage_warnings(it) }.each { err.puts it }
        end

        def sequel_usage_warnings(project)
          Warnings::SequelUsage.new(project: project, dir: File.join(cwd, project.path)).warnings
        end

        def warn_mysql_database(plan, names)
          selected_projects(plan, names).flat_map { mysql_database_warnings(it) }.each { err.puts it }
        end

        def mysql_database_warnings(project)
          Warnings::MysqlDatabase.new(project: project, dir: File.join(cwd, project.path)).warnings
        end

        # The DST warning is about the solution, so it prints once; the LocalTime one checks each selected project.
        def warn_time_zone(plan, names)
          dst = Warnings::TimeZoneDst.new(time_zone: plan.time_zone, database_time_zone: plan.database_time_zone)
          dst.warnings.each { err.puts it }
          selected_projects(plan, names).flat_map { local_time_warnings(plan, it) }.each { err.puts it }
        end

        def local_time_warnings(plan, project)
          Warnings::LocalTimeWithoutZone.new(project: project, dir: File.join(cwd, project.path),
                                             time_zone: plan.time_zone).warnings
        end

        def warn_nullable_required(plan, names)
          http_projects(plan, names).select { database_config?(it) }
                                    .flat_map { nullable_required_warnings(plan, it) }
                                    .each { err.puts it }
        end

        def database_config?(project)
          File.file?(File.join(cwd, project.path, DATABASE_CONFIG))
        end

        # Boots the project in development to reach its repositories and their database. A project that does not boot
        # (no database, no tables yet) gets no warning here: the boot reports it.
        def nullable_required_warnings(plan, project)
          boot = Boto::Boot.new(plan, root: cwd, warn_output: StringIO.new)
          boot.app(project.name, env_name: SCHEMA_ENV_NAME)
          Warnings::NullableRequiredField.new(repositories: repository_classes(project),
                                              database: project_database(project)).warnings
        rescue StandardError
          []
        ensure
          boot&.shutdown
        end

        def project_database(project)
          Boto::Database::Connections.for(Object.const_get(project.namespace_name))
        end

        # Repositories of the project's namespace. A class whose constant an earlier boot unloaded is left out.
        def repository_classes(project)
          prefix = "#{project.namespace_name}::"
          Boto::Repository.subclasses.select { current_constant?(it) && it.name.start_with?(prefix) }
        end

        def current_constant?(klass)
          klass.name && Object.const_defined?(klass.name) && Object.const_get(klass.name).equal?(klass)
        end

        def warn_credentials_key(plan, names)
          selected_projects(plan, names).flat_map { credentials_key_warnings(it) }.each { err.puts it }
        end

        def credentials_key_warnings(project)
          Warnings::CredentialsKey.new(project: project, root: cwd, env: env).warnings
        end

        def warn_env_fallback(plan, names)
          ruby_projects(plan, names).flat_map { env_fallback_warnings(plan, it) }.each { err.puts it }
        end

        # A project whose configuration does not evaluate is reported by GemCheck, so it has no warning here.
        def env_fallback_warnings(plan, project)
          keys = production_config(plan).configuration(project.name).fallback_keys
          Warnings::EnvFallback.new(path: File.join(project.path, CONFIG_FOLDER), keys:).warnings
        rescue StandardError
          []
        end

        # Only a project that declares :oidc boots for it: the providers are built at configure, with no HTTP yet.
        def warn_oidc(plan, names)
          selected_projects(plan, names).flat_map { oidc_warnings(plan, it) }.each { err.puts it }
        end

        def oidc_warnings(plan, project)
          Warnings::OidcOptions.new(project: project.name, plugin: oidc_plugin(plan, project)).warnings
        end

        # The boot runs in production, where the weakening rules are read; a project that does not boot has no plugin here.
        def oidc_plugin(plan, project)
          return unless configuration_for(plan, project.name)&.declared?(OIDC_PLUGIN)

          production_config(plan).with_app(project.name) do |app|
            app.plugins.find { it.class.plugin_name == OIDC_PLUGIN }
          end
        rescue StandardError
          nil # the boot itself reports a project that does not load
        end

        def warn_oidc_login_forms(plan, names)
          selected_projects(plan, names).select { Boto::Templates.web?(it.template) }
                                        .flat_map { oidc_login_form_warnings(plan, it) }
                                        .each { err.puts it }
        end

        def oidc_login_form_warnings(plan, project)
          source = Warnings::ViewSource.new(project_layout(project), dir: File.join(cwd, project.path))
          Warnings::OidcLoginForm.new(project: project.name, source: source,
                                      configuration: configuration_for(plan, project.name)).warnings
        end

        # Prints the storage warnings and returns the storage failures (the config/storage.yml rules of the proposal).
        def warn_storage(plan, names)
          audit = Warnings::StorageConfig::Audit.new(
            projects: selected_projects(plan, names), root: cwd, env: env, gems: Gemfiles::GemCheck.new(plan, root: cwd),
            configuration: ->(name, env_name) { configuration_for(plan, name, env_name: env_name) }
          )
          audit.warnings.each { err.puts it }
          audit.failures
        end

        # The configuration is read before the code loads: a second boot inside the first would load the constants twice.
        # boto/web is required only here: a solution without a web project may not have the gem.
        # Prints the web warnings and returns the web failures (a registry that does not build).
        def warn_web(plan, names)
          projects = selected_projects(plan, names).select { Boto::Templates.web?(it.template) }
          return [] if projects.empty?

          require "boto/web"
          projects.flat_map do |project|
            configuration = configuration_for(plan, project.name)
            with_loaded_namespace(plan, project.name) do |namespace|
              web = web_project(project, configuration:, namespace:)
              web.warnings.each { err.puts it }
              web.failures
            end
          end
        end

        # The kits come from the boot's own list (AppExtension), so the check and the app see the same kits.
        def web_project(project, configuration:, namespace:)
          layout = project_layout(project)
          Warnings::WebProject.new(project: project, dir: File.join(cwd, project.path), configuration:, namespace:,
                                   kits: Boto::Web::AppExtension::DEFAULT_KITS.call(layout))
        end

        # The namespace of the project as it loads (nil when it does not), inside the boot that the block needs.
        def with_loaded_namespace(plan, name)
          boot = Boto::Boot.new(plan, root: cwd, warn_output: StringIO.new)
          yield(load_namespace(boot, name))
        ensure
          boot&.shutdown
        end

        def load_namespace(boot, name)
          boot.load(name)
        rescue StandardError
          nil # the boot itself reports a project that does not load
        end

        def gateway_root_warnings(plan, project)
          Warnings::GatewayRoot.new(project: project.name, endpoints: endpoints_of(plan, project)).warnings
        end

        # One boot per project feeds every warning that reads the endpoint classes.
        def booted_endpoint_warnings(plan, project)
          endpoints = endpoints_of(plan, project)
          configuration = configuration_for(plan, project.name)
          Warnings::StreamPubSub.new(project: project.name, endpoints:, configuration:).warnings +
            Warnings::FormBodyCsrf.new(project: project.name, endpoints:, configuration:).warnings
        end

        def memory_pub_sub_warnings(plan, project)
          Warnings::MemoryPubSub.new(project: project.name,
                                     configuration: configuration_for(plan,
                                                                      project.name)).warnings
        end

        def endpoint_cookie_warnings(plan, project)
          endpoints = Warnings::CookieEndpoints.new(project: project, dir: File.join(cwd, project.path)).all
          Warnings::UndeclaredCookie.new(project: project.name, endpoints: endpoints).warnings +
            Warnings::EndpointCookieCsrf.new(project: project.name, endpoints: endpoints,
                                             configuration: configuration_for(plan, project.name)).warnings
        end

        # Boots the project in development to read its endpoints (routes and streams do not depend on production
        # secrets). A project that does not boot is reported by the boot itself, so it has no endpoints here.
        def endpoints_of(plan, project)
          boot = Boto::Boot.new(plan, root: cwd, warn_output: StringIO.new)
          boot.app(project.name, env_name: ROUTES_ENV_NAME).endpoints
        rescue StandardError
          []
        ensure
          boot&.shutdown
        end

        def loaded_folder_warnings(project)
          Warnings::LoadedFolders.new(project: project, layout: project_layout(project)).warnings
        end

        def project_layout(project)
          Boto::ProjectLayout.new(project, dir: File.join(cwd, project.path))
        end

        def monitor_url_warnings(plan, project)
          configuration = configuration_for(plan, project.name)
          Warnings::MonitorUrl.new(project: project.name, configuration:).warnings +
            Warnings::BrowserSample.new(project: project.name, configuration:).warnings
        end

        # The projects that can run :telemetry: the HTTP ones and the spas with a config/plugins.rb.
        def monitored_projects(plan, names)
          http_projects(plan, names) +
            selected_projects(plan, names).select { Frontend::AppFile.with_app?(it, root: cwd) }
        end

        def http_projects(plan, names)
          plan.projects.select do |project|
            Boto::Templates.http?(project.template) && (names.nil? || names.include?(project.name))
          end
        end

        # Boot's own warnings (skipped isolation, unloadable folders) go to a silent buffer: boto check prints its own.
        def configuration_for(plan, name, env_name: Gemfiles::GemCheck::PRODUCTION)
          return production_config(plan).configuration(name).config if env_name == Gemfiles::GemCheck::PRODUCTION

          Boto::Boot.new(plan, root: cwd, warn_output: StringIO.new).configuration(name, env_name: env_name)
        rescue StandardError
          nil # Gemfiles::GemCheck already reports a config that cannot be evaluated
        end

        # One per run: the production configuration of a project is read once, however many checks ask for it.
        def production_config(plan)
          @production_config ||= Workspace::ProductionConfig.new(plan, root: cwd, env: env)
        end

        def report_problems(problems)
          err.puts problems.join("\n\n")
          FAILURE
        end
      end
    end
  end
end
