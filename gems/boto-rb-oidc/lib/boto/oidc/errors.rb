# frozen_string_literal: true

module Boto
  module Oidc
    # Messages never carry the provider's response body or any secret.
    class Error < StandardError; end
    class DiscoveryError < Error; end
    class RefreshError < Error; end

    # The provider could not log the user in without showing a page (prompt=none, OIDC Core 3.1.2.6). Keeps the
    # provider's code and the login's return_to, so the app can send the user to the interactive login.
    class InteractionRequired < OAuth2::ProviderError
      CODES = %w[login_required interaction_required consent_required account_selection_required].freeze

      def self.code?(code) = CODES.include?(code)
    end
  end
end
