# frozen_string_literal: true

require "cgi/escape"
require "json"
require "net/http"
require "uri"

module Boto
  module Gateway
    module Routing
      # Forwards a request to the Vite dev server of a frontend, path and query included, for development only.
      # With meta: (the content of the browser telemetry <meta>), the HTML the dev server sends gets that <meta>.
      class FrontendProxy
        OPEN_TIMEOUT = 2
        READ_TIMEOUT = 30
        UNAVAILABLE_STATUS = 502
        UNAVAILABLE_MESSAGE = "frontend unavailable"
        REDIRECT_STATUS = 308
        ROOT_PATH = "/"
        HTML_TYPE = "text/html"
        HEAD_END = %r{</head>}i
        META_NAME = "boto-telemetry"
        HOP_BY_HOP = %w[
          connection keep-alive proxy-authenticate proxy-authorization proxy-connection te trailer transfer-encoding
          upgrade
        ].freeze
        IGNORED_REQUEST_HEADERS = (HOP_BY_HOP + %w[host]).freeze
        # With the meta, Vite answers in full and uncompressed: a gzip body cannot take the tag, and a 304 would revive
        # a cached page without it. Development only, on loopback, so the lost caching costs nothing.
        IGNORED_WITH_META = (IGNORED_REQUEST_HEADERS + %w[accept-encoding if-none-match if-modified-since]).freeze
        ETAG = "etag"
        CONTENT_ENV_KEYS = %w[CONTENT_TYPE CONTENT_LENGTH].freeze
        UNAVAILABLE_ERRORS = [SystemCallError, SocketError, Timeout::Error, EOFError].freeze

        def initialize(url, meta: nil)
          @url = url
          @uri = URI(url)
          @meta_tag = meta && meta_tag(meta)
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
          path = "#{env["SCRIPT_NAME"]}#{env["PATH_INFO"]}"
          query = env["QUERY_STRING"].to_s
          query.empty? ? path : "#{path}?#{query}"
        end

        def request_headers(env)
          env.each_with_object({}) do |(key, value), headers|
            name = http_header_name(key)
            headers[name] = value if name && !ignored_request_headers.include?(name.downcase)
          end
        end

        def ignored_request_headers = @meta_tag ? IGNORED_WITH_META : IGNORED_REQUEST_HEADERS

        def http_header_name(key)
          return key.delete_prefix("HTTP_").split("_").map(&:capitalize).join("-") if key.start_with?("HTTP_")
          return key.split("_").map(&:capitalize).join("-") if CONTENT_ENV_KEYS.include?(key)

          nil
        end

        def rack_response(response)
          body = page_body(response)
          headers = response_headers(response)
          # The page changed, so Vite's etag no longer matches it: a 304 could revive a copy without the tag.
          headers.delete(ETAG) unless body.equal?(response.body)
          headers["content-length"] = body.bytesize.to_s if body
          [response.code.to_i, headers, [body.to_s]]
        end

        # Only uncompressed HTML takes the tag: a compressed body is not text.
        def page_body(response)
          body = response.body
          return body unless @meta_tag && body && response.content_type == HTML_TYPE &&
                             !response.key?("content-encoding")

          body.sub(HEAD_END) { |head_end| "#{@meta_tag}#{head_end}" }
        end

        def meta_tag(content)
          %(<meta name="#{META_NAME}" content="#{CGI.escapeHTML(content)}">).b
        end

        # Content-Length is dropped: Net::HTTP may have decoded the body, so the length is recomputed above.
        def response_headers(response)
          response.each_key.with_object({}) do |name, headers|
            next if HOP_BY_HOP.include?(name) || name == "content-length"

            headers[name] = response.get_fields(name).join("\n")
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
