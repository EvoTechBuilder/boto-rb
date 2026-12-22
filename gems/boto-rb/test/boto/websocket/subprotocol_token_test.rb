# frozen_string_literal: true

require "test_helper"
require "rack/mock"

module Boto
  module WebSocket
    class SubprotocolTokenTest < Minitest::Test
      TOKEN = "abc/+=xy"
      ENCODED_TOKEN = "YWJjLys9eHk"

      def test_builds_bearer_authorization_from_the_subprotocol
        env = env_with("boto.v1, boto.bearer.#{ENCODED_TOKEN}")

        SubprotocolToken.apply(env)

        assert_equal "Bearer #{TOKEN}", env["HTTP_AUTHORIZATION"]
      end

      def test_keeps_slash_plus_and_equal_from_the_original_token
        encoded = encode(TOKEN)
        env = env_with("boto.bearer.#{encoded}")

        SubprotocolToken.apply(env)

        assert_equal "Bearer #{TOKEN}", env["HTTP_AUTHORIZATION"]
      end

      def test_existing_authorization_is_left_alone
        env = env_with("boto.bearer.#{ENCODED_TOKEN}", "HTTP_AUTHORIZATION" => "Basic abc")

        assert_nil SubprotocolToken.apply(env)
        assert_equal "Basic abc", env["HTTP_AUTHORIZATION"]
      end

      def test_invalid_base64_is_ignored
        assert_no_authorization "boto.bearer.a"
        assert_no_authorization "boto.bearer.@@@@"
        assert_no_authorization "boto.bearer.ab+/"
      end

      def test_empty_token_is_ignored
        assert_no_authorization "boto.bearer."
      end

      def test_non_ascii_token_is_ignored
        assert_no_authorization "boto.bearer.#{encode('é')}"
      end

      def test_token_with_space_or_control_is_ignored
        assert_no_authorization "boto.bearer.#{encode('a b')}"
        assert_no_authorization "boto.bearer.#{encode("a\r\nb")}"
      end

      def test_two_tokens_are_both_ignored
        assert_no_authorization "boto.bearer.#{ENCODED_TOKEN}, boto.bearer.#{ENCODED_TOKEN}"
      end

      def test_returns_nil_and_no_token_without_header
        env = env_with(nil)

        assert_nil SubprotocolToken.apply(env)
        refute env.key?("HTTP_AUTHORIZATION")
      end

      private

      def encode(raw)
        [raw.b].pack("m0").tr("+/", "-_").delete("=")
      end

      def env_with(protocol, extra = {})
        env = Rack::MockRequest.env_for("/socket")
        env["HTTP_SEC_WEBSOCKET_PROTOCOL"] = protocol if protocol
        env.merge!(extra)
      end

      def assert_no_authorization(protocol)
        env = env_with(protocol)

        SubprotocolToken.apply(env)

        refute env.key?("HTTP_AUTHORIZATION"), "expected no Authorization for #{protocol.inspect}"
      end
    end
  end
end
