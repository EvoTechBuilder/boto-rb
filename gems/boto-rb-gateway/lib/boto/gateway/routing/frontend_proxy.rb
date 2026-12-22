# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Boto
  module Gateway
    module Routing
      # Forwards a request to the Vite dev server of a frontend, path and query included, for development only.
      class FrontendProxy
        OPEN_TIMEOUT = 2
        READ_TIMEOUT = 30
        UNAVAILABLE_STATUS = 502
        UNAVAILABLE_MESSAGE = "frontend unavailable"
        REDIRECT_STATUS = 308
        ROOT_PATH = "/"
        HOP_BY_HOP = %w[
          connection keep-alive proxy-authenticate proxy-authorization proxy-connection te trailer transfer-encoding
          upgrade
        ].freeze
        IGNORED_REQUEST_HEADERS = (HOP_BY_HOP + %w[host]).freeze
        CONTENT_ENV_KEYS = %w[CONTENT_TYPE CONTENT_LENGTH].freeze
        UNAVAILABLE_ERRORS = [SystemCallError, SocketError, Timeout::Error, EOFError].freeze

        def initialize(url)
          @url = url
          @uri = URI(url)
        end

        # The management ui lists a mount that answers this as a frontend, without asking for its class.
        def frontend? = true

        def call(env)
          return slash_redirect(env) if env["PATH_INFO"].to_s.empty?

          rack_response(forward(env))
        rescue *UNAVAILABLE_ERRORS
          unavailable_response
        end

        private

        # Vite's base is "/<name>/": without the slash, its relative asset links would resolve outside the frontend.
        def slash_redirect(env)
          [REDIRECT_STATUS, { "location" => request_path(env.merge("PATH_INFO" => ROOT_PATH)) }, []]
        end

        def forward(env)
          Net::HTTP.start(@uri.host, @uri.port, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
            http.request(build_request(env))
          end
        end

        def build_request(env)
          method = env["REQUEST_METHOD"]
          request = Net::HTTPGenericRequest.new(method, true, method != "HEAD", request_path(env), request_headers(env))
          body = env["rack.input"]&.read
          request.body = body unless body.nil? || body.empty?
          request
        end

        def request_path(env)
          path = "#{env['SCRIPT_NAME']}#{env['PATH_INFO']}"
          query = env["QUERY_STRING"].to_s
          query.empty? ? path : "#{path}?#{query}"
        end

        def request_headers(env)
          env.each_with_object({}) do |(key, value), headers|
            name = http_header_name(key)
            headers[name] = value if name && !IGNORED_REQUEST_HEADERS.include?(name.downcase)
          end
        end

        def http_header_name(key)
          return key.delete_prefix("HTTP_").split("_").map(&:capitalize).join("-") if key.start_with?("HTTP_")
          return key.split("_").map(&:capitalize).join("-") if CONTENT_ENV_KEYS.include?(key)

          nil
        end

        # Content-Length is recomputed: Net::HTTP may have decoded the body, so the length can differ.
        def rack_response(response)
          body = response.body
          headers = response_headers(response)
          headers["content-length"] = body.bytesize.to_s if body
          [response.code.to_i, headers, [body.to_s]]
        end

        def response_headers(response)
          response.each_key.with_object({}) do |name, headers|
            next if HOP_BY_HOP.include?(name) || name == "content-length"

            # Rack 3 takes a repeated header as an Array: a newline in the value cuts the response in the server.
            fields = response.get_fields(name)
            headers[name] = fields.one? ? fields.first : fields
          end
        end

        def unavailable_response
          body = JSON.generate(error: UNAVAILABLE_MESSAGE, url: @url)
          [UNAVAILABLE_STATUS, { "content-type" => "application/json", "content-length" => body.bytesize.to_s }, [body]]
        end
      end
    end
  end
end
