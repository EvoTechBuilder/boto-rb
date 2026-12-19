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

        # The per-request parameters of the redirect (prompt, login_hint, acr_values, max_age...), checked here.
        def authorization_request(request) = OAuth2::AuthorizationRequest.new(**request)

        def build_identity(issuer:, fields:, claims:, tokens:, return_to:, acr: nil, amr: [], auth_time: nil)
          OAuth2::Identity.new(provider: @provider, issuer:, subject: fields[:subject], email: fields[:email],
                               email_verified: fields[:email_verified], name: fields[:name],
                               roles: Array(fields[:roles]), claims:, tokens:, return_to:,
                               acr:, amr:, auth_time:)
        end

        def kept_tokens(tokens)
          tokens.to_h.slice(*KEPT_TOKENS) if @keep_tokens
        end
      end
    end
  end
end
