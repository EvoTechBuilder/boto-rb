# frozen_string_literal: true

module Boto
  class Authentication
    # Checks an API key sent in a request header against a Hash of key_id => key,
    # unless a subclass overrides #authenticate.
    class ApiKey < Authentication
      DEFAULT_HEADER = "X-API-Key"

      def call(env)
        load!
        given = env[@rack_key]
        authenticate(given) if given
      end

      def authenticate(key)
        # Compares against every key, so the position of a match does not show up in timing.
        found = @keys.map { |id, expected| [id, secure_compare(key, expected)] }.find { |_id, matched| matched }
        { key_id: found.first }.freeze if found
      end

      private

      def configure(keys: nil, header: DEFAULT_HEADER)
        @keys_source = keys
        header = validate_header(header)
        @rack_key = rack_key(header)
        @challenge = %(API-Key header="#{header}").freeze
        @security_scheme = { "type" => "apiKey", "in" => "header", "name" => header }.freeze
      end

      def load_secrets
        @keys = keys_option(@keys_source)
      end

      def keys_option(keys)
        return if keys.nil? && !default_authenticate?(ApiKey)

        validate_keys(Boto::Security::Secrets.resolve(keys))
      end

      def validate_keys(keys)
        valid = keys.is_a?(Hash) && !keys.empty? && keys.values.all? { |key| key.is_a?(String) && !key.empty? }
        raise ArgumentError, "keys must be a non-empty Hash of key_id => key" unless valid

        Boto::Security::Secrets.frozen_copy(keys)
      end

      def validate_header(header)
        raise ArgumentError, "header must be a non-empty String" unless header.is_a?(String) && !header.empty?

        Boto::Security::Secrets.frozen_copy(header)
      end
    end
  end
end
