# frozen_string_literal: true

module Boto
  module OpenAPI
    # The endpoints one document describes: every endpoint for the complete document, or the endpoints of one
    # API version plus the unversioned ones. Inside a version document the /vN prefix is dropped from the paths.
    class VersionScope
      ROOT_PATH = "/"
      UNKNOWN_MESSAGE = "openapi: unknown api_version %<name>s"

      attr_reader :version

      # name: the version to describe (:v2), or nil for the complete document.
      def initialize(app, name)
        @app = app
        @version = name && find_version!(name)
      end

      # nil for the complete document.
      def label = @version&.name&.to_s

      # The server path of a version document, nil for the complete one.
      def prefix = @version && "/#{@version.name}"

      def endpoints
        @app.endpoints.select { |endpoint| included?(endpoint) }
      end

      # The [verb, path] the endpoint is documented at.
      def route_for(endpoint)
        verb, path = @app.route_for(endpoint)
        return [verb, path] unless @version && @app.api_version_for(endpoint)

        [verb, unprefixed(path)]
      end

      private

      def included?(endpoint)
        return true unless @version

        owner = @app.api_version_for(endpoint)
        owner.nil? || owner == @version
      end

      def unprefixed(path)
        rest = path.delete_prefix(prefix)
        rest.empty? ? ROOT_PATH : rest
      end

      def find_version!(name)
        @app.api_versions.find { |version| version.name == name } or
          raise ArgumentError, format(UNKNOWN_MESSAGE, name: name.inspect)
      end
    end
  end
end
