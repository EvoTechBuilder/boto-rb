# frozen_string_literal: true

module Boto
  module ManagementUi
    # One ServiceInfo per app the run serves. Behind a gateway a service's links and address go through the
    # gateway; without one they go to the service's own port.
    class ServiceList
      TYPE_GATEWAY = "gateway"
      TYPE_SPA = "spa"
      TYPE_SERVICE = "service"

      def initialize(context)
        @context = context
      end

      def entries
        solution_keys = Panel::EnvRows.solution_keys(first_env)
        @context.apps.map { |name, app| entry(name, app, solution_keys) }
      end

      private

      def entry(name, app, solution_keys)
        prefix, origin, via = placement(name)
        info = Panel::ServiceInfo.build(name, prefix, app, solution_keys, host: @context.host, origin: origin)
        info.with(port: @context.ports.fetch(name, app.port), type: type_of(name, app), via: via,
                  tabs: Tabs.service(app))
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
