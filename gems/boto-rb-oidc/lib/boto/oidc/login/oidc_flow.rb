# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # The OpenID flow. The redirect carries a nonce (and max_age when set). When the provider sends iss, it is checked
      # before the code is exchanged, so a code never goes to another issuer's token endpoint. The id_token is then
      # verified against the nonce, the userinfo is joined when asked, and the claim map makes the Identity.
      class OidcFlow < Flow
        NONCE = "nonce"
        NONCE_BYTES = 32
        MAX_AGE = "max_age"
        ISSUER_PARAM = "iss"
        SUBJECT = "sub"
        NO_NONCE = "login has no nonce to check the id_token against"
        NO_ID_TOKEN = "provider sent no id_token"
        NO_ISSUER_PARAM = "authorization response has no iss"
        ISSUER_MISMATCH = "iss of the authorization response is not the issuer"
        NO_SUBJECT = "id_token has no subject"
        USERINFO_NEEDS = "userinfo needs the userinfo_endpoint and an http client"

        def initialize(provider:, loaded:, options:, http:, random:)
          super(provider:, keep_tokens: options[:keep_tokens])
          @loaded = loaded
          @nonce_enabled = options[:nonce]
          @max_age = options[:max_age]
          @issuer = options[:issuer]
          @random = random
          @userinfo = build_userinfo(loaded, options[:userinfo], http)
        end

        def authorization_url(session, return_to: nil)
          nonce = @nonce_enabled ? @random.urlsafe_base64(NONCE_BYTES) : nil
          @loaded.authorization.start(session, return_to:, extra_params: extra_params(nonce),
                                               extra_state: extra_state(nonce))
        end

        def complete(session, params)
          check_before_exchange!(session, params)
          completion = @loaded.authorization.complete(session, params)
          claims = verified_claims(completion)
          check_issuer_param!(params, claims[ISSUER_PARAM])
          identity_from(completion, with_userinfo(claims, completion.tokens))
        end

        private

        # The state is single use, as in every other failed callback.
        def check_before_exchange!(session, params)
          check_issuer_param!(params, @issuer)
        rescue OAuth2::LoginError
          @loaded.authorization.discard(session)
          raise
        end

        def build_userinfo(loaded, enabled, http)
          return unless enabled

          url = loaded.document.userinfo_endpoint
          raise ArgumentError, USERINFO_NEEDS if url.nil? || http.nil?

          Userinfo.new(http:, url:)
        end

        def extra_params(nonce) = { NONCE => nonce, MAX_AGE => @max_age }.compact

        def extra_state(nonce) = nonce ? { NONCE => nonce } : {}

        # The id_token is required, and the nonce it must carry is the one the redirect stored.
        def verified_claims(completion)
          id_token = completion.tokens.id_token
          raise OAuth2::LoginError, NO_ID_TOKEN if id_token.nil?

          @loaded.id_token.verify(id_token, nonce: expected_nonce(completion.extra_state),
                                            auth_time_required: !@max_age.nil?)
        end

        def expected_nonce(extra_state)
          return unless @nonce_enabled

          extra_state.fetch(NONCE) { raise OAuth2::LoginError, NO_NONCE }
        end

        # The id_token wins a claim both carry: userinfo only fills in what the token left out.
        def with_userinfo(claims, tokens)
          return claims unless @userinfo

          @userinfo.claims_for(tokens.access_token, claims[SUBJECT]).merge(claims)
        end

        # With no expected issuer (issuer_template) the check only needs the param to be there; the equality with the
        # id_token's iss is checked after the id_token.
        def check_issuer_param!(params, expected)
          return unless @loaded.require_iss_param

          iss = params[ISSUER_PARAM]
          raise OAuth2::LoginError, NO_ISSUER_PARAM unless iss.is_a?(String)
          raise OAuth2::LoginError, ISSUER_MISMATCH if expected && iss != expected
        end

        def identity_from(completion, claims)
          fields = @loaded.claim_map.map(claims)
          subject = fields[:subject]
          raise OAuth2::LoginError, NO_SUBJECT unless subject.is_a?(String) && !subject.empty?

          build_identity(issuer: claims[ISSUER_PARAM], fields:, claims:, tokens: kept_tokens(completion.tokens),
                         return_to: completion.return_to)
        end
      end
    end
  end
end
