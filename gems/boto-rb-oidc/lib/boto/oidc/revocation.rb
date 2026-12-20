# frozen_string_literal: true

module Boto
  module Oidc
    # RFC 7009: revokes a refresh_token at the revocation_endpoint, with the client authentication the token request
    # uses. The answer says nothing about the token, so only the status of the reply is checked.
    class Revocation < OAuth2::TokenRequest
      TOKEN_TYPE_HINT = "refresh_token"

      def revoke(token)
        response = @http.post(@token_url, form: form_for("token" => token, "token_type_hint" => TOKEN_TYPE_HINT),
                                          headers: request_headers)
        check_status!(response.status, payload_of(response))
        nil
      end
    end
  end
end
