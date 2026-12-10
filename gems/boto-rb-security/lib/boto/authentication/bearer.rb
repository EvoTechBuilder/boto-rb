# frozen_string_literal: true

module Boto
  class Authentication
    # Checks the HTTP Bearer token against a list of accepted tokens, unless a subclass overrides #authenticate.
    class Bearer < Authentication
      DEFAULT_REALM = "Boto"
      SECURITY_SCHEME = { "type" => "http", "scheme" => "bearer" }.freeze

      def call(env)
        load!
        token = bearer_token(env)
        authenticate(token) if token
      end

      def authenticate(token)
        index = matching_index(token)
        { token_index: index }.freeze if index
      end

      private

      def configure(tokens: nil, realm: DEFAULT_REALM)
        @tokens_source = tokens
        @challenge = %(Bearer realm="#{realm}").freeze
        @security_scheme = SECURITY_SCHEME
      end

      def load_secrets
        @tokens = tokens_option(@tokens_source)
      end

      def tokens_option(tokens)
        return if tokens.nil? && !default_authenticate?(Bearer)

        validate(Boto::Security::Secrets.resolve(tokens))
      end

      # Compares against every token, so the position of a match does not show up in timing.
      def matching_index(token)
        @tokens.map { |expected| secure_compare(token, expected) }.index(true)
      end

      def validate(tokens)
        valid = tokens.is_a?(Array) && !tokens.empty? && tokens.all? { |token| token.is_a?(String) && !token.empty? }
        raise ArgumentError, "tokens must be a non-empty Array of Strings" unless valid

        Boto::Security::Secrets.frozen_copy(tokens)
      end
    end
  end
end
