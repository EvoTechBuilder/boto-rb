# frozen_string_literal: true

require "test_helper"
require "cgi/escape"
require "json"
require "socket"
require "zlib"
require "rack/mock_request"
require_relative "../../../support/canned_server"

module Boto
  module Gateway
    class FrontendProxyTest < Minitest::Test
      HTML = "<!doctype html><html><head><title>x</title></head><body></body></html>"
      META = '{"endpoint":"/painel/_boto/rum","sample":1.0,"traceSample":0.01}'
      META_TAG = %(<meta name="boto-telemetry" content="#{CGI.escapeHTML(META)}">)

      # Answers every request with the method, target, headers and body it received, as JSON.
      class EchoServer
        RESPONSE_HEADERS = "Connection: close\r\nKeep-Alive: timeout=5\r\nSet-Cookie: a=1\r\nSet-Cookie: b=2\r\n"

        def initialize
          @server = TCPServer.new("127.0.0.1", 0)
          @thread = Thread.new { serve }
        end

        def url = "http://127.0.0.1:#{@server.addr[1]}"

        def close
          @server.close
          @thread.join
        end

        private

        def serve
          loop { handle(@server.accept) }
        rescue IOError
          nil
        end

        def handle(client)
          payload = JSON.generate(read_request(client))
          client.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n" \
                       "Content-Length: #{payload.bytesize}\r\n#{RESPONSE_HEADERS}\r\n#{payload}")
        ensure
          client.close
        end

        def read_request(client)
          method, target, = client.gets.split(" ")
          headers = read_headers(client)
          { "method" => method, "target" => target, "headers" => headers,
            "body" => client.read(headers["content-length"].to_i) }
        end

        def read_headers(client)
          headers = {}
          while (line = client.gets) && line != "\r\n"
            name, value = line.chomp.split(": ", 2)
            headers[name.downcase] = value
          end
          headers
        end
      end

      def test_answers_frontend_so_the_management_ui_lists_it_as_a_frontend
        assert Routing::FrontendProxy.new("http://127.0.0.1:1").frontend?
      end

      def test_forwards_the_whole_path_and_query
        with_echo_server do |url|
          env = Rack::MockRequest.env_for("/painel/src/App.tsx?v=2")
          env["SCRIPT_NAME"] = "/painel"
          env["PATH_INFO"] = "/src/App.tsx"

          echoed = echo_from(url, env)

          assert_equal "/painel/src/App.tsx?v=2", echoed["target"]
        end
      end

      def test_forwards_the_method_and_the_body
        with_echo_server do |url|
          env = Rack::MockRequest.env_for("/painel/api", method: "POST", input: '{"a":1}',
                                                         "CONTENT_TYPE" => "application/json")

          echoed = echo_from(url, env)

          assert_equal "POST", echoed["method"]
          assert_equal '{"a":1}', echoed["body"]
          assert_equal "application/json", echoed["headers"]["content-type"]
        end
      end

      def test_forwards_request_headers_but_not_hop_by_hop_or_host
        with_echo_server do |url|
          env = Rack::MockRequest.env_for("/painel/x", "HTTP_X_TRACE" => "abc", "HTTP_HOST" => "ignored.example",
                                                       "HTTP_CONNECTION" => "keep-alive",
                                                       "HTTP_KEEP_ALIVE" => "timeout=9",
                                                       "HTTP_PROXY_AUTHORIZATION" => "secret",
                                                       "HTTP_TE" => "trailers", "HTTP_UPGRADE" => "h2c")

          headers = echo_from(url, env)["headers"]

          assert_equal "abc", headers["x-trace"]
          refute_equal "ignored.example", headers["host"]
          refute_equal "keep-alive", headers["connection"]
          %w[keep-alive proxy-authorization te upgrade].each { |name| refute headers.key?(name), name }
        end
      end

      def test_response_drops_hop_by_hop_headers_and_keeps_repeated_ones
        with_echo_server do |url|
          response = call_proxy(url, Rack::MockRequest.env_for("/painel/x"))

          refute response[1].key?("connection")
          refute response[1].key?("keep-alive")
          assert_equal "a=1\nb=2", response[1]["set-cookie"]
        end
      end

      def test_responds_with_the_upstream_status_and_body
        with_echo_server do |url|
          status, headers, body = call_proxy(url, Rack::MockRequest.env_for("/painel/x"))

          assert_equal 200, status
          assert_equal "application/json", headers["content-type"]
          assert_equal "GET", JSON.parse(read_body(body))["method"]
          assert_equal read_body(body).bytesize.to_s, headers["content-length"]
        end
      end

      def test_bare_prefix_redirects_to_the_slash_keeping_the_query_without_forwarding
        env = Rack::MockRequest.env_for("/painel?v=2")
        env["SCRIPT_NAME"] = "/painel"
        env["PATH_INFO"] = ""

        status, headers, _body = Routing::FrontendProxy.new("http://127.0.0.1:1").call(env)

        assert_equal 308, status
        assert_equal "/painel/?v=2", headers["location"]
      end

      def test_unavailable_frontend_gives_502_json
        url = closed_url
        status, headers, body = Routing::FrontendProxy.new(url).call(Rack::MockRequest.env_for("/painel/x"))

        assert_equal 502, status
        assert_equal "application/json", headers["content-type"]
        assert_equal({ "error" => "frontend unavailable", "url" => url }, JSON.parse(read_body(body)))
      end

      def test_html_gets_the_meta_before_head_end_with_the_length_recomputed
        with_canned_server(body: HTML, content_type: "text/html") do |url|
          proxy = Routing::FrontendProxy.new(url, meta: META)
          status, headers, body = proxy.call(Rack::MockRequest.env_for("/painel/"))
          text = read_body(body)

          assert_equal 200, status
          assert_includes text, "<title>x</title>#{META_TAG}</head>"
          assert_includes text, "content=\"{&quot;endpoint&quot;:"
          assert_equal text.bytesize.to_s, headers["content-length"]
        end
      end

      def test_html_without_meta_is_left_alone
        with_canned_server(body: HTML, content_type: "text/html") do |url|
          assert_equal HTML, read_body(Routing::FrontendProxy.new(url).call(Rack::MockRequest.env_for("/painel/"))[2])
        end
      end

      def test_scripts_and_styles_are_never_touched
        %w[application/javascript text/css].each do |type|
          with_canned_server(body: HTML, content_type: type) do |url|
            response = Routing::FrontendProxy.new(url, meta: META).call(Rack::MockRequest.env_for("/painel/src/a.js"))

            assert_equal HTML, read_body(response[2]), type
          end
        end
      end

      # The browser asks for gzip, but with the meta the proxy leaves Accept-Encoding to Net::HTTP, which decodes it.
      def test_html_the_browser_asked_compressed_still_gets_the_meta
        env = Rack::MockRequest.env_for("/painel/", "HTTP_ACCEPT_ENCODING" => "gzip, br")
        with_canned_server(body: Zlib.gzip(HTML), content_type: "text/html", headers: ["Content-Encoding: gzip"]) do |url|
          _status, headers, body = Routing::FrontendProxy.new(url, meta: META).call(env)

          assert_includes read_body(body), "#{META_TAG}</head>"
          refute headers.key?("content-encoding")
        end
      end

      def test_compressed_html_without_meta_passes_as_it_is
        gzipped = Zlib.gzip(HTML)
        env = Rack::MockRequest.env_for("/painel/", "HTTP_ACCEPT_ENCODING" => "gzip")
        with_canned_server(body: gzipped, content_type: "text/html", headers: ["Content-Encoding: gzip"]) do |url|
          assert_equal gzipped, read_body(Routing::FrontendProxy.new(url).call(env)[2]).b
        end
      end

      def test_with_the_meta_revalidation_headers_are_not_forwarded
        env = Rack::MockRequest.env_for("/painel/", "HTTP_IF_NONE_MATCH" => 'W/"1"', "HTTP_ACCEPT_ENCODING" => "br")
        with_echo_server do |url|
          headers = JSON.parse(read_body(Routing::FrontendProxy.new(url, meta: META).call(env)[2]))["headers"]

          refute headers.key?("if-none-match")
          refute_equal "br", headers["accept-encoding"]
        end
      end

      def test_html_with_the_meta_drops_the_etag_of_the_original
        with_canned_server(body: HTML, content_type: "text/html", headers: ['ETag: W/"23b-abc"']) do |url|
          with_meta = Routing::FrontendProxy.new(url, meta: META).call(Rack::MockRequest.env_for("/painel/"))[1]
          without = Routing::FrontendProxy.new(url).call(Rack::MockRequest.env_for("/painel/"))[1]

          refute with_meta.key?("etag")
          assert without.key?("etag")
        end
      end

      private

      def with_canned_server(**options)
        server = CannedServer.new(**options)
        yield server.url
      ensure
        server&.close
      end

      def with_echo_server
        server = EchoServer.new
        yield server.url
      ensure
        server&.close
      end

      def echo_from(url, env)
        JSON.parse(read_body(call_proxy(url, env)[2]))
      end

      def call_proxy(url, env)
        Routing::FrontendProxy.new(url).call(env)
      end

      def read_body(body)
        text = +""
        body.each { |chunk| text << chunk }
        text
      end

      # A port that was just free: nothing listens there, so the connection is refused.
      def closed_url
        server = TCPServer.new("127.0.0.1", 0)
        port = server.addr[1]
        server.close
        "http://127.0.0.1:#{port}"
      end
    end
  end
end
