# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class AuthorizationRequestTest < Minitest::Test
      def test_every_parameter_reaches_the_query_params
        request = AuthorizationRequest.new(
          prompt: %w[login consent], max_age: 300, login_hint: "ana@example.com", acr_values: %w[urn:loja:mfa urn:x],
          id_token_hint: "eyJhbGciOi", ui_locales: %w[pt-BR en], claims_locales: "pt-BR", display: :popup,
          claims: { id_token: { acr: { essential: true } } }
        )

        assert_equal({ "prompt" => "login consent", "max_age" => "300", "login_hint" => "ana@example.com",
                       "acr_values" => "urn:loja:mfa urn:x", "id_token_hint" => "eyJhbGciOi",
                       "ui_locales" => "pt-BR en", "claims_locales" => "pt-BR", "display" => "popup",
                       "claims" => '{"id_token":{"acr":{"essential":true}}}' }, request.query_params)
      end

      def test_no_options_add_no_parameters
        request = AuthorizationRequest.new

        assert_empty request.query_params
        assert_empty request.requirements
      end

      def test_unknown_option_is_refused_by_name
        error = assert_raises(ArgumentError) { AuthorizationRequest.new(bogus: 1) }

        assert_includes error.message, "bogus"
      end

      def test_prompt_none_cannot_be_combined
        assert_raises(ArgumentError) { AuthorizationRequest.new(prompt: %w[none login]) }
      end

      def test_prompt_none_alone_is_accepted
        assert_equal({ "prompt" => "none" }, AuthorizationRequest.new(prompt: "none").query_params)
      end

      def test_unknown_prompt_value_is_refused
        assert_raises(ArgumentError) { AuthorizationRequest.new(prompt: "maybe") }
      end

      def test_display_must_be_a_known_value
        assert_raises(ArgumentError) { AuthorizationRequest.new(display: "tv") }
        assert_equal "wap", AuthorizationRequest.new(display: :wap).query_params["display"]
      end

      def test_negative_max_age_is_refused
        assert_raises(ArgumentError) { AuthorizationRequest.new(max_age: -1) }
        assert_equal "0", AuthorizationRequest.new(max_age: 0).query_params["max_age"]
      end

      def test_max_age_must_be_an_integer
        assert_raises(ArgumentError) { AuthorizationRequest.new(max_age: "300") }
      end

      def test_claims_must_be_a_hash
        assert_raises(ArgumentError) { AuthorizationRequest.new(claims: %w[acr]) }
      end

      def test_hints_must_be_non_empty_strings
        assert_raises(ArgumentError) { AuthorizationRequest.new(login_hint: 42) }
        assert_raises(ArgumentError) { AuthorizationRequest.new(id_token_hint: "") }
      end

      def test_scopes_are_kept_as_strings
        assert_equal %w[openid email], AuthorizationRequest.new(scopes: [:openid, "email"]).scopes
        assert_nil AuthorizationRequest.new.scopes
      end

      def test_requirements_hold_what_the_callback_must_check
        request = AuthorizationRequest.new(max_age: 300, acr_values: %w[urn:loja:mfa], claims: { "x" => 1 },
                                           login_hint: "ana")

        assert_equal({ "max_age" => 300, "acr_values" => %w[urn:loja:mfa], "claims" => { "x" => 1 } },
                     request.requirements)
      end

      def test_request_is_frozen
        assert_predicate AuthorizationRequest.new(scopes: %w[openid]), :frozen?
      end
    end
  end
end
