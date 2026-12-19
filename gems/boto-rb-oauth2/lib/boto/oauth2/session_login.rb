# frozen_string_literal: true

module Boto
  module OAuth2
    # Keeps the login in the session Hash of the :sessions plugin. That cookie has no id, so rotating
    # means emptying the whole Hash before the login is written: nothing from before the sign in survives.
    class SessionLogin
      DEFAULT_SESSION_KEY = "boto.oidc"
      JSON_SCALARS = [String, Integer, true, false, nil].freeze
      LOCAL_PATH = %r{\A/(?![/\\])[^[:cntrl:]]*\z}

      def initialize(session_key: DEFAULT_SESSION_KEY, rotate_session: true)
        @session_key = session_key
        @rotate_session = rotate_session
      end

      # Validates the data before touching the session, so a bad value leaves the old session intact.
      def sign_in(session, provider:, issuer:, subject:, **data)
        login = normalize(provider: provider, issuer: issuer, subject: subject, **data)
        session.clear if @rotate_session
        session[@session_key] = login
      end

      def current(session)
        session[@session_key]
      end

      def sign_out(session, return_to: nil)
        session.clear
        local_path(return_to)
      end

      private

      def normalize(value)
        case value
        when Hash then value.to_h { |key, item| [json_key(key), normalize(item)] }
        when Array then value.map { |item| normalize(item) }
        when *JSON_SCALARS then value
        when Symbol then value.to_s
        when Float then finite_float(value)
        else raise ArgumentError, "sign_in: #{value.class} is not a JSON value"
        end
      end

      def json_key(key)
        return key.to_s if key.is_a?(String) || key.is_a?(Symbol)

        raise ArgumentError, "sign_in: hash keys must be String or Symbol, got #{key.class}"
      end

      def finite_float(value)
        return value if value.finite?

        raise ArgumentError, "sign_in: Float must be finite"
      end

      def local_path(path)
        path if path.is_a?(String) && LOCAL_PATH.match?(path)
      end
    end
  end
end
