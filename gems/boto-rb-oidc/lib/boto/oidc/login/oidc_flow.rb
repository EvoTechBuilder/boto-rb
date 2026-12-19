# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # The OpenID flow. The redirect carries a nonce (and max_age when set). When the provider sends iss, it is
      # checked before the code is exchanged, so a code never goes to another issuer's token endpoint. The id_token is
      # then verified against the nonce and against what the request asked (Requirements), the userinfo is joined when
      # asked, and the claim map makes the Identity.
      class OidcFlow < Flow
        NONCE = "nonce"
        NONCE_BYTES = 32
        OPENID = "openid"
        MAX_AGE = "max_age"
        ISSUER_PARAM = "iss"
        SUBJECT = "sub"
        ACR = "acr"
        AMR = "amr"
        AUTH_TIME = "auth_time"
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
          @claims_request = options[:claims_request]
          @issuer = options[:issuer]
          @random = random
          @userinfo = build_userinfo(loaded, options[:userinfo], http)
        end

        def authorization_url(session, return_to: nil, **request)
          nonce = @nonce_enabled ? @random.urlsafe_base64(NONCE_BYTES) : nil
          @loaded.authorization.start(session, return_to:, extra_params: extra_params(nonce),
                                               extra_state: extra_state(nonce),
                                               request: authorization_request(with_openid(with_claims(request))))
        end

        def complete(session, params)
          check_before_exchange!(session, params)
          completion = completed_login(session, params)
          token_claims = verified_claims(completion)
          check_issuer_param!(params, token_claims[ISSUER_PARAM])
          identity_from(completion, with_userinfo(token_claims, completion.tokens), assurance(token_claims))
        end

        private

        # The state is single use, as in every other failed callback.
        def check_before_exchange!(session, params)
          check_issuer_param!(params, @issuer)
        rescue OAuth2::LoginError
          @loaded.authorization.discard(session)
          raise
        end

        # A provider error that asks for a page is an InteractionRequired (OIDC Core 3.1.2.6); the others stay as is.
        def completed_login(session, params)
          @loaded.authorization.complete(session, params)
        rescue OAuth2::ProviderError => e
          raise interaction_required(e) if InteractionRequired.code?(e.code)

          raise
        end

        def interaction_required(error)
          InteractionRequired.new(error.message, code: error.code, return_to: error.return_to)
        end

        def build_userinfo(loaded, enabled, http)
          return unless enabled

          url = loaded.document.userinfo_endpoint
          raise ArgumentError, USERINFO_NEEDS if url.nil? || http.nil?

          Userinfo.new(http:, url:)
        end

        def extra_params(nonce) = { NONCE => nonce, MAX_AGE => @max_age }.compact

        def extra_state(nonce) = nonce ? { NONCE => nonce } : {}

        # The provider's claims_request goes in unless the request brings its own claims (claims: nil leaves them out).
        # OIDC Core 3.1.2.1: openid is always in scope, even when the request lists its own scopes.
        def with_openid(request)
          return request unless request[:scopes]

          request.merge(scopes: [OPENID, *Array(request[:scopes]).map(&:to_s)].uniq)
        end

        def with_claims(request)
          return request if request.key?(:claims) || @claims_request.nil?

          request.merge(claims: @claims_request.to_h)
        end

        # The id_token is required, and the nonce it must carry is the one the redirect stored.
        def verified_claims(completion)
          id_token = completion.tokens.id_token
          raise OAuth2::LoginError, NO_ID_TOKEN if id_token.nil?

          requirements = Requirements.new(completion.requirements, provider_max_age: @max_age)
          @loaded.id_token.verify(id_token, nonce: expected_nonce(completion.extra_state),
                                            access_token: completion.tokens.access_token,
                                            **requirements.verify_options)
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

        def identity_from(completion, claims, assurance)
          fields = @loaded.claim_map.map(claims)
          subject = fields[:subject]
          raise OAuth2::LoginError, NO_SUBJECT unless subject.is_a?(String) && !subject.empty?

          build_identity(issuer: claims[ISSUER_PARAM], fields:, claims:, tokens: kept_tokens(completion.tokens),
                         return_to: completion.return_to, **assurance)
        end

        # The authentication context of the verified id_token (OIDC Core 2), never read from userinfo.
        def assurance(claims)
          { acr: claims[ACR].is_a?(String) ? claims[ACR] : nil, amr: amr_of(claims), auth_time: auth_time_of(claims) }
        end

        def amr_of(claims) = claims[AMR].is_a?(Array) ? claims[AMR].grep(String) : []

        def auth_time_of(claims) = claims[AUTH_TIME].is_a?(Integer) ? Time.at(claims[AUTH_TIME]).utc : nil
      end
    end
  end
end
