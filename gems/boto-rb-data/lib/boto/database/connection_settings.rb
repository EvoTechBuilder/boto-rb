# frozen_string_literal: true

module Boto
  module Database
    # One environment's block of config/database.yml: either a url or separate fields, plus the pool size.
    # Messages name the keys, never their values, so a password does not reach the boot report.
    class ConnectionSettings
      Settings = Data.define(:target, :pool)

      URL_KEY = "url"
      POOL_KEY = "pool"
      FIELDS = %w[adapter host port database user password].freeze
      KNOWN_KEYS = [URL_KEY, POOL_KEY, *FIELDS].freeze
      DEFAULT_POOL = 5
      UNKNOWN_KEY_MESSAGE = "%<path>s: unknown key %<keys>s"
      MIXED_MESSAGE = "%<path>s: url cannot be combined with %<keys>s"
      ADAPTER_MESSAGE = "%<path>s: adapter is required when there is no url"
      URL_MESSAGE = "%<path>s: url must be a non-empty String"
      POOL_MESSAGE = "%<path>s: pool must be a positive Integer"

      def self.build(block, path:, project_dir: nil) = new(block, path, project_dir).settings

      def initialize(block, path, project_dir)
        @block = block
        @path = path
        @project_dir = project_dir
      end

      def settings
        check_keys!
        Settings.new(target: target, pool: pool)
      end

      private

      def check_keys!
        unknown = @block.keys.map(&:to_s) - KNOWN_KEYS
        raise ConfigFile::Error, format(UNKNOWN_KEY_MESSAGE, path: @path, keys: quoted(unknown)) if unknown.any?
        return unless url? && (@block.keys.map(&:to_s) & FIELDS).any?

        raise ConfigFile::Error, format(MIXED_MESSAGE, path: @path, keys: quoted(@block.keys.map(&:to_s) & FIELDS))
      end

      def target
        return url if url?
        raise ConfigFile::Error, format(ADAPTER_MESSAGE, path: @path) unless @block.key?("adapter")

        @block.slice(*FIELDS).transform_keys(&:to_sym)
      end

      def url
        value = @block[URL_KEY]
        return SqliteUrl.anchor(value, @project_dir) if value.is_a?(String) && !value.strip.empty?

        raise ConfigFile::Error, format(URL_MESSAGE, path: @path)
      end

      def url? = @block.key?(URL_KEY)

      def pool
        value = @block.fetch(POOL_KEY, DEFAULT_POOL)
        return value if value.is_a?(Integer) && value.positive?

        raise ConfigFile::Error, format(POOL_MESSAGE, path: @path)
      end

      def quoted(keys) = keys.map(&:inspect).join(", ")
    end
  end
end
