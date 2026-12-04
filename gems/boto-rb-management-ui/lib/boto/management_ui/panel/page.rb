# frozen_string_literal: true

module Boto
  module ManagementUi
    class Panel
      # Everything the panel shows, built on each request so the health checks run at page load.
      # base is the SCRIPT_NAME of the request, so links work behind a mount point.
      # title: the name in the top bar; main_tabs: the tabs the run has (Tabs.main); gateway_view: the gateway's
      # mount table, nil without a gateway.
      GATEWAY_TITLE = "gateway"

      Page = Data.define(:title, :gateway, :env_name, :host, :base, :solution_env, :services, :retention,
                         :main_tabs, :gateway_view, :paths) do
        # The gateway's own panel: it lists the services its plugin mounts.
        def self.build(gateway_app:, mounts:, env_name:, host:, base:, retention: MonitorSetup::DEFAULT_RETENTION,
                       paths: Panel::Paths.for(Panel::PATH))
          solution_keys = EnvRows.solution_keys(gateway_app.env)
          new(title: GATEWAY_TITLE, gateway: project_name(gateway_app.title), env_name: env_name, host: host,
              base: base, solution_env: EnvRows.solution(gateway_app.env), retention: retention, main_tabs: Tabs.main,
              gateway_view: nil, paths: paths,
              services: mounts.entries.map do |name, prefix, app|
                ServiceInfo.for_entry(name, prefix, app, solution_keys, host: host)
              end)
        end

        # A run's panel: every app of the run, and the gateway's table when there is one.
        def self.for_context(context:, env_name:, host:, base:, retention: MonitorSetup::DEFAULT_RETENTION,
                             paths: Panel::Paths.for(Panel::PATH))
          first_app = context.apps.each_value.first
          new(title: context.solution.name, gateway: context.gateways.keys.first, env_name: env_name, host: host,
              base: base, solution_env: EnvRows.solution(first_app&.env), retention: retention,
              services: ServiceList.new(context).entries, main_tabs: Tabs.main(context),
              gateway_view: GatewayView.new(context).entries, paths: paths)
        end

        # The namespace is the project name in CamelCase (Borda, LojaBorda); the panel shows the project name.
        def self.project_name(namespace)
          namespace.split("::").last.gsub(/([a-z\d])([A-Z])/, '\\1_\\2').downcase
        end

        # Absolute links (a service's own port, or the gateway address) are used as they are.
        def link(path) = path.start_with?("http") ? path : "#{base}#{path}"

        def production? = env_name == MonitorSetup::PRODUCTION

        def default_main = Tabs.default_main(main_tabs)

        # The subtabs per service, for the monitor script: only the services that list theirs.
        def subtabs = services.to_h { |service| [service.name, service.tabs] }.compact

        # Frontends are listed but are not services: the summary counts only the backends.
        def service_count = services.count { |service| !service.frontend? }

        def ready_count = services.count(&:ready?)

        def failing_count = services.count(&:failing?)

        def route_count = services.sum { |service| service.routes.size }
      end
    end
  end
end
