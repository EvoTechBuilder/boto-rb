# frozen_string_literal: true

module Boto
  module OAuth2
    # The only way this gem reaches a provider: Async::HTTP with a timeout, a body limit and a host allowlist.
    class HttpClient
      DEFAULT_TIMEOUT = 5
      DEFAULT_MAX_RESPONSE_SIZE = 1_048_576
      DEVELOPMENT_ENVS = %w[development test].freeze
      LOCAL_HOSTS = %w[localhost 127.0.0.1].freeze
      HTTP_SCHEME = "http"
      HTTPS_SCHEME = "https"
      CONTENT_TYPE = "content-type"
      CONTENT_LENGTH = "content-length"
      JSON_TYPE = "application/json"
      FORM_TYPE = "application/x-www-form-urlencoded"
      TIMEOUT_MESSAGE = "provider call timed out"
      SIZE_MESSAGE = "provider response is larger than the allowed size"
      DEFAULT_CLIENT_FACTORY = lambda do |uri|
        Async::HTTP::Client.new(Async::HTTP::Endpoint.parse(uri.to_s))
      end

      Response = Data.define(:status, :headers, :body)

      # env_name defaults to nil, which is not development, so http is refused unless allow_http says otherwise.
      # allow_http: nil keeps the default (http only to localhost, in development and test);
      # true allows http to any host.
      def initialize(hosts:, env_name: nil, timeout: DEFAULT_TIMEOUT, max_response_size: DEFAULT_MAX_RESPONSE_SIZE,
                     allow_http: nil, client_factory: DEFAULT_CLIENT_FACTORY)
        @hosts = hosts.map(&:to_s).freeze
        @env_name = env_name&.to_s
        @timeout = timeout
        @max_response_size = max_response_size
        @allow_http = allow_http
        @client_factory = client_factory
      end

      def get(url, headers: {})
        perform(url, :get, headers, nil)
      end

      def post(url, form:, headers: {})
        perform(url, :post, headers.merge(CONTENT_TYPE => FORM_TYPE), URI.encode_www_form(form))
      end

      # The rule check_destination! applies, asked at boot so a URL the client would refuse fails there.
      def allows_scheme?(uri)
        uri.scheme == HTTPS_SCHEME || insecure_allowed?(uri)
      end

      private

      # The checks run before Sync, so a refused URL never opens a connection.
      def perform(url, method, headers, body)
        uri = URI(url)
        check_destination!(uri)
        Sync { exchange(uri, method, headers, body) }
      end

      def check_destination!(uri)
        raise HostNotAllowed, "host #{uri.host} is not in the provider's hosts" unless @hosts.include?(uri.host)
        raise InsecureUrl, "url must use https" unless allows_scheme?(uri)
      end

      def insecure_allowed?(uri)
        return false unless uri.scheme == HTTP_SCHEME
        return @allow_http unless @allow_http.nil?

        DEVELOPMENT_ENVS.include?(@env_name) && LOCAL_HOSTS.include?(uri.host)
      end

      def exchange(uri, method, headers, body)
        client = @client_factory.call(uri)
        Async::Task.current.with_timeout(@timeout, Timeout, TIMEOUT_MESSAGE) do
          build_response(client.public_send(method, uri.request_uri, headers, body))
        end
      ensure
        client&.close
      end

      def build_response(response)
        raw = read_body(response)
        Response.new(status: response.status, headers: response.headers.to_h,
                     body: decode(raw, response.headers[CONTENT_TYPE]))
      end

      # Streams the body so a response without content-length still stops at the limit.
      def read_body(response)
        raise ResponseTooLarge, SIZE_MESSAGE if response.headers[CONTENT_LENGTH].to_i > @max_response_size

        buffer = String.new(encoding: Encoding::BINARY)
        response.body&.each { |chunk| append_chunk(buffer, chunk) }
        buffer.force_encoding(Encoding::UTF_8)
      end

      def append_chunk(buffer, chunk)
        buffer << chunk.b
        raise ResponseTooLarge, SIZE_MESSAGE if buffer.bytesize > @max_response_size
      end

      def decode(raw, content_type)
        type = media_type(content_type)
        return JSON.parse(raw) if json?(type)
        return URI.decode_www_form(raw).to_h if type == FORM_TYPE

        raw
      rescue JSON::ParserError, ArgumentError
        # cause: nil keeps the parser's message, which quotes the body, out of the error chain.
        raise(InvalidBody.new("provider sent a malformed #{type} body"), cause: nil)
      end

      def media_type(content_type)
        content_type.to_s.split(";", 2).first.to_s.strip.downcase
      end

      def json?(type)
        type == JSON_TYPE || type.end_with?("+json")
      end
    end
  end
end
