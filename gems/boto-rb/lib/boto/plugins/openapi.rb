# frozen_string_literal: true

module Boto
  module Plugins
    # Serves the project's OpenAPI documents in every environment: the complete one at `path:`, and one per API
    # version next to it (/openapi/v2.json). It runs before routing, so the documents need no endpoint and can
    # sit behind :auth.
    class OpenAPI < Boto::Plugin
      scope :global

      GET = "GET"
      HEAD = "HEAD"
      SERVED_METHODS = [GET, HEAD].freeze
      OK = 200
      JSON_TYPE = "application/json"
      AUTH_PLUGIN = :auth
      PATH_PREFIX = "/"
      DEFAULT_PATH = "/openapi.json"
      DEFAULT_VERSION = "0.0.0"
      NO_DOCUMENTS = [].freeze

      attr_reader :path

      # The plugin name would be :open_api from the class name, so it is set by hand.
      def self.plugin_name = :openapi

      def auth? = @auth_required

      # The :auth instance protecting the documents, or nil. Other plugins answer through it too.
      def guard = @auth

      # The title in the documents: the configured one, or the project's namespace name.
      def title = @title || @app&.title

      # name, path and deprecated of each document, newest version first and the complete one last.
      def documents = @documents ? @documents.listing : NO_DOCUMENTS

      # Generated once, here: every response hands out the same frozen string.
      def attach(app)
        @app = app
        @auth = app.plugins.find { |plugin| plugin.class.plugin_name == AUTH_PLUGIN } if auth?
        @documents = Boto::OpenAPI::Documents.new(
          app, path: @path, title: title, version: @version, description: @description
        )
        check_no_endpoint_on_path!(app)
      end

      def call(env, app)
        return app.call(env) unless serves?(env)

        @auth ? @auth.call(env, @responder) : @responder.call(env)
      end

      private

      def configure(path: DEFAULT_PATH, version: DEFAULT_VERSION, auth: true, title: nil, description: nil)
        @path = validate_path(path)
        @version = validate_version(version)
        @auth_required = validate_auth(auth)
        @title = validate_title(title)
        @description = validate_description(description)
        @responder = lambda do |env|
          [OK, { "content-type" => JSON_TYPE }, [document_for(env).prefixed.json_for(env["SCRIPT_NAME"])]]
        end
      end

      def validate_path(path)
        return path if path.is_a?(String) && path.start_with?(PATH_PREFIX)

        raise ArgumentError, "openapi: path must be a String starting with \"/\", got #{path.inspect}"
      end

      def validate_version(version)
        return version if version.is_a?(String)

        raise ArgumentError, "openapi: version must be a String, got #{version.inspect}"
      end

      def validate_auth(auth)
        return auth if [true, false].include?(auth)

        raise ArgumentError, "openapi: auth must be true or false, got #{auth.inspect}"
      end

      def validate_title(title)
        return title if title.nil? || (title.is_a?(String) && !title.strip.empty?)

        raise ArgumentError, "openapi: title must be a non-blank String or nil, got #{title.inspect}"
      end

      def validate_description(description)
        return description if description.nil? || description.is_a?(String)

        raise ArgumentError, "openapi: description must be a String or nil, got #{description.inspect}"
      end

      def check_no_endpoint_on_path!(app)
        conflict = app.endpoints.find { |endpoint| served_route?(app.route_for(endpoint)) }
        return if conflict.nil?

        _verb, path = app.route_for(conflict)
        raise ArgumentError, "openapi: #{conflict.name} uses GET #{path}, which the plugin already serves"
      end

      def served_route?(route)
        verb, path = route
        verb == GET && !@documents.find(path).nil?
      end

      def serves?(env)
        SERVED_METHODS.include?(env["REQUEST_METHOD"]) && !document_for(env).nil?
      end

      def document_for(env)
        @documents.find(env["PATH_INFO"])
      end
    end
  end
end
