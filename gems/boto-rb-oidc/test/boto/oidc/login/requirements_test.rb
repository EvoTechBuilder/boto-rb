# frozen_string_literal: true

require "test_helper"

module Boto
  module Oidc
    class Login
      class RequirementsTest < Minitest::Test
        def test_nothing_asked_checks_nothing
          assert_equal({ max_age: nil, acr_values: nil, auth_time_required: false },
                       Requirements.new({}).verify_options)
        end

        def test_the_provider_max_age_requires_auth_time_without_a_request_max_age
          assert Requirements.new({}, provider_max_age: 300).verify_options[:auth_time_required]
        end

        def test_the_request_max_age_is_passed_and_requires_auth_time
          options = Requirements.new({ "max_age" => 60 }).verify_options

          assert_equal [60, true], [options[:max_age], options[:auth_time_required]]
        end

        def test_an_essential_acr_without_value_asks_for_any_acr
          claims = { "id_token" => { "acr" => { "essential" => true } } }

          assert_equal [], Requirements.new({ "claims" => claims }).verify_options[:acr_values]
        end

        def test_the_acr_values_of_the_request_win_over_the_claims
          claims = { "id_token" => { "acr" => { "essential" => true, "value" => "urn:mfa" } } }
          requirements = { "acr_values" => ["urn:otp"], "claims" => claims }

          assert_equal ["urn:otp"], Requirements.new(requirements).verify_options[:acr_values]
        end

        def test_an_essential_auth_time_claim_requires_auth_time
          claims = { "id_token" => { "auth_time" => { "essential" => true } } }

          assert Requirements.new({ "claims" => claims }).verify_options[:auth_time_required]
        end
      end
    end
  end
end
