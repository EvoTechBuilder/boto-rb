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
  end
end
