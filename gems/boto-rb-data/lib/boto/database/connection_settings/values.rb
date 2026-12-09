# frozen_string_literal: true

module Boto
  module Database
    class ConnectionSettings
      # Checks the keys that have a shape. Other values (strings, arrays) reach Sequel as they are.
      class Values
        PORT_KEY = "port"
        NUMBER_KEYS = %w[pool_timeout connect_timeout].freeze
        PORT_MESSAGE = "%<path>s: port must be a positive Integer or a non-empty String"
        NUMBER_MESSAGE = "%<path>s: %<key>s must be a positive number"
        DRIVER_OPTIONS_MESSAGE = "%<path>s: driver_options must be a Hash"

        def self.check!(block, path) = new(block, path).check!

        def initialize(block, path)
          @block = block
          @path = path
        end

        def check!
          check_port
          NUMBER_KEYS.each { check_number(_1) }
          check_driver_options
        end

        private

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

        def check_driver_options
          return unless @block.key?(ConnectionSettings::DRIVER_OPTIONS_KEY)
          return if @block[ConnectionSettings::DRIVER_OPTIONS_KEY].is_a?(Hash)

          raise ConfigFile::Error, format(DRIVER_OPTIONS_MESSAGE, path: @path)
        end
      end
    end
  end
end
