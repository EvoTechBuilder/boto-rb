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
      def self.parse(text, path:, env_name:, env:, project_dir: nil)
        ConnectionSettings.build(environment_block(text, path, env_name, env), path: path, project_dir: project_dir)
      end

      def self.load(path, env_name:, env:, project_dir: nil)
        parse(File.read(path, encoding: Encoding::UTF_8), path: path, env_name: env_name, env: env, project_dir: project_dir)
      end

      def self.environment_block(text, path, env_name, env)
        data = YAML.safe_load(ERB.new(text).result_with_hash(env: DeferredEnv.new(env)), permitted_classes: [], aliases: false)
        block = data.is_a?(Hash) ? data[env_name] : nil
        raise Error, format(ENVIRONMENT_MESSAGE, path: path, env: env_name) unless block.is_a?(Hash)

        check_missing!(block, path)
        block
      rescue Psych::Exception, NameError => error
        raise Error, format(PARSE_MESSAGE, path: path, error: error.class), cause: nil
      end

      # Only the chosen environment needs its variables: production's DATABASE_URL must not break a dev boot.
      def self.check_missing!(block, path)
        block.each_value do |value|
          key = DeferredEnv.missing_key(value)
          raise Error, %(#{path}: key not found: "#{key}") if key
        end
      end

      private_class_method :environment_block, :check_missing!
    end
  end
end
