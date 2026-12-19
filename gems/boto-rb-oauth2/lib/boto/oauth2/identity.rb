# frozen_string_literal: true

module Boto
  module OAuth2
    # The identity of a provider login. tokens hold the provider's secrets, so inspect and to_s show only who the
    # identity is.
    Identity = Data.define(:provider, :issuer, :subject, :email, :email_verified, :name, :roles, :claims, :tokens,
                           :return_to) do
      def initialize(roles: [], claims: {}, tokens: {}, **attributes)
        super(roles: roles.freeze, claims: claims.freeze, tokens: tokens.freeze, **attributes)
      end

      def inspect = "#<#{self.class} provider=#{provider.inspect} issuer=#{issuer.inspect} subject=#{subject.inspect}>"

      alias_method :to_s, :inspect
    end
  end
end
