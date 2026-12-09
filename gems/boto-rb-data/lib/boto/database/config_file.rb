# frozen_string_literal: true

require "erb"
require "yaml"

module Boto
  module Database
    # Reads config/database.yml: the block of one environment, after ERB runs with the project's Boto::Env and
    # the project's Boto::Credentials.
    class ConfigFile
      class Error < StandardError; end

      RELATIVE_PATH = File.join("config", "database.yml")
      ENVIRONMENT_MESSAGE = %(%<path>s: no "%<env>s" environment)
      PARSE_MESSAGE = "%<path>s: could not be parsed (%<error>s)"
      MISSING_ENV_MESSAGE = %(%<path>s: key not found: "%<key>s")
      MISSING_CREDENTIALS_MESSAGE = "%<path>s: %<reason>s"

      # Pure: takes the text, so the parsing is tested without a file.
      def self.parse(text, path:, env_name:, env:, project_dir: nil, credentials: nil)
        block = environment_block(text, path: path, env_name: env_name, env: env, credentials: credentials)
        ConnectionSettings.build(block, path: path, project_dir: project_dir)
      end

      def self.load(path, env_name:, env:, project_dir: nil, credentials: nil)
        text = File.read(path, encoding: Encoding::UTF_8)
        parse(text, path: path, env_name: env_name, env: env, project_dir: project_dir, credentials: credentials)
      end

      def self.environment_block(text, path:, env_name:, env:, credentials:)
        data = YAML.safe_load(render(text, env, credentials), permitted_classes: [], aliases: false)
        block = data.is_a?(Hash) ? data[env_name] : nil
        raise Error, format(ENVIRONMENT_MESSAGE, path: path, env: env_name) unless block.is_a?(Hash)

        check_missing!(block, path)
        block
      rescue Psych::Exception, NameError => error
        raise Error, format(PARSE_MESSAGE, path: path, error: error.class), cause: nil
      end

      def self.render(text, env, credentials)
        bindings = { env: DeferredEnv.new(env), credentials: DeferredCredentials.new(credentials || empty_credentials) }
        ERB.new(text).result_with_hash(bindings)
      end

      def self.empty_credentials = Boto::Credentials.empty(project: nil)

      # Only the chosen environment needs its variables: production's DATABASE_URL must not break a dev boot.
      # Nested values count too: a secret inside driver_options must not reach the driver as a marker.
      def self.check_missing!(block, path)
        block.each_value do |value|
          next check_missing!(value, path) if value.is_a?(Hash)

          key = DeferredEnv.missing_key(value)
          raise Error, format(MISSING_ENV_MESSAGE, path: path, key: key) if key

          reason = DeferredCredentials.missing_reason(value)
          raise Error, format(MISSING_CREDENTIALS_MESSAGE, path: path, reason: reason) if reason
        end
      end

      private_class_method :environment_block, :render, :empty_credentials, :check_missing!
    end
  end
end
