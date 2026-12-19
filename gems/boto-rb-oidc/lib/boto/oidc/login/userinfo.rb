# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # Reads the userinfo endpoint with the access token. The answer is JSON, or a signed JWT (OIDC Core 5.3.2) checked
      # with the id_token's keys, its iss and its aud. Its sub must be the id_token's, so a provider that answers for
      # another user is refused. The body never reaches the message.
      class Userinfo
        SUB = "sub"
        ISS = "iss"
        AUD = "aud"
        AUTHORIZATION = "authorization"
        BEARER_PREFIX = "Bearer "
        SUCCESS_STATUSES = (200..299)
        FAILED_REQUEST = "userinfo request failed (status %<status>d)"
        NOT_AN_OBJECT = "userinfo response is not an object"
        ENCRYPTED = "encrypted userinfo is not supported"
        SIGNATURE_INVALID = "userinfo signature is invalid"
        ISSUER_MISMATCH = "userinfo iss does not match the id_token"
        AUDIENCE_MISMATCH = "userinfo aud does not contain the client_id"
        SUBJECT_MISMATCH = "userinfo sub does not match the id_token"

        # verifier: the IdToken of the login, whose keys and algorithms check a signed userinfo.
        def initialize(http:, url:, verifier:)
          @http = http
          @url = url
          @verifier = verifier
        end

        # id_claims are the verified id_token's claims: the sub and the iss the userinfo must agree with.
        def claims_for(access_token, id_claims)
          body = checked_body(@http.get(@url, headers: { AUTHORIZATION => "#{BEARER_PREFIX}#{access_token}" }))
          claims = body.is_a?(String) ? signed_claims(body, id_claims) : body
          raise OAuth2::LoginError, SUBJECT_MISMATCH unless claims[SUB] == id_claims[SUB]

          claims
        end

        private

        def checked_body(response)
          status = response.status
          raise OAuth2::LoginError, format(FAILED_REQUEST, status:) unless SUCCESS_STATUSES.cover?(status)
          raise OAuth2::LoginError, NOT_AN_OBJECT unless response.body.is_a?(Hash) || response.body.is_a?(String)

          response.body
        end

        def signed_claims(token, id_claims)
          raise OAuth2::LoginError, ENCRYPTED if IdToken.encrypted?(token)

          claims = verified_payload(token)
          check_issuer(claims, id_claims[ISS])
          check_audience(claims)
          claims
        end

        def verified_payload(token)
          @verifier.verify_signature(token)
        rescue OAuth2::LoginError
          raise OAuth2::LoginError, SIGNATURE_INVALID
        end

        # The iss and aud are checked when the userinfo carries them; the signature is what makes them count.
        def check_issuer(claims, issuer)
          raise OAuth2::LoginError, ISSUER_MISMATCH if claims.key?(ISS) && claims[ISS] != issuer
        end

        def check_audience(claims)
          return unless claims.key?(AUD)
          raise OAuth2::LoginError, AUDIENCE_MISMATCH unless Array(claims[AUD]).include?(@verifier.audience)
        end
      end
    end
  end
end
