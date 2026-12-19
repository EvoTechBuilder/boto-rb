# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # What the authorization request asked the id_token to prove (max_age, acr_values, claims), read from the login
      # state the callback keeps. Pure: the provider's own max_age comes in as an argument, and the IdToken checks the
      # rest.
      class Requirements
        MAX_AGE = "max_age"
        ACR_VALUES = "acr_values"
        CLAIMS = "claims"

        def initialize(requirements, provider_max_age: nil)
          @requirements = requirements
          @provider_max_age = provider_max_age
          @claims = ClaimsRequest.new(requirements[CLAIMS]) if requirements.key?(CLAIMS)
        end

        # The keywords of IdToken#verify. The request's max_age wins there over the provider's, which the IdToken holds.
        def verify_options
          { max_age: @requirements[MAX_AGE], acr_values:, auth_time_required: auth_time_required? }
        end

        private

        def acr_values = @requirements[ACR_VALUES] || claims_acr_values

        # An essential acr without values asks for an acr, whatever it is: [] makes the IdToken require one.
        def claims_acr_values
          return nil unless @claims

          @claims.acr_values || ([] if @claims.acr_required?)
        end

        def auth_time_required?
          return true unless @requirements[MAX_AGE].nil? && @provider_max_age.nil?

          !@claims.nil? && @claims.auth_time_required?
        end
      end
    end
  end
end
