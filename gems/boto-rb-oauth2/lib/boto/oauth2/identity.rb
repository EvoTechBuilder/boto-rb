# frozen_string_literal: true

module Boto
  module OAuth2
    # The identity of a provider login. tokens hold the provider's secrets, so inspect and to_s show only who the
    # identity is. acr, amr and auth_time are the authentication context the provider reported (nil or empty when it
    # sent none).
    Identity = Data.define(:provider, :issuer, :subject, :email, :email_verified, :name, :roles, :claims, :tokens,
                           :return_to, :acr, :amr, :auth_time) do
      def initialize(roles: [], claims: {}, tokens: {}, amr: [], acr: nil, auth_time: nil, **attributes)
        super(roles: roles.freeze, claims: claims.freeze, tokens: tokens.freeze, amr: amr.freeze, acr:, auth_time:,
              **attributes)
      end

      def inspect = "#<#{self.class} provider=#{provider.inspect} issuer=#{issuer.inspect} subject=#{subject.inspect}>"

      alias_method :to_s, :inspect
    end
  end
end
