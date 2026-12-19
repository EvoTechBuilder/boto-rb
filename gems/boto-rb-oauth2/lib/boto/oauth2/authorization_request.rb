# frozen_string_literal: true

require "json"

module Boto
  module OAuth2
    # The per-request parameters of an authorization request (OIDC Core 3.1.2.1). Authorization#start sends
    # query_params in the URL and keeps requirements in the login state, for the callback to check.
    class AuthorizationRequest
      PROMPT_VALUES = %w[none login consent select_account].freeze
      PROMPT_NONE = "none"
      DISPLAY_VALUES = %w[page popup touch wap].freeze
      VALUE_SEPARATOR = " "

      attr_reader :scopes

      def initialize(scopes: nil, prompt: nil, max_age: nil, login_hint: nil, acr_values: nil, id_token_hint: nil,
                     ui_locales: nil, claims_locales: nil, display: nil, claims: nil)
        @scopes = list(scopes)
        @prompt = list(prompt)&.then { checked_prompt(it) }
        @max_age = checked_max_age(max_age)
        @login_hint = optional_string(login_hint, :login_hint)
        @acr_values = list(acr_values)
        @id_token_hint = optional_string(id_token_hint, :id_token_hint)
        @ui_locales = list(ui_locales)
        @claims_locales = list(claims_locales)
        @display = checked_display(display)
        @claims = checked_claims(claims)
        freeze
      end

      def query_params
        {
          "prompt" => joined(@prompt), "max_age" => @max_age&.to_s, "login_hint" => @login_hint,
          "acr_values" => joined(@acr_values), "id_token_hint" => @id_token_hint,
          "ui_locales" => joined(@ui_locales), "claims_locales" => joined(@claims_locales),
          "display" => @display, "claims" => @claims && JSON.generate(@claims)
        }.compact
      end

      def requirements
        { "max_age" => @max_age, "acr_values" => @acr_values, "claims" => @claims }.compact
      end

      private

      def list(value)
        values = Array(value).map(&:to_s)
        values.empty? ? nil : values.freeze
      end

      def joined(values) = values&.join(VALUE_SEPARATOR)

      def optional_string(value, name)
        return nil if value.nil?
        return value if value.is_a?(String) && !value.empty?

        raise ArgumentError, "#{name} must be a non-empty String"
      end

      def checked_prompt(values)
        unknown = values - PROMPT_VALUES
        raise ArgumentError, "prompt does not accept #{unknown.join(', ')}" if unknown.any?
        raise ArgumentError, "prompt none cannot be combined with other values" if none_with_others?(values)

        values
      end

      def none_with_others?(values) = values.include?(PROMPT_NONE) && values.size > 1

      def checked_max_age(value)
        return nil if value.nil?
        return value if value.is_a?(Integer) && !value.negative?

        raise ArgumentError, "max_age must be an Integer >= 0"
      end

      def checked_display(value)
        return nil if value.nil?
        return value.to_s if DISPLAY_VALUES.include?(value.to_s)

        raise ArgumentError, "display must be one of #{DISPLAY_VALUES.join(', ')}"
      end

      def checked_claims(value)
        return nil if value.nil?
        raise ArgumentError, "claims must be a Hash" unless value.is_a?(Hash)

        JSON.parse(JSON.generate(value)).freeze
      end
    end
  end
end
