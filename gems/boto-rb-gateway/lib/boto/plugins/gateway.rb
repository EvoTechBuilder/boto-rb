# frozen_string_literal: true

require "rack/urlmap"

module Boto
  module Plugins
    # Mounts the referenced HTTP services under their prefixes in development, so one port serves the solution.
    # Runs before routing: a path no prefix claims falls through to the gateway's own endpoints. GET / is answered
    # first, with the management ui link when the run sets BOTO_MANAGEMENT_URL.
    class Gateway < Boto::Plugin
      scope :global

      CASCADE_HEADER = "x-cascade"
      CASCADE_PASS = "pass"
      PRODUCTION = "production"

      attr_reader :mounts

      def attach(app)
        services, prefixes = production? ? [{}, {}] : [app.services, @prefixes]
        @mounts = Boto::Gateway::Routing::Mounts.new(services: services, prefixes: prefixes, frontends: app.frontends)
        @router = Rack::URLMap.new(@mounts.apps_by_prefix)
      end

      def call(env, app)
        return @home.call(env) if Boto::Gateway::Home.request?(env)

        response = @router.call(env)
        cascade?(response) ? app.call(env) : response
      end

      private

      def configure(prefixes: {})
        @prefixes = validate_prefixes(prefixes)
        @home = Boto::Gateway::Home.new(management_url: management_url)
      end

      # In production each service is its own deploy and the ingress routes: the gateway mounts nothing.
      def production? = env_name == PRODUCTION

      def management_url = env && env[Boto::Gateway::Home::MANAGEMENT_URL_VARIABLE]

      def validate_prefixes(prefixes)
        return prefixes if prefixes.is_a?(Hash)

        raise ArgumentError, "gateway: prefixes must be a Hash of service name to prefix, got #{prefixes.inspect}"
      end

      # URLMap answers 404 with x-cascade: pass when no prefix matches; that is the only case that goes to the gateway.
      def cascade?(response)
        response[1][CASCADE_HEADER] == CASCADE_PASS
      end
    end
  end
end
