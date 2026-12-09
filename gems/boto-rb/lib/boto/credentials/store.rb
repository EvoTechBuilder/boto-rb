# frozen_string_literal: true

require "fileutils"
require "yaml"

module Boto
  class Credentials
    # Reads and writes config/credentials.yml.enc, and builds the credentials of a project at boot.
    module Store
      RELATIVE_PATH = ::File.join("config", "credentials.yml.enc")
      KEY_RELATIVE_PATH = ::File.join("config", "master.key")
      TMP_SUFFIX = ".tmp"
      NOT_A_MAPPING_MESSAGE = "credentials must be a YAML mapping"
      SYNTAX_MESSAGE = "credentials could not be parsed: %<error>s"
      MISSING_KEY_MESSAGE = "%<project>s: config/credentials.yml.enc needs BOTO_MASTER_KEY or config/master.key"

      def self.read(enc_path:, key:) = parse(Cipher.decrypt(::File.read(enc_path), key))

      def self.parse(yaml_text)
        data = YAML.safe_load(yaml_text, permitted_classes: [], aliases: false)
        return {} if data.nil?
        raise InvalidContent, NOT_A_MAPPING_MESSAGE unless data.is_a?(Hash)

        data
      rescue Psych::Exception => e
        raise InvalidContent.new(format(SYNTAX_MESSAGE, error: e.class.name)), cause: nil
      end

      def self.write(enc_path:, key:, yaml_text:)
        parse(yaml_text)
        FileUtils.mkdir_p(::File.dirname(enc_path))
        tmp_path = "#{enc_path}#{TMP_SUFFIX}"
        ::File.write(tmp_path, Cipher.encrypt(yaml_text, key))
        ::File.rename(tmp_path, enc_path)
      end

      def self.load(project:, dir:, env:, env_name:, environment_names:)
        enc_path = ::File.join(dir, RELATIVE_PATH)
        return Credentials.empty(project:) unless ::File.file?(enc_path)

        key = KeySource.key(env:, path: ::File.join(dir, KEY_RELATIVE_PATH))
        return Credentials.missing_key(project:, message: format(MISSING_KEY_MESSAGE, project:)) if key.nil?

        data = Environments.merge(read(enc_path:, key:), env_name:, names: environment_names)
        Credentials.new(data, project:)
      end
    end
  end
end
