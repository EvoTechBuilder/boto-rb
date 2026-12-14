# frozen_string_literal: true

require "rack/files"
require "rack/request"
require "rack/utils"

module Boto
  module Storage
    # Rack app for the services without a signed_url. It serves a GET or HEAD whose signature checks out and has
    # not expired. Anything else gets the same bare 404, so nothing reveals whether a file exists.
    class FileServer
      SERVED_METHODS = %w[GET HEAD].freeze
      FILES_ROOT = "/"
      QUERY_ERRORS = [Rack::Utils::ParameterTypeError, Rack::Utils::InvalidParameterError].freeze
      REQUEST_METHOD = "REQUEST_METHOD"
      PATH_INFO = "PATH_INFO"
      QUERY_STRING = "QUERY_STRING"
      HEAD = "HEAD"

      def initialize(signed_url:, lookup:)
        @signed_url = signed_url
        @lookup = lookup
        @prefix = "#{signed_url.path}/"
        @files = Rack::Files.new(FILES_ROOT)
      end

      def call(env)
        return not_found unless SERVED_METHODS.include?(env[REQUEST_METHOD])

        service_name, key = locate(env[PATH_INFO].to_s)
        return not_found unless service_name

        grant = @signed_url.verify(service_name:, key:, params: query_params(env))
        return not_found unless grant

        serve(service_name, key, grant, env)
      rescue NotFound, UnknownService, Errno::ENOENT
        not_found
      end

      private

      def locate(path_info)
        return unless path_info.start_with?(@prefix)

        service_name, key = path_info.delete_prefix(@prefix).split("/", 2)
        [service_name, key] if key && valid_key?(key)
      end

      def valid_key?(key)
        Key.validate!(key)
        true
      rescue InvalidKey
        false
      end

      def query_params(env)
        Rack::Utils.parse_query(env[QUERY_STRING].to_s)
      rescue *QUERY_ERRORS
        {}
      end

      def serve(service_name, key, grant, env)
        service = @lookup.call(service_name)
        return not_found unless service

        io = service.open(key)
        return serve_file(io, key, grant, env) if io.respond_to?(:path)

        serve_stream(io, key, grant, env)
      end

      # Rack::Files does Range and HEAD; the IO is closed here because it only gave us its path.
      def serve_file(file, key, grant, env)
        path = file.path
        file.close
        status, headers, body = @files.serving(Rack::Request.new(env), path)
        [status, headers.merge(Headers.build(grant:, key:)), body]
      end

      def serve_stream(io, key, grant, env)
        headers = Headers.build(grant:, key:)
        headers["content-length"] = io.size.to_s if io.respond_to?(:size)
        return [200, headers, Stream.new(io)] unless env[REQUEST_METHOD] == HEAD

        io.close
        [200, headers, []]
      end

      def not_found = [404, { "content-length" => "0" }, []]
    end
  end
end
