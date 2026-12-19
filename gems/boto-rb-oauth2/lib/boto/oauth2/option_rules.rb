# frozen_string_literal: true

require "openssl"

module Boto
  module OAuth2
    # Value rules shared by the OAuth 2.0 and the OIDC provider options. Each lambda answers whether a value is
    # acceptable and builds no message, so a rejected value never reaches an error.
    module OptionRules
      STRING = ->(value) { value.is_a?(String) && !value.empty? }
      SECRET = ->(value) { value.nil? || value.is_a?(String) || value.respond_to?(:call) }
      PRIVATE_KEY = ->(value) { value.nil? || value.respond_to?(:call) || value.is_a?(OpenSSL::PKey::PKey) }
      SCOPE_NAME = ->(value) { value.is_a?(String) || value.is_a?(Symbol) }
      HASH = ->(value) { value.is_a?(Hash) }
      POSITIVE_INTEGER = ->(value) { value.is_a?(Integer) && value.positive? }
      POSITIVE_NUMBER = ->(value) { value.is_a?(Numeric) && value.positive? }

      def self.one_of(allowed) = ->(value) { allowed.include?(value) }
    end
  end
end
