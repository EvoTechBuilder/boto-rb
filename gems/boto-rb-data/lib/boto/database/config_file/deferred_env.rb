# frozen_string_literal: true

module Boto
  module Database
    class ConfigFile
      # The project env as the ERB of database.yml sees it. A fetch without a default and without the variable
      # leaves a marker instead of raising, so only the environment that is read can fail on it.
      class DeferredEnv
        MARKER = "__boto_missing_env__:"
        MARKER_PATTERN = /\A__boto_missing_env__:(.+)\z/

        def self.missing_key(value)
          value.is_a?(String) ? MARKER_PATTERN.match(value)&.[](1) : nil
        end

        def initialize(env)
          @env = env
        end

        def fetch(key, *default)
          return @env.fetch(key, *default) if @env.key?(key) || !default.empty?

          "#{MARKER}#{key}"
        end

        def [](key) = @env[key]

        def key?(key) = @env.key?(key)
      end
    end
  end
end
