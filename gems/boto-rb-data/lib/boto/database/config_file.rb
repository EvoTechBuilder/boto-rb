# frozen_string_literal: true

require "erb"
require "yaml"

module Boto
  module Database
    # Reads config/database.yml: the block of one environment, after ERB runs with the project's Boto::Env.
    class ConfigFile
      class Error < StandardError; end

      RELATIVE_PATH = File.join("config", "database.yml")
      ENVIRONMENT_MESSAGE = %(%<path>s: no "%<env>s" environment)
      PARSE_MESSAGE = "%<path>s: could not be parsed (%<error>s)"

      # Pure: takes the text, so the parsing is tested without a file.
      def self.parse(text, path:, env_name:, env:)
        ConnectionSettings.build(environment_block(text, path, env_name, env), path: path)
      end

      def self.load(path, env_name:, env:)
        parse(File.read(path), path: path, env_name: env_name, env: env)
      end

      def self.environment_block(text, path, env_name, env)
        data = YAML.safe_load(ERB.new(text).result_with_hash(env: env), permitted_classes: [], aliases: false)
        block = data.is_a?(Hash) ? data[env_name] : nil
        raise Error, format(ENVIRONMENT_MESSAGE, path: path, env: env_name) unless block.is_a?(Hash)

        block
      rescue KeyError => error
        # A missing variable in the ERB: its message names the variable, not a value.
        raise Error, "#{path}: #{error.message}", cause: nil
      rescue Psych::Exception, NameError => error
        raise Error, format(PARSE_MESSAGE, path: path, error: error.class), cause: nil
      end
      private_class_method :environment_block
    end
  end
end
