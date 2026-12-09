# frozen_string_literal: true

module Boto
  module Database
    class ConfigFile
      # The project credentials as the ERB of database.yml sees them. A key or master key that is missing leaves a
      # marker instead of raising, so only the environment that is read can fail on it. The marker has no ": " and
      # no value, so it stays a valid YAML scalar wherever the ERB puts it.
      class DeferredCredentials
        MARKER = "__boto_missing_credentials__:"
        MARKER_PATTERN = /\A#{MARKER}(.+)\z/
        KEY_PREFIX = "key:"
        MASTER_KEY = "master_key"
        KEY_REASON = "credentials key not found: %<key>s"
        MASTER_KEY_REASON = "credentials master key not found"

        def self.missing_reason(value)
          payload = value.is_a?(String) && MARKER_PATTERN.match(value)&.[](1)
          return unless payload

          payload == MASTER_KEY ? MASTER_KEY_REASON : format(KEY_REASON, key: payload.delete_prefix(KEY_PREFIX))
        end

        def initialize(credentials)
          @credentials = credentials
        end

        def fetch(*path)
          @credentials.fetch(*path)
        rescue KeyError
          marker("#{KEY_PREFIX}#{path.join(".")}")
        rescue Boto::Credentials::MissingKey
          marker(MASTER_KEY)
        end

        def dig(*path)
          @credentials.dig(*path)
        rescue Boto::Credentials::MissingKey
          marker(MASTER_KEY)
        end

        private

        def marker(payload) = "#{MARKER}#{payload}"
      end
    end
  end
end
