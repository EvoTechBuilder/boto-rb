# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        SUMMARY = "Check that projects only use the projects they reference"
        USAGE = "Usage: boto check [project]"
        POSITION = 6

        # document_for: the OpenAPI source of the spa client check; nil uses the real boot (tests inject one).
        def initialize(argv, document_for: nil, **)
          super(argv, **)
          @document_for = document_for
        end

        def call
          plan = solution
          names = requested_names(plan)
          scope = Scope.new(plan:, names:, root: cwd, env:)
          failures = print_findings(scope)
          problems = problems(scope) + failures
          return report_problems(problems) if problems.any?

          count = (names || plan.projects).size
          out.puts "No isolation violations in #{count} #{count == 1 ? 'project' : 'projects'}"
          SUCCESS
        end

        private

        # The order of the groups is the order of the output, and each one boots the projects it needs in that order.
        # Returns the failures of the job, web and storage groups (the registry that does not build, the storage rules).
        def print_findings(scope)
          plugins = PluginWarnings.new(scope)
          jobs = JobWarnings.new(scope)
          endpoints = EndpointWarnings.new(scope)
          projects = ProjectWarnings.new(scope)
          config = ConfigWarnings.new(scope)
          models = ModelWarnings.new(scope)
          web = WebWarnings.new(scope)

          print_all(plugins.monitor_url)
          print_all(projects.loaded_folders)
          print_all(endpoints.gateway_root)
          print_all(endpoints.booted_endpoints)
          print_all(plugins.memory_pub_sub)
          print_all(plugins.sessions_lifetime)
          print_all(plugins.production)
          print_all(endpoints.cookies)
          print_all(projects.database_outside_http)
          print_all(projects.project_lockfile)
          print_all(projects.sequel_usage)
          print_all(projects.mysql_database)
          print_all(config.time_zone)
          print_all(models.nullable_required)
          print_all(config.credentials_key)
          print_all(config.env_fallback)
          print_all(plugins.oidc)
          print_all(jobs.pool)
          print_all(jobs.without_plugin)
          print_all(web.login_forms)
          pages = web.pages
          print_all(pages.warnings)
          audit = storage_audit(scope)
          print_all(audit.warnings)
          jobs.cross_project + pages.failures + audit.failures
        end

        def print_all(lines)
          lines.each { err.puts it }
        end

        def storage_audit(scope)
          Warnings::StorageConfig::Audit.new(
            projects: scope.projects, root: cwd, env: env, gems: Gemfiles::GemCheck.new(scope.plan, root: cwd),
            configuration: ->(name, env_name) { scope.configuration(name, env_name:) }
          )
        end

        def problems(scope)
          gems = Gemfiles::GemCheck.new(scope.plan, root: cwd)
          checked = scope.ruby_projects.map(&:name)
          isolation_problems(scope.plan, checked) + gems.gemfile_problems +
            gems.plugin_problems(checked + scope.site_apps.map(&:name)) + client_problems(scope) +
            Warnings::ViewLayer.for_projects(scope.projects, plan: scope.plan, root: cwd) +
            Warnings::MissingAsset.for_projects(scope.projects, root: cwd)
        end

        def client_problems(scope)
          sync = Frontend::ClientSync.new(root: cwd, solution: scope.plan, err: err, document_for: @document_for)
          scope.projects.select { Boto::Templates.frontend?(it.template) }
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

        def report_problems(problems)
          err.puts problems.join("\n\n")
          FAILURE
        end
      end
    end
  end
end
