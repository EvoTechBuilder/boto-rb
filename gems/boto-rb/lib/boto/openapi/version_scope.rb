# frozen_string_literal: true

module Boto
  module OpenAPI
    # The endpoints one document describes: every endpoint for the complete document, or the endpoints of one
    # API version plus the unversioned ones. Paths keep their /vN prefix in every document, as the app serves them.
    class VersionScope
      UNKNOWN_MESSAGE = "openapi: unknown api_version %<name>s"

      attr_reader :version

      # name: the version to describe (:v2), or nil for the complete document.
      def initialize(app, name)
        @app = app
        @version = name && find_version!(name)
      end

      # nil for the complete document.
      def label = @version&.name&.to_s

      def endpoints
        @app.endpoints.select { |endpoint| included?(endpoint) }
      end

      # The [verb, path] the endpoint is documented at.
      def route_for(endpoint) = @app.route_for(endpoint)

      private

      def included?(endpoint)
        return true unless @version

        owner = @app.api_version_for(endpoint)
        owner.nil? || owner == @version
      end

      def find_version!(name)
        @app.api_versions.find { |version| version.name == name } or
          raise ArgumentError, format(UNKNOWN_MESSAGE, name: name.inspect)
      end
    end
  end
end
