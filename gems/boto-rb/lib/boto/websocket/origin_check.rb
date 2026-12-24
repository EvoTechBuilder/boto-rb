# frozen_string_literal: true

require "rack/request"
require "uri"

module Boto
  module WebSocket
    # Refuses cross-site WebSocket handshakes: a browser sends cookies and no CORS check applies to them.
    class OriginCheck
      ORIGIN_HEADER = "HTTP_ORIGIN"
      DETAIL = "cross-site request"

      def initialize(origins)
        @origins = origins.freeze
      end

      def check!(env)
        origin = env[ORIGIN_HEADER]
        return if origin.nil?
        raise Error::Forbidden, DETAIL unless allowed?(origin, env)

        nil
      end

      private

      def allowed?(origin, env)
        normalized = normalize(origin)
        return false if normalized.nil?

        normalized == normalize(Rack::Request.new(env).base_url) || @origins.include?(normalized)
      end

      # Only scheme://host[:port] counts; "null", paths, userinfo and malformed values give nil.
      def normalize(url)
        uri = URI.parse(url)
        return unless uri.scheme && uri.host && uri.path.empty? && uri.query.nil? && uri.userinfo.nil?

        port = uri.port == uri.default_port ? nil : ":#{uri.port}"
        "#{uri.scheme}://#{uri.host}#{port}".downcase
      rescue URI::InvalidURIError
        nil
      end
    end
  end
end
