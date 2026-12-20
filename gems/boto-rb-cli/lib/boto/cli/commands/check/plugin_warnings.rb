# frozen_string_literal: true

module Boto
  module CLI
    module Commands
      class Check < Command
        # Warnings about the plugins a project declares, read from its production configuration.
        class PluginWarnings
          OIDC_PLUGIN = :oidc

          def initialize(scope)
            @scope = scope
          end

          # Telemetry sends to the monitor, so every project that can run it needs the URL.
          def monitor_url
            (@scope.http_projects + @scope.site_apps).flat_map { monitor_url_warnings(it) }
          end

          def memory_pub_sub
            @scope.http_projects.flat_map { memory_pub_sub_warnings(it) }
          end

          def sessions_lifetime
            @scope.http_projects.flat_map { sessions_lifetime_warnings(it) }
          end

          def production
            @scope.http_projects.flat_map { production_plugin_warnings(it) }
          end

          # Only a project that declares :oidc boots for it: the providers are built at configure, with no HTTP yet.
          def oidc
            @scope.projects.flat_map { oidc_warnings(it) }
          end

          private

          def monitor_url_warnings(project)
            configuration = @scope.configuration(project.name)
            Warnings::MonitorUrl.new(project: project.name, configuration:).warnings +
              Warnings::BrowserSample.new(project: project.name, configuration:).warnings
          end

          def memory_pub_sub_warnings(project)
            configuration = @scope.configuration(project.name)
            Warnings::MemoryPubSub.new(project: project.name, configuration:).warnings
          end

          def sessions_lifetime_warnings(project)
            configuration = @scope.configuration(project.name)
            Warnings::SessionsLifetime.new(project: project.name, configuration:).warnings
          end

          def production_plugin_warnings(project)
            configuration = @scope.configuration(project.name)
            [Warnings::MemoryRateLimit, Warnings::SignatureTolerance, Warnings::JwtClaims].flat_map do |warning|
              warning.new(project: project.name, configuration:).warnings
            end
          end

          def oidc_warnings(project)
            Warnings::OidcOptions.new(project: project.name, plugin: oidc_plugin(project)).warnings
          end

          # The boot runs in production, where the weakening rules are read; a project that does not boot has no plugin.
          def oidc_plugin(project)
            return unless @scope.configuration(project.name)&.declared?(OIDC_PLUGIN)

            @scope.production_config.with_app(project.name) do |app|
              app.plugins.find { it.class.plugin_name == OIDC_PLUGIN }
            end
          rescue StandardError
            nil # the boot itself reports a project that does not load
          end
        end
      end
    end
  end
end
