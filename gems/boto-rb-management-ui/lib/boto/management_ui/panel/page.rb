# frozen_string_literal: true

module Boto
  module ManagementUi
    class Panel
      # Everything the panel shows, built on each request so the health checks run at page load.
      # base is the SCRIPT_NAME of the request, so links work behind a mount point.
      Page = Data.define(:gateway, :env_name, :host, :base, :solution_env, :services, :retention) do
        def self.build(gateway_app:, mounts:, env_name:, host:, base:, retention: MonitorSetup::DEFAULT_RETENTION)
          solution_keys = EnvRows.solution_keys(gateway_app.env)
          new(gateway: project_name(gateway_app.title), env_name: env_name, host: host, base: base,
              solution_env: EnvRows.solution(gateway_app.env), retention: retention,
              services: mounts.entries.map do |name, prefix, app|
                ServiceInfo.for_entry(name, prefix, app, solution_keys, host: host)
              end)
        end

        # The namespace is the project name in CamelCase (Borda, LojaBorda); the panel shows the project name.
        def self.project_name(namespace)
          namespace.split("::").last.gsub(/([a-z\d])([A-Z])/, '\\1_\\2').downcase
        end

        def link(path) = "#{base}#{path}"

        def production? = env_name == MonitorSetup::PRODUCTION

        # Frontends are listed but are not services: the summary counts only the backends.
        def service_count = services.count { |service| !service.frontend? }

        def ready_count = services.count(&:ready?)

        def failing_count = services.count(&:failing?)

        def route_count = services.sum { |service| service.routes.size }
      end
    end
  end
end
