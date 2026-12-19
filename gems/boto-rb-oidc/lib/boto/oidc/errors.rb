# frozen_string_literal: true

module Boto
  module Oidc
    # Messages never carry the provider's response body or any secret.
    class Error < StandardError; end
    class DiscoveryError < Error; end
  end
end
