# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # What both kinds of provider share: the Identity is built the same way, and the tokens are kept only when asked.
      class Flow
        KEPT_TOKENS = %i[access_token refresh_token id_token expires_at].freeze

        def initialize(provider:, keep_tokens:)
          @provider = provider
          @keep_tokens = keep_tokens
        end

        private

        def build_identity(issuer:, fields:, claims:, tokens:, return_to:)
          OAuth2::Identity.new(provider: @provider, issuer:, subject: fields[:subject], email: fields[:email],
                               email_verified: fields[:email_verified], name: fields[:name],
                               roles: Array(fields[:roles]), claims:, tokens:, return_to:)
        end

        def kept_tokens(tokens)
          tokens.to_h.slice(*KEPT_TOKENS) if @keep_tokens
        end
      end
    end
  end
end
