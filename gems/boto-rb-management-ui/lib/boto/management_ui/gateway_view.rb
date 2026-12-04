# frozen_string_literal: true

module Boto
  module ManagementUi
    # The mount table of the run's first gateway: one entry per service or frontend it mounts.
    class GatewayView
      Entry = Data.define(:prefix, :kind, :target, :port, :address, :health)

      SERVICE_KIND = :service
      SPA_KIND = :spa

      # frontend_check: asks a frontend's port whether it answers (HealthProbe.frontend by default).
      def initialize(context, frontend_check: HealthProbe.method(:frontend))
        @context = context
        @frontend_check = frontend_check
      end

      # The address of a path behind a gateway (or of a service's own port, with no prefix).
      def self.address(host, port, path = "") = "http://#{host}:#{port}#{path}"

      # [name, prefix, app] of the mounts the gateway plugin of an app holds; [] when the app has no gateway plugin.
      def self.mounts(app)
        plugin = AppTraits.gateway_plugin(app)
        plugin ? plugin.mounts.entries : []
      end

      # nil without a gateway: the panel has no Gateway tab then.
      def entries
        gateway = @context.gateways.keys.first
        return nil unless gateway

        self.class.mounts(@context.apps.fetch(gateway)).map do |target, prefix, app|
          entry(gateway, target, prefix, app)
        end
      end

      private

      def entry(gateway, target, prefix, app)
        port = @context.ports[target]
        Entry.new(prefix: prefix, kind: kind(app), target: target, port: port,
                  address: self.class.address(@context.host, @context.ports[gateway], prefix),
                  health: health(app, port))
      end

      def kind(app)
        app.respond_to?(:frontend?) && app.frontend? ? SPA_KIND : SERVICE_KIND
      end

      def health(app, port)
        return @frontend_check.call(port) if kind(app) == SPA_KIND

        HealthProbe.check(app, host: @context.host)
      end
    end
  end
end
