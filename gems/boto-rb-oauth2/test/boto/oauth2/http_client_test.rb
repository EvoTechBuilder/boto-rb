# frozen_string_literal: true

require "test_helper"
require "socket"

module Boto
  module OAuth2
    class HttpClientTest < Minitest::Test
      HOST = "127.0.0.1"

      # Body without content-length, so the client has to stop the stream itself.
      class ChunkedBody < Protocol::HTTP::Body::Readable
        def initialize(chunks)
          super()
          @chunks = chunks
        end

        def read = @chunks.shift
      end

      def test_host_outside_the_list_is_refused_without_connecting
        calls = []
        client = HttpClient.new(hosts: ["api.example.com"], env_name: "production", client_factory: recorder(calls))

        assert_raises(HostNotAllowed) { client.get("https://evil.example/private") }
        assert_empty calls
      end

      def test_http_is_refused_outside_development_and_test
        calls = []
        client = HttpClient.new(hosts: [HOST], env_name: "production", client_factory: recorder(calls))

        assert_raises(InsecureUrl) { client.get("http://#{HOST}:9/") }
        assert_empty calls
      end

      def test_http_is_refused_for_a_host_that_is_not_local_in_development
        calls = []
        client = HttpClient.new(hosts: ["api.example.com"], env_name: "development", client_factory: recorder(calls))

        assert_raises(InsecureUrl) { client.get("http://api.example.com/x") }
        assert_empty calls
      end

      def test_response_over_the_limit_raises
        app = ->(_request) { Protocol::HTTP::Response[200, {}, ["x" * 2048]] }

        with_server(app) do |base|
          client = HttpClient.new(hosts: [HOST], env_name: "test", max_response_size: 1024)
          assert_raises(ResponseTooLarge) { client.get("#{base}/big") }
        end
      end

      def test_streamed_body_over_the_limit_raises
        app = ->(_request) { Protocol::HTTP::Response[200, {}, ChunkedBody.new(["x" * 600, "y" * 600])] }

        with_server(app) do |base|
          client = HttpClient.new(hosts: [HOST], env_name: "test", max_response_size: 1024)
          assert_raises(ResponseTooLarge) { client.get("#{base}/stream") }
        end
      end

      def test_slow_provider_raises_timeout
        app = lambda do |_request|
          sleep 0.2
          Protocol::HTTP::Response[200, {}, ["late"]]
        end

        with_server(app) do |base|
          client = HttpClient.new(hosts: [HOST], env_name: "test", timeout: 0.05)
          assert_raises(Timeout) { client.get("#{base}/slow") }
        end
      end

      def test_json_body_is_decoded
        headers = { "content-type" => "application/json; charset=utf-8" }
        app = ->(_request) { Protocol::HTTP::Response[200, headers, ['{"id":42,"name":"Ana"}']] }

        with_server(app) do |base|
          response = HttpClient.new(hosts: [HOST], env_name: "test").get("#{base}/me")

          assert_equal 200, response.status
          assert_equal({ "id" => 42, "name" => "Ana" }, response.body)
          assert_equal "application/json; charset=utf-8", response.headers["content-type"]
        end
      end

      # A signed JWT is kept as the String it is: the caller verifies it, the client does not parse it.
      def test_jwt_body_is_kept_as_a_string
        jwt = "eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiJhbmEifQ.c2ln"
        headers = { "content-type" => "application/jwt" }
        app = ->(_request) { Protocol::HTTP::Response[200, headers, [jwt]] }

        with_server(app) do |base|
          response = HttpClient.new(hosts: [HOST], env_name: "test").get("#{base}/userinfo")

          assert_equal jwt, response.body
          assert_instance_of String, response.body
        end
      end

      def test_form_body_is_encoded_on_post_and_decoded_on_response
        headers = { "content-type" => "application/x-www-form-urlencoded" }
        echo = ->(request) { Protocol::HTTP::Response[200, headers, [request.body.join]] }

        with_server(echo) do |base|
          response = HttpClient.new(hosts: [HOST], env_name: "test")
                               .post("#{base}/token", form: { "code" => "a b", "state" => "x&y" })

          assert_equal({ "code" => "a b", "state" => "x&y" }, response.body)
        end
      end

      private

      # Records each connection attempt; a refused request never reaches it.
      def recorder(calls)
        lambda do |uri|
          calls << uri
          raise "connected to #{uri.host}"
        end
      end

      def with_server(app)
        port = free_port
        Sync do |task|
          server = Async::HTTP::Server.new(app, Async::HTTP::Endpoint.parse("http://#{HOST}:#{port}"))
          server_task = server.run
          task.yield
          yield "http://#{HOST}:#{port}"
        ensure
          server_task&.stop
        end
      end

      def free_port
        server = TCPServer.new(HOST, 0)
        server.addr[1]
      ensure
        server&.close
      end
    end
  end
end
