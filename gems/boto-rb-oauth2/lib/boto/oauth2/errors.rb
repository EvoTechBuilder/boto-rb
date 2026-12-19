# frozen_string_literal: true

module Boto
  module OAuth2
    # Messages never carry secrets, tokens or the provider's response body.
    class Error < StandardError; end
    class HostNotAllowed < Error; end
    class InsecureUrl < Error; end
    class ResponseTooLarge < Error; end
    class Timeout < Error; end
    class InvalidBody < Error; end
    class TokenError < Error; end

    # A failed login answers 401 with no detail: the reason stays in the message, for the log, never in the response.
    class LoginError < Boto::Error::Unauthorized
      def initialize(reason = nil)
        super()
        @reason = reason
      end

      def message = @reason || super
    end

    # The provider answered the login with an error. code is its error (nil when it is not a plain code) and
    # return_to is where the login started, both from the state already checked.
    class ProviderError < LoginError
      attr_reader :code, :return_to

      def initialize(reason = nil, code: nil, return_to: nil)
        super(reason)
        @code = code
        @return_to = return_to
      end
    end
  end
end
