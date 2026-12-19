# frozen_string_literal: true

module Boto
  module Oidc
    class Login
      # Reads the userinfo endpoint with the access token. Its sub must be the id_token's, so a provider that answers
      # for another user is refused. The body never reaches the message.
      class Userinfo
        SUB = "sub"
        AUTHORIZATION = "authorization"
        BEARER_PREFIX = "Bearer "
        SUCCESS_STATUSES = (200..299)
        FAILED_REQUEST = "userinfo request failed (status %<status>d)"
        NOT_AN_OBJECT = "userinfo response is not an object"
        SUBJECT_MISMATCH = "userinfo sub does not match the id_token"

        def initialize(http:, url:)
          @http = http
          @url = url
        end

        def claims_for(access_token, subject)
          claims = checked_body(@http.get(@url, headers: { AUTHORIZATION => "#{BEARER_PREFIX}#{access_token}" }))
          raise OAuth2::LoginError, SUBJECT_MISMATCH unless claims[SUB] == subject

          claims
        end

        private

        def checked_body(response)
          status = response.status
          raise OAuth2::LoginError, format(FAILED_REQUEST, status:) unless SUCCESS_STATUSES.cover?(status)
          raise OAuth2::LoginError, NOT_AN_OBJECT unless response.body.is_a?(Hash)

          response.body
        end
      end
    end
  end
end
