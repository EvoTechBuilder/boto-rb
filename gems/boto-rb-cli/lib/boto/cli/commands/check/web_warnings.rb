# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings about the web projects: their login forms and their views, layout and components.
        class WebWarnings
          # warnings are printed in order; failures (a registry that does not build) make the check fail.
          Result = Data.define(:warnings, :failures)

          def initialize(scope)
            @scope = scope
          end

          def login_forms
            @scope.web_projects.flat_map { oidc_login_form_warnings(it) }
          end

          # The configuration is read before the code loads: a second boot inside the first would load the constants
          # twice. boto/web is required only here: a solution without a web project may not have the gem.
          def pages
            projects = @scope.web_projects
            return Result.new(warnings: [], failures: []) if projects.empty?

            require "boto/web"
            results = projects.map { page_result(it) }
            Result.new(warnings: results.flat_map(&:warnings), failures: results.flat_map(&:failures))
          end

          private

          def oidc_login_form_warnings(project)
            source = Warnings::ViewSource.new(@scope.layout(project), dir: @scope.dir(project))
            Warnings::OidcLoginForm.new(project: project.name, source: source,
                                        configuration: @scope.configuration(project.name)).warnings
          end

          def page_result(project)
            configuration = @scope.configuration(project.name)
            with_loaded_namespace(project.name) do |namespace|
              web = web_project(project, configuration:, namespace:)
              Result.new(warnings: web.warnings, failures: web.failures)
            end
          end

          # The kits come from the boot's own list (AppExtension), so the check and the app see the same kits.
          def web_project(project, configuration:, namespace:)
            kits = Boto::Web::AppExtension::DEFAULT_KITS.call(@scope.layout(project))
            Warnings::WebProject.new(project: project, dir: @scope.dir(project), configuration:, namespace:, kits:)
          end

          # The namespace of the project as it loads (nil when it does not), inside the boot that the block needs.
          def with_loaded_namespace(name)
            boot = @scope.silent_boot
            yield(load_namespace(boot, name))
          ensure
            boot&.shutdown
          end

          def load_namespace(boot, name)
            boot.load(name)
          rescue StandardError
            nil # the boot itself reports a project that does not load
          end
        end
      end
    end
  end
end
