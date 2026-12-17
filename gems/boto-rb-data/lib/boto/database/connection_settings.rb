# frozen_string_literal: true

module Boto
  module Database
    # One environment's block of config/database.yml: a url, separate fields, or both (the fields win, see
    # OrmUrl), plus the pool size. Messages name the keys, never their values, so a password does not
    # reach the boot report.
    class ConnectionSettings
      Settings = Data.define(:url, :options, :pool)

      URL_KEY = "url"
      POOL_KEY = "pool"
      ADAPTER_KEY = "adapter"
      USER_KEY = "user"
      DRIVER_OPTIONS_KEY = "driver_options"
      FIELDS = %w[adapter host port database username password pool_timeout prepared_statements].freeze
      POSTGRES_OPTIONS = %w[sslmode sslrootcert connect_timeout search_path encoding application_name].freeze
      OPTION_KEYS = [*FIELDS, *POSTGRES_OPTIONS, DRIVER_OPTIONS_KEY].freeze
      KNOWN_KEYS = [URL_KEY, POOL_KEY, *OPTION_KEYS].freeze
      DEFAULT_POOL = 5
      UNKNOWN_KEY_MESSAGE = "%<path>s: unknown key %<keys>s"
      USER_MESSAGE = %(%<path>s: unknown key "user" (use username))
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
        Values.check!(@block, @path)
        Settings.new(url: url, options: options, pool: pool)
      end

      private

      def check_keys!
        unknown = @block.keys.map(&:to_s) - KNOWN_KEYS
        return if unknown.empty?
        raise ConfigFile::Error, format(USER_MESSAGE, path: @path) if unknown.include?(USER_KEY)

        raise ConfigFile::Error, format(UNKNOWN_KEY_MESSAGE, path: @path, keys: quoted(unknown))
      end

      def url
        return unless url?

        value = @block[URL_KEY]
        return SqliteUrl.anchor(value, @project_dir) if value.is_a?(String) && !value.strip.empty?

        raise ConfigFile::Error, format(URL_MESSAGE, path: @path)
      end

      def options
        raise ConfigFile::Error, format(ADAPTER_MESSAGE, path: @path) unless url? || @block.key?(ADAPTER_KEY)

        @block.slice(*OPTION_KEYS).transform_keys(&:to_sym)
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
