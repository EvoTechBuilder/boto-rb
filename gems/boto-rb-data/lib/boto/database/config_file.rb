# frozen_string_literal: true

require "yaml"

module Boto
  module Database
    # Reads config/database.yml: the block of one environment, after ERB runs with the project's Boto::Env and
    # the project's Boto::Credentials (the ERB and the deferred misses live in Boto::YamlConfig).
    class ConfigFile
      Error = Boto::YamlConfig::Error

      RELATIVE_PATH = File.join("config", "database.yml")
      ENVIRONMENT_MESSAGE = %(%<path>s: no "%<env>s" environment)
      PARSE_MESSAGE = "%<path>s: could not be parsed (%<error>s)"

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
        data = YamlConfig.load(text, env: env, credentials: credentials, env_name: env_name)
        block = data.is_a?(Hash) ? data[env_name] : nil
        raise Error, format(ENVIRONMENT_MESSAGE, path: path, env: env_name) unless block.is_a?(Hash)

        YamlConfig.check_block!(block, path: path)
        block
      rescue Psych::Exception, NameError => error
        raise Error, format(PARSE_MESSAGE, path: path, error: error.class), cause: nil
      end

      private_class_method :environment_block
    end
  end
end
