# frozen_string_literal: true

require "securerandom"

module Boto
  class Credentials
    # Finds the master key: the BOTO_MASTER_KEY of the project env first, then config/master.key.
    module KeySource
      ENV_NAME = "BOTO_MASTER_KEY"
      KEY_PATTERN = /\A\h{64}\z/
      KEY_BYTES = 32
      INVALID_MESSAGE = "master key must be 64 hex characters"

      def self.key(env:, path:)
        key = clean(env[ENV_NAME]) || clean(read_file(path))
        return nil if key.nil?
        raise InvalidKey, INVALID_MESSAGE unless KEY_PATTERN.match?(key)

        key
      end

      def self.generate = SecureRandom.hex(KEY_BYTES)

      def self.clean(value)
        stripped = value.to_s.strip
        stripped unless stripped.empty?
      end

      def self.read_file(path)
        ::File.read(path) if ::File.file?(path)
      end

      private_class_method :clean, :read_file
    end
  end
end
