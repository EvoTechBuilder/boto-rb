# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # The login of an oauth2: provider: no nonce and no id_token. The project's profile turns the access token into
      # the identity, and the issuer is the profile's.
      class ProfileFlow < Flow
        def initialize(provider:, loaded:, keep_tokens:)
          super(provider:, keep_tokens:)
          @authorization = loaded.authorization
          @profile = loaded.profile
        end

        def authorization_url(session, return_to: nil, **request)
          @authorization.start(session, return_to:, request: authorization_request(request))
        end

        def complete(session, params)
          completion = @authorization.complete(session, params)
          fields = @profile.identify(completion.tokens.access_token)
          build_identity(issuer: @profile.issuer, fields:, claims: fields.fetch(:claims, {}),
                         tokens: kept_tokens(completion.tokens), return_to: completion.return_to)
        end
      end
    end
  end
end
