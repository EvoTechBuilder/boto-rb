# frozen_string_literal: true

module Boto
  module Oidc
    # Maps the claims of an id_token to the fields of the Identity, and checks the claims the provider must carry.
    # Each claim is a name or a path of names inside nested objects, such as [:realm_access, :roles].
    class ClaimMap
      FIELDS = %i[subject email email_verified name roles].freeze
      # roles has no standard OIDC claim, so it stays unmapped until the app names one.
      DEFAULT_CLAIMS = {
        subject: "sub",
        email: "email",
        email_verified: "email_verified",
        name: "name"
      }.freeze

      # claims: a field mapped to nil is left unmapped; require_claims: a name to a value or a list of accepted values.
      def initialize(claims: {}, require_claims: {})
        @paths = build_paths(claims)
        @requirements = build_requirements(require_claims)
        freeze
      end

      def map(claims)
        @paths.to_h { |field, path| [field, path && value_at(claims, path)] }
      end

      # Returns the name of the first required claim that is missing or has a value not accepted, or nil.
      def missing_requirement(claims)
        @requirements.find { |name, accepted| !accepted.include?(claims[name]) }&.first
      end

      private

      def build_paths(claims)
        given = normalize_fields(claims)
        FIELDS.to_h do |field|
          path = given.fetch(field) { DEFAULT_CLAIMS[field] }
          [field, path.nil? ? nil : claim_path(field, path)]
        end.freeze
      end

      def normalize_fields(claims)
        check_hash!(claims, :claims)
        unknown = claims.keys.reject { |field| claim_name?(field) && FIELDS.include?(field.to_sym) }
        raise ArgumentError, "claims: unknown field #{unknown.first.inspect}" if unknown.any?

        claims.to_h { |field, path| [field.to_sym, path] }
      end

      def claim_path(field, path)
        return [path.to_s].freeze if claim_name?(path)
        return path.map(&:to_s).freeze if path.is_a?(Array) && !path.empty? && path.all? { |name| claim_name?(name) }

        raise ArgumentError, "claims: #{field} needs a claim name or a non-empty path of names"
      end

      def build_requirements(require_claims)
        check_hash!(require_claims, :require_claims)
        require_claims.map { |name, expected| [requirement_name(name), accepted_values(name, expected)].freeze }.freeze
      end

      def requirement_name(name)
        raise ArgumentError, "require_claims: names must be Symbol or String" unless claim_name?(name)

        name.to_s.freeze
      end

      def accepted_values(name, expected)
        values = expected.is_a?(Array) ? expected : [expected]
        invalid = values.empty? || values.include?(nil)
        raise ArgumentError, "require_claims: #{name} needs a value or a non-empty list" if invalid

        values.dup.freeze
      end

      def value_at(claims, path)
        path.reduce(claims) { |node, name| node.is_a?(Hash) ? node[name] : nil }
      end

      def check_hash!(value, option)
        raise ArgumentError, "#{option} must be a Hash" unless value.is_a?(Hash)
      end

      def claim_name?(value)
        value.is_a?(Symbol) || value.is_a?(String)
      end
    end
  end
end
