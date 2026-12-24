# frozen_string_literal: true

require "test_helper"
require "rack/mock"
require "base64"

module Boto
  module WebSocket
    class HandshakeTest < Minitest::Test
      RFC_KEY = "dGhlIHNhbXBsZSBub25jZQ=="
      RFC_ACCEPT = "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="

      def test_check_accepts_a_valid_upgrade
        assert_nil Handshake.check!(upgrade_env)
      end

      def test_check_accepts_protocol_name_in_any_case
        assert_nil Handshake.check!(upgrade_env("rack.protocol" => ["WebSocket"]))
      end

      def test_check_refuses_without_rack_protocol
        assert_upgrade_required(upgrade_env("rack.protocol" => nil))
      end

      def test_check_refuses_other_protocol
        assert_upgrade_required(upgrade_env("rack.protocol" => ["h2c"]))
      end

      def test_check_refuses_other_version
        assert_upgrade_required(upgrade_env("HTTP_SEC_WEBSOCKET_VERSION" => "8"))
      end

      def test_check_refuses_post_and_head
        assert_upgrade_required(upgrade_env("REQUEST_METHOD" => "POST"))
        assert_upgrade_required(upgrade_env("REQUEST_METHOD" => "HEAD"))
      end

      def test_upgrade_required_names_the_version_and_no_hop_header
        error = assert_raises(Error::UpgradeRequired) { Handshake.check!(upgrade_env("REQUEST_METHOD" => "POST")) }

        assert_equal 426, error.status
        assert_equal %w[sec-websocket-version], error.headers.keys
        assert_equal "13", error.headers["sec-websocket-version"]
      end

      def test_check_refuses_short_key
        error = assert_raises(Error::BadRequest) { Handshake.check!(upgrade_env("HTTP_SEC_WEBSOCKET_KEY" => Base64.strict_encode64("short"))) }

        assert_equal "invalid Sec-WebSocket-Key", error.detail
      end

      def test_check_refuses_missing_key
        assert_raises(Error::BadRequest) { Handshake.check!(upgrade_env("HTTP_SEC_WEBSOCKET_KEY" => nil)) }
      end

      def test_check_refuses_non_strict_base64
        assert_raises(Error::BadRequest) { Handshake.check!(upgrade_env("HTTP_SEC_WEBSOCKET_KEY" => "dGhlIHNhbXBsZSBub25jZQ")) }
        assert_raises(Error::BadRequest) { Handshake.check!(upgrade_env("HTTP_SEC_WEBSOCKET_KEY" => "dGhl IHNhbXBsZSBub25jZQ==")) }
      end

      def test_headers_compute_the_rfc_accept_digest
        headers = Handshake.headers(upgrade_env)

        assert_equal "websocket", headers["rack.protocol"]
        assert_equal RFC_ACCEPT, headers["sec-websocket-accept"]
      end

      def test_headers_answer_the_subprotocol_only_when_offered
        offered = upgrade_env("HTTP_SEC_WEBSOCKET_PROTOCOL" => "chat, boto.v1")

        assert_equal "boto.v1", Handshake.headers(offered)["sec-websocket-protocol"]
        refute Handshake.headers(upgrade_env("HTTP_SEC_WEBSOCKET_PROTOCOL" => "chat")).key?("sec-websocket-protocol")
        refute Handshake.headers(upgrade_env).key?("sec-websocket-protocol")
      end

      def test_headers_never_echo_the_token_subprotocol
        headers = Handshake.headers(upgrade_env("HTTP_SEC_WEBSOCKET_PROTOCOL" => "boto.v1, boto.bearer.c2VjcmV0"))

        assert_equal "boto.v1", headers["sec-websocket-protocol"]
        refute_includes headers.values.join(" "), "c2VjcmV0"
      end

      private

      def upgrade_env(overrides = {})
        env = Rack::MockRequest.env_for("/socket")
        env.merge!(
          "REQUEST_METHOD" => "GET",
          "rack.protocol" => ["websocket"],
          "HTTP_SEC_WEBSOCKET_VERSION" => "13",
          "HTTP_SEC_WEBSOCKET_KEY" => RFC_KEY
        )
        env.merge(overrides)
      end

      def assert_upgrade_required(env)
        assert_raises(Error::UpgradeRequired) { Handshake.check!(env) }
      end
    end
  end
end
