# frozen_string_literal: true

module Boto
  module ManagementUi
    # One ServiceInfo per app the run serves. Behind a gateway a service's links and address go through the
    # gateway; without one they go to the service's own port.
    class ServiceList
      TYPE_GATEWAY = "gateway"
      TYPE_SPA = "spa"
      TYPE_SERVICE = "service"

      # frontend_check: asks a frontend's port whether it answers (HealthProbe.frontend by default).
      def initialize(context, frontend_check: HealthProbe.method(:frontend))
        @context = context
        @frontend_check = frontend_check
      end

      def entries
        solution_keys = Panel::EnvRows.solution_keys(first_env)
        @context.apps.map { |name, app| entry(name, app, solution_keys) } +
          frontend_names.map { |name| frontend_entry(name, solution_keys) }
      end

      private

      def entry(name, app, solution_keys)
        prefix, origin, via = placement(name)
        info = Panel::ServiceInfo.build(name, prefix, app, solution_keys, host: @context.host, origin: origin)
        info.with(port: @context.ports.fetch(name, app.port), type: type_of(name, app), via: via,
                  tabs: Tabs.service(app))
      end

      # The spas Vite serves have a port but no Boto::App: every project with a port runs as an app but them.
      def frontend_names = @context.ports.keys - @context.apps.keys

      # Only a spa with config/plugins.rb has a configuration (its env and plugins); the others show port and health.
      def frontend_entry(name, solution_keys)
        prefix, _origin, via = placement(name)
        port = @context.ports.fetch(name)
        configuration = @context.frontends[name]
        Panel::ServiceInfo.frontend(name, prefix, configuration, solution_keys, port: port,
                                                                                health: @frontend_check.call(port))
                          .with(type: TYPE_SPA, via: via, tabs: Tabs.frontend(configuration))
      end

      # [prefix, origin of the links, address behind a gateway or nil].
      def placement(name)
        gateway, prefix = mount_of(name)
        return ["", direct_address(name), nil] unless gateway

        address = GatewayView.address(@context.host, @context.ports[gateway], prefix)
        [prefix, address, address]
      end

      def mount_of(name)
        @context.gateways.each_key do |gateway|
          mount = GatewayView.mounts(@context.apps.fetch(gateway)).find { |target, _prefix, _app| target == name }
          return [gateway, mount[1]] if mount
        end
        nil
      end

      def direct_address(name) = GatewayView.address(@context.host, @context.ports[name])

      def type_of(name, app)
        return TYPE_GATEWAY if @context.gateways.key?(name)
        return TYPE_SPA if AppTraits.spa?(app)

        TYPE_SERVICE
      end

      def first_env = @context.apps.each_value.first&.env
    end
  end
end
