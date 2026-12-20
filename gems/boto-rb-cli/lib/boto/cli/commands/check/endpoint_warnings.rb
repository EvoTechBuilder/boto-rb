# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings about the endpoints of a project: the gateway root, streams, forms and cookies.
        class EndpointWarnings
          # The routes do not depend on production secrets, so the app boots as in development (as in openapi).
          ROUTES_ENV_NAME = "development"

          def initialize(scope)
            @scope = scope
          end

          def gateway_root
            @scope.projects.select { Boto::Templates.mounts_refs?(it.template) }.flat_map { gateway_root_warnings(it) }
          end

          # One boot per project feeds every warning that reads the endpoint classes.
          def booted_endpoints
            @scope.http_projects.flat_map { booted_endpoint_warnings(it) }
          end

          def cookies
            @scope.http_projects.flat_map { endpoint_cookie_warnings(it) }
          end

          private

          def gateway_root_warnings(project)
            Warnings::GatewayRoot.new(project: project.name, endpoints: endpoints_of(project)).warnings
          end

          def booted_endpoint_warnings(project)
            endpoints = endpoints_of(project)
            configuration = @scope.configuration(project.name)
            Warnings::StreamPubSub.new(project: project.name, endpoints:, configuration:).warnings +
              Warnings::FormBodyCsrf.new(project: project.name, endpoints:, configuration:).warnings
          end

          def endpoint_cookie_warnings(project)
            endpoints = Warnings::CookieEndpoints.new(project: project, dir: @scope.dir(project)).all
            Warnings::UndeclaredCookie.new(project: project.name, endpoints: endpoints).warnings +
              Warnings::EndpointCookieCsrf.new(project: project.name, endpoints: endpoints,
                                               configuration: @scope.configuration(project.name)).warnings
          end

          # Boots the project in development to read its endpoints (routes and streams do not depend on production
          # secrets). A project that does not boot is reported by the boot itself, so it has no endpoints here.
          def endpoints_of(project)
            boot = @scope.silent_boot
            boot.app(project.name, env_name: ROUTES_ENV_NAME).endpoints
          rescue StandardError
            []
          ensure
            boot&.shutdown
          end
        end
      end
    end
  end
end
