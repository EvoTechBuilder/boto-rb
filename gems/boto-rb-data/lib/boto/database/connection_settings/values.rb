# frozen_string_literal: true

module Boto
  module Database
    class ConnectionSettings
      # Checks the keys that have a shape, and refuses MySQL. Other values (strings, arrays) reach OrmUrl as they are.
      class Values
        PORT_KEY = "port"
        NUMBER_KEYS = %w[pool_timeout connect_timeout].freeze
        BOOLEAN_KEYS = %w[prepared_statements].freeze
        PORT_MESSAGE = "%<path>s: port must be a positive Integer or a non-empty String"
        NUMBER_MESSAGE = "%<path>s: %<key>s must be a positive number"
        BOOLEAN_MESSAGE = "%<path>s: %<key>s must be true or false"
        DRIVER_OPTIONS_MESSAGE = "%<path>s: driver_options must be a Hash"
        MYSQL_ADAPTERS = %w[mysql mysql2 trilogy].freeze
        MYSQL_URL = %r{\A(mysql2?|trilogy)://}i
        MYSQL_MESSAGE = "%<path>s: MySQL is not supported since Boto 3.0: use SQLite or PostgreSQL"

        def self.check!(block, path) = new(block, path).check!

        def initialize(block, path)
          @block = block
          @path = path
        end

        def check!
          check_mysql
          check_port
          NUMBER_KEYS.each { check_number(it) }
          BOOLEAN_KEYS.each { check_boolean(it) }
          check_driver_options
        end

        private

        def check_mysql
          return unless MYSQL_ADAPTERS.include?(@block[ConnectionSettings::ADAPTER_KEY]) ||
                        MYSQL_URL.match?(@block[ConnectionSettings::URL_KEY].to_s)

          raise ConfigFile::Error, format(MYSQL_MESSAGE, path: @path)
        end

        def check_port
          return unless @block.key?(PORT_KEY)
          return if valid_port?(@block[PORT_KEY])

          raise ConfigFile::Error, format(PORT_MESSAGE, path: @path)
        end

        def valid_port?(value)
          (value.is_a?(Integer) && value.positive?) || (value.is_a?(String) && !value.strip.empty?)
        end

        def check_number(key)
          return unless @block.key?(key)
          return if @block[key].is_a?(Numeric) && @block[key].positive?

          raise ConfigFile::Error, format(NUMBER_MESSAGE, path: @path, key: key)
        end

        def check_boolean(key)
          return unless @block.key?(key)
          return if [true, false].include?(@block[key])

          raise ConfigFile::Error, format(BOOLEAN_MESSAGE, path: @path, key: key)
        end

        def check_driver_options
          return unless @block.key?(ConnectionSettings::DRIVER_OPTIONS_KEY)
          return if @block[ConnectionSettings::DRIVER_OPTIONS_KEY].is_a?(Hash)

          raise ConfigFile::Error, format(DRIVER_OPTIONS_MESSAGE, path: @path)
        end
      end
    end
  end
end
