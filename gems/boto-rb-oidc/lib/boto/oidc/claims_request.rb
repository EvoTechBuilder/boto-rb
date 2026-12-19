# frozen_string_literal: true

require "json"

module Boto
  module Oidc
    # The claims parameter of the authorization request (OpenID Connect Core 5.5): what the provider returns in the
    # id_token and in UserInfo. Validates the shape, freezes it and answers the two requirements the RP checks.
    class ClaimsRequest
      ID_TOKEN = "id_token"
      USERINFO = "userinfo"
      MEMBERS = [ID_TOKEN, USERINFO].freeze
      ESSENTIAL = "essential"
      VALUE = "value"
      VALUES = "values"
      CLAIM_KEYS = [ESSENTIAL, VALUE, VALUES].freeze
      ACR = "acr"
      AUTH_TIME = "auth_time"

      def initialize(hash)
        @json = JSON.generate(normalize(hash)).freeze
        # Parsing our own JSON gives fresh strings and freezes the whole tree.
        @hash = JSON.parse(@json, freeze: true)
        freeze
      end

      def to_h = @hash

      def to_param = @json

      # The values the id_token's acr must be one of (Core 5.5.1.1); nil when acr is not essential or has no values.
      def acr_values
        return nil unless acr_required?

        claim = @hash.dig(ID_TOKEN, ACR)
        # A null value asks for nothing in particular, so it counts as no value.
        values = claim[VALUE].nil? ? claim[VALUES] : [claim[VALUE]]
        values&.map(&:to_s)&.freeze
      end

      def acr_required? = essential?(ACR)

      def auth_time_required? = essential?(AUTH_TIME)

      private

      def essential?(name)
        claim = @hash.dig(ID_TOKEN, name)
        !claim.nil? && claim[ESSENTIAL] == true
      end

      def normalize(hash)
        string_keys(hash, "claims_request").to_h do |member, claims|
          raise ArgumentError, "claims_request #{member}: unknown member" unless MEMBERS.include?(member)

          [member, normalize_member(member, claims)]
        end
      end

      def normalize_member(member, claims)
        path = "claims_request #{member}"
        string_keys(claims, path).to_h { |name, spec| [name, normalize_claim("#{path}.#{name}", spec)] }
      end

      def normalize_claim(path, spec)
        return nil if spec.nil?
        raise ArgumentError, "#{path}: must be a Hash or null" unless spec.is_a?(Hash)

        spec = string_keys(spec, path)
        unknown = spec.keys - CLAIM_KEYS
        raise ArgumentError, "#{path}: unknown key #{unknown.first}" if unknown.any?

        check_claim(path, spec)
        spec
      end

      def check_claim(path, spec)
        check_essential(path, spec[ESSENTIAL]) if spec.key?(ESSENTIAL)
        check_value_or_values(path, spec)
        check_values(path, spec[VALUES]) if spec.key?(VALUES)
      end

      def check_value_or_values(path, spec)
        return unless spec.key?(VALUE) && spec.key?(VALUES)

        raise ArgumentError, "#{path}: value and values cannot be used together"
      end

      def check_essential(path, essential)
        return if [true, false].include?(essential)

        raise ArgumentError, "#{path}: essential must be true or false"
      end

      def check_values(path, values)
        return if values.is_a?(Array) && !values.empty?

        raise ArgumentError, "#{path}: values must be a non-empty Array"
      end

      def string_keys(hash, path)
        raise ArgumentError, "#{path}: must be a Hash" unless hash.is_a?(Hash)

        hash.each_with_object({}) do |(key, value), result|
          name = key.to_s
          raise ArgumentError, "#{path}: #{name} given twice" if result.key?(name)

          result[name] = value
        end
      end
    end
  end
end
