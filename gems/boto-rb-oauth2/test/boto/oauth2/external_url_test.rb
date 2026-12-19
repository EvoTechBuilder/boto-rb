# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class ExternalUrlTest < Minitest::Test
      URL = "https://auth.example.com/logout?post_logout_redirect_uri=https%3A%2F%2Fapp.example.com%2F"

      def test_build_wraps_the_url_for_redirect_to
        external = ExternalUrl.build(URL)

        assert_equal URL, external.boto_redirect_location
        assert_equal URL, external.to_s
      end

      def test_new_is_private_to_the_gem
        assert_raises(NoMethodError) { ExternalUrl.new(URL) }
      end

      def test_build_refuses_a_url_that_is_not_http_or_https
        assert_raises(ArgumentError) { ExternalUrl.build("javascript:alert(1)") }
        assert_raises(ArgumentError) { ExternalUrl.build("/painel") }
      end
    end
  end
end
