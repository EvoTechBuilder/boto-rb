# frozen_string_literal: true

require "jwt"

module Boto
  module Oidc
    class IdToken
      # The id_token of a refresh (OIDC Core 12.2): it is checked as any id_token, then compared with the one of the
      # login. The login's token may be expired by now, so its claims are read without checking them again.
      class RefreshCheck
        SAME_CLAIMS = %w[iss sub azp].freeze
        MISMATCH = "refreshed id_token %<claim>s does not match"

        def initialize(id_token)
          @id_token = id_token
        end

        # original_token nil (a login with no id_token) checks the new token alone.
        def verify(new_token, original_token = nil)
          claims = @id_token.verify(new_token, nonce: nil, max_age: false)
          check_same(claims, original_claims(original_token)) if original_token
          claims
        end

        private

        def original_claims(token) = JWT.decode(token, nil, false).first

        def check_same(claims, original)
          SAME_CLAIMS.each { |claim| mismatch!(claim) unless claims[claim] == original[claim] }
          mismatch!("aud") unless audiences(claims) == audiences(original)
          mismatch!("auth_time") if original.key?("auth_time") && claims["auth_time"] != original["auth_time"]
          mismatch!("nonce") if claims["nonce"] && claims["nonce"] != original["nonce"]
        end

        # aud is a String or an Array; the order of the audiences does not matter.
        def audiences(claims) = Array(claims["aud"]).sort

        def mismatch!(claim) = raise(Boto::OAuth2::LoginError, format(MISMATCH, claim:))
      end
    end
  end
end
