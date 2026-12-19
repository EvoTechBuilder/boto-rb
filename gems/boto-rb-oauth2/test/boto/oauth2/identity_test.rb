# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class IdentityTest < Minitest::Test
      def test_inspect_and_to_s_show_who_the_identity_is_and_never_the_tokens
        identity = build(tokens: { access_token: "at-secret", refresh_token: "rt-secret" })

        expected = '#<Boto::OAuth2::Identity provider=:github issuer="https://github.com" subject="42">'
        assert_equal expected, identity.inspect
        assert_equal expected, identity.to_s
        refute_includes identity.inspect, "at-secret"
        refute_includes identity.inspect, "rt-secret"
      end

      def test_collections_are_frozen_by_default_and_on_build
        identity = build(roles: ["admin"], claims: { "hd" => "loja.com" }, tokens: { access_token: "at" })

        assert_predicate identity, :frozen?
        assert_predicate identity.roles, :frozen?
        assert_predicate identity.claims, :frozen?
        assert_predicate identity.tokens, :frozen?
      end

      def test_roles_claims_and_tokens_default_to_empty
        identity = build

        assert_equal [[], {}, {}], [identity.roles, identity.claims, identity.tokens]
      end

      def test_acr_amr_and_auth_time_default_to_none_and_empty
        identity = build

        assert_equal [nil, [], nil], [identity.acr, identity.amr, identity.auth_time]
        assert_predicate identity.amr, :frozen?
      end

      def test_acr_amr_and_auth_time_are_kept_as_given
        auth_time = Time.at(1_700_000_000).utc
        identity = build(acr: "urn:mfa", amr: %w[pwd otp], auth_time: auth_time)

        assert_equal ["urn:mfa", %w[pwd otp], auth_time], [identity.acr, identity.amr, identity.auth_time]
        assert_predicate identity.amr, :frozen?
      end

      def test_a_required_attribute_is_missing_raises
        assert_raises(ArgumentError) { Identity.new(provider: :github) }
      end

      private

      def build(**overrides)
        Identity.new(provider: :github, issuer: "https://github.com", subject: "42", email: "ana@loja.com",
                     email_verified: true, name: "Ana", return_to: "/painel", **overrides)
      end
    end
  end
end
