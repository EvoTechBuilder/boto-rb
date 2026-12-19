# frozen_string_literal: true

require "digest"
require "test_helper"

module Boto
  module OAuth2
    class PkceTest < Minitest::Test
      VERIFIER_FORMAT = /\A[A-Za-z0-9_-]{43}\z/

      def test_s256_challenge_is_the_base64url_sha256_of_the_verifier
        challenge = Pkce.new(:s256).generate

        assert_match VERIFIER_FORMAT, challenge.verifier
        assert_equal Digest::SHA256.base64digest(challenge.verifier).tr("+/", "-_").delete("="), challenge.challenge
        assert_equal "S256", challenge.challenge_method
      end

      def test_plain_challenge_is_the_verifier_itself
        challenge = Pkce.new(:plain).generate

        assert_equal challenge.verifier, challenge.challenge
        assert_equal "plain", challenge.challenge_method
      end

      def test_disabled_pkce_generates_nothing
        assert_nil Pkce.new(false).generate
      end

      def test_refuses_an_unknown_method
        assert_raises(ArgumentError) { Pkce.new(nil) }
        assert_raises(ArgumentError) { Pkce.new("S256") }
      end

      def test_verifier_comes_from_the_injected_random
        random = Object.new
        def random.urlsafe_base64(bytes) = "v#{bytes}"

        assert_equal "v32", Pkce.new(:plain, random: random).generate.verifier
      end
    end
  end
end
