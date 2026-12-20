# frozen_string_literal: true

require "openssl"
require "securerandom"

module Boto
  module Security
    # scrypt password hashing. The stored hash carries its own salt and costs, so verify needs nothing else.
    module Password
      SCHEME = "$scrypt$v1$"
      DEFAULT_COST = { n: 2**15, r: 8, p: 1 }.freeze
      # Caps for costs read from a stored hash, so a forged hash cannot stall or exhaust the process.
      MAX_COST = { n: 2**20, r: 32, p: 16 }.freeze
      # scrypt allocates about 128 * N * r bytes; the default needs 32 MiB, and 256 MiB admits N=2^17 with r=8.
      MAX_MEMORY_BYTES = 256 * 1024 * 1024
      SCRYPT_BLOCK_BYTES = 128
      NO_PASSWORD = Object.new.freeze
      SALT_BYTES = 16
      KEY_BYTES = 32
      HASH_PATTERN = %r{\A\$scrypt\$v1\$(\d+)\$(\d+)\$(\d+)\$([A-Za-z0-9+/=]+)\$([A-Za-z0-9+/=]+)\z}

      # Without arguments it is still Module#hash, so the module keeps working as a Hash key.
      def self.hash(password = NO_PASSWORD, cost: DEFAULT_COST)
        return super() if password.equal?(NO_PASSWORD)
        raise ArgumentError, "password must be a non-empty String" unless valid_password?(password)
        raise ArgumentError, "invalid scrypt cost: #{cost}" unless valid_cost?(cost)

        salt = SecureRandom.random_bytes(SALT_BYTES)
        build_hash(cost, salt, derive(password, salt, cost))
      end

      def self.verify(password, hash)
        return false unless valid_password?(password)

        parsed = parse(hash)
        return false unless parsed

        Secrets.equal?(derive(password, parsed[:salt], parsed[:cost]), parsed[:key])
      rescue OpenSSL::KDF::KDFError
        false
      end

      def self.valid_password?(password)
        password.is_a?(String) && !password.empty?
      end

      # N must be a power of two above 1 for scrypt to accept it.
      def self.valid_cost?(cost)
        n = cost[:n]
        n > 1 && (n & (n - 1)).zero? && n <= MAX_COST[:n] &&
          cost[:r].between?(1, MAX_COST[:r]) && cost[:p].between?(1, MAX_COST[:p]) &&
          SCRYPT_BLOCK_BYTES * n * cost[:r] <= MAX_MEMORY_BYTES
      end

      def self.derive(password, salt, cost)
        OpenSSL::KDF.scrypt(password, salt: salt, N: cost[:n], r: cost[:r], p: cost[:p], length: KEY_BYTES)
      end

      def self.build_hash(cost, salt, key)
        "#{SCHEME}#{cost[:n]}$#{cost[:r]}$#{cost[:p]}$#{encode(salt)}$#{encode(key)}"
      end

      # Returns nil for anything that is not a well-formed, in-range hash.
      def self.parse(hash)
        match = HASH_PATTERN.match(hash) if hash.is_a?(String)
        return unless match

        n, r, p, salt, key = match.captures
        cost = { n: n.to_i, r: r.to_i, p: p.to_i }
        return unless valid_cost?(cost)

        { cost: cost, salt: decode(salt), key: decode(key) }
      rescue ArgumentError
        nil
      end

      # Strict base64 (no newlines), the same as Base64.strict_encode64 without the extra gem.
      def self.encode(bytes)
        [bytes].pack("m0")
      end

      def self.decode(text)
        text.unpack1("m0")
      end

      private_class_method :valid_password?, :valid_cost?, :derive, :build_hash, :parse, :encode, :decode
    end
  end
end
