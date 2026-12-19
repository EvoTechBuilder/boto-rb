# frozen_string_literal: true

require "openssl"
require "rack/utils"

module Boto
  module Oidc
    class IdToken
      # The at_hash of OIDC Core 3.1.3.6: the left half of the hash of the access token, in base64url without padding.
      # The hash follows the id_token's alg: 256, 384 or 512 bits; EdDSA uses SHA-512.
      class AtHash
        DIGESTS = { "256" => "SHA256", "384" => "SHA384", "512" => "SHA512" }.freeze
        EDDSA = "EdDSA"
        EDDSA_DIGEST = "SHA512"
        BASE64_PAD = "="

        def self.valid?(at_hash, access_token, algorithm)
          digest = digest_name(algorithm)
          return false unless digest && at_hash.is_a?(String)

          expected = encode(OpenSSL::Digest.digest(digest, access_token))
          Rack::Utils.secure_compare(expected, at_hash)
        end

        def self.digest_name(algorithm)
          return EDDSA_DIGEST if algorithm == EDDSA

          DIGESTS[algorithm.to_s[-3..]]
        end

        def self.encode(digest)
          half = digest.byteslice(0, digest.bytesize / 2)
          [half].pack("m0").tr("+/", "-_").delete(BASE64_PAD)
        end

        private_class_method :digest_name, :encode
      end
    end
  end
end
