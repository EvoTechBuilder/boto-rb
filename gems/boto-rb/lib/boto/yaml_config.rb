# frozen_string_literal: true

require "erb"
require "yaml"

module Boto
  # Renders a YAML config as ERB with the project's env and credentials, deferring their misses to the block
  # that reads them (check_block!), so one environment's missing variable does not break another.
  class YamlConfig
    class Error < StandardError; end

    MISSING_ENV_MESSAGE = %(%<path>s: key not found: "%<key>s")
    MISSING_CREDENTIALS_MESSAGE = "%<path>s: %<reason>s"

    # Pure: takes the text. Raises Psych::Exception or NameError on bad YAML or a bad ERB expression; the caller
    # decides how to name the file.
    def self.load(text, env:, credentials: nil, env_name: nil)
      YAML.safe_load(render(text, env: env, credentials: credentials, env_name: env_name),
                     permitted_classes: [], aliases: false)
    end

    def self.render(text, env:, credentials: nil, env_name: nil)
      bindings = {
        env: DeferredEnv.new(env),
        credentials: DeferredCredentials.new(credentials || empty_credentials),
        env_name: env_name
      }
      ERB.new(text).result_with_hash(bindings)
    end

    def self.empty_credentials = Boto::Credentials.empty(project: nil)

    # Only the chosen environment needs its variables. Nested values count too: a secret inside driver_options
    # must not reach the driver as a marker.
    def self.check_block!(block, path:)
      block.each_value do |value|
        next check_block!(value, path: path) if value.is_a?(Hash)

        key = DeferredEnv.missing_key(value)
        raise Error, format(MISSING_ENV_MESSAGE, path: path, key: key) if key

        reason = DeferredCredentials.missing_reason(value)
        raise Error, format(MISSING_CREDENTIALS_MESSAGE, path: path, reason: reason) if reason
      end
    end

    private_class_method :empty_credentials
  end
end
