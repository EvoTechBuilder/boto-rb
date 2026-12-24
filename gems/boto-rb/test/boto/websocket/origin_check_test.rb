# frozen_string_literal: true

require "test_helper"
require "rack/mock"

module Boto
  module WebSocket
    class OriginCheckTest < Minitest::Test
      def setup
        @check = OriginCheck.new(["https://painel.loja.com"])
      end

      def test_missing_origin_passes
        assert_nil @check.check!(env_with_origin(nil))
      end

      def test_same_origin_passes
        assert_nil @check.check!(env_with_origin("http://example.org"))
      end

      def test_origin_comparison_ignores_case
        assert_nil @check.check!(env_with_origin("HTTP://Example.ORG"))
      end

      def test_default_port_is_ignored
        assert_nil @check.check!(env_with_origin("http://example.org:80"))
      end

      def test_other_port_is_refused
        assert_forbidden "http://example.org:3000"
      end

      def test_other_scheme_is_refused
        assert_forbidden "https://example.org"
      end

      def test_forwarded_https_makes_https_origin_the_same_origin
        env = env_with_origin("https://example.org", "HTTP_HOST" => "example.org", "HTTP_X_FORWARDED_PROTO" => "https")

        assert_nil @check.check!(env)
      end

      def test_origin_in_the_allowed_list_passes
        assert_nil @check.check!(env_with_origin("https://painel.loja.com"))
      end

      def test_null_origin_is_refused
        assert_forbidden "null"
      end

      def test_empty_origin_is_refused
        assert_forbidden ""
      end

      def test_malformed_origin_is_refused
        assert_forbidden "http://exa mple.org"
        assert_forbidden "http://example.org/path"
      end

      def test_unparseable_base_url_never_matches_an_origin
        env = env_with_origin("http://exa mple.org")
        env["HTTP_HOST"] = "exa mple.org"

        assert_forbidden "http://exa mple.org", env
      end

      private

      def env_with_origin(origin, extra = {})
        env = Rack::MockRequest.env_for("http://example.org/socket", extra)
        env["HTTP_ORIGIN"] = origin if origin
        env
      end

      def assert_forbidden(origin, env = env_with_origin(origin))
        error = assert_raises(Error::Forbidden) { @check.check!(env) }

        assert_equal "cross-site request", error.detail
      end
    end
  end
end
