# frozen_string_literal: true

require "openssl"
require "securerandom"

module Boto
  module OAuth2
    # Proof Key for Code Exchange (RFC 7636). Only the challenge goes to the provider; the verifier stays in the
    # session.
    class Pkce
      METHODS = { s256: "S256", plain: "plain" }.freeze
      # 32 random bytes encode to 43 characters, the minimum length RFC 7636 allows for a verifier.
      VERIFIER_BYTES = 32
      Challenge = Data.define(:verifier, :challenge, :challenge_method) do
        def inspect = "#<#{self.class} challenge_method=#{challenge_method.inspect}>"

        alias_method :to_s, :inspect
      end

      def initialize(kind, random: SecureRandom)
        raise ArgumentError, "pkce must be :s256, :plain or false" unless kind == false || METHODS.key?(kind)

        @kind = kind
        @random = random
      end

      # nil when PKCE is off.
      def generate
        return unless @kind

        verifier = @random.urlsafe_base64(VERIFIER_BYTES)
        Challenge.new(verifier: verifier, challenge: challenge_for(verifier), challenge_method: METHODS.fetch(@kind))
      end

      private

      def challenge_for(verifier)
        return verifier if @kind == :plain

        base64url(OpenSSL::Digest.digest("SHA256", verifier))
      end

      # pack("m0") is base64 without line breaks; the url alphabet and no padding are what RFC 7636 asks for.
      def base64url(bytes) = [bytes].pack("m0").tr("+/", "-_").delete("=")
    end
  end
end
