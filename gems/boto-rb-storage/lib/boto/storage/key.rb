# frozen_string_literal: true

module Boto
  module Storage
    # Object keys are "<prefix>/<uuid v7>.<ext>". The extension comes from the
    # content type, never from the client's file name.
    class Key
      PREFIX = %r{\A[a-z0-9_-]+(?:/[a-z0-9_-]+)*\z}
      VALID = %r{\A(?:[a-z0-9_-]+/)*
                  [0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
                  (?:\.[a-z0-9]+)?\z}x

      # Builds a new key. Without a prefix the key is just the file name.
      def self.generate(prefix:, content_type:)
        name = "#{SecureRandom.uuid_v7}#{extension_suffix(content_type)}"
        return name if prefix.nil?

        "#{checked_prefix(prefix)}/#{name}"
      end

      # Returns the key when it is safe to use as a path, otherwise raises InvalidKey.
      def self.validate!(key)
        return key if key.is_a?(String) && VALID.match?(key)

        raise InvalidKey, "invalid storage key: #{key.inspect}"
      end

      def self.checked_prefix(prefix)
        return prefix if prefix.is_a?(String) && PREFIX.match?(prefix)

        raise InvalidKey, "invalid storage key prefix: #{prefix.inspect}"
      end

      def self.extension_suffix(content_type)
        extension = Array(Marcel::TYPE_EXTS[content_type]).first
        extension ? ".#{extension}" : ""
      end

      private_class_method :checked_prefix, :extension_suffix
    end
  end
end
