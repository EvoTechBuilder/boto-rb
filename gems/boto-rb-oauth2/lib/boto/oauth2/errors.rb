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
    class LoginError < Error; end
  end
end
