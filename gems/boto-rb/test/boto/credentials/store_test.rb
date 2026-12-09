# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Boto
  class CredentialsStoreTest < Minitest::Test
    KEY = "e" * 64
    NAMES = Credentials::Environments::DEFAULT_NAMES

    def test_write_then_read_round_trips_the_mapping
      Dir.mktmpdir do |dir|
        enc_path = File.join(dir, "config", "credentials.yml.enc")
        Credentials::Store.write(enc_path:, key: KEY, yaml_text: "aws:\n  key: abc\n")

        assert_equal({ "aws" => { "key" => "abc" } }, Credentials::Store.read(enc_path:, key: KEY))
      end
    end

    def test_write_rejects_invalid_yaml_without_creating_the_file
      Dir.mktmpdir do |dir|
        enc_path = File.join(dir, "credentials.yml.enc")

        assert_raises(Credentials::InvalidContent) do
          Credentials::Store.write(enc_path:, key: KEY, yaml_text: "a: [unclosed")
        end
        refute_path_exists enc_path
      end
    end

    def test_write_rejects_a_non_mapping_without_creating_the_file
      Dir.mktmpdir do |dir|
        enc_path = File.join(dir, "credentials.yml.enc")

        error = assert_raises(Credentials::InvalidContent) do
          Credentials::Store.write(enc_path:, key: KEY, yaml_text: "- one\n- two\n")
        end
        assert_equal "credentials must be a YAML mapping", error.message
        refute_path_exists enc_path
      end
    end

    def test_syntax_error_message_carries_the_class_not_the_content
      error = assert_raises(Credentials::InvalidContent) { Credentials::Store.parse("secret: [oops") }

      assert_includes error.message, "Psych::SyntaxError"
      refute_includes error.message, "secret"
    end

    def test_write_leaves_no_tmp_file
      Dir.mktmpdir do |dir|
        enc_path = File.join(dir, "credentials.yml.enc")
        Credentials::Store.write(enc_path:, key: KEY, yaml_text: "a: 1\n")

        assert_equal ["credentials.yml.enc"], Dir.children(dir)
      end
    end

    def test_load_without_file_returns_empty_credentials
      Dir.mktmpdir do |dir|
        credentials = load(dir)

        assert_predicate credentials, :empty?
        assert_raises(KeyError) { credentials.fetch(:aws) }
      end
    end

    def test_load_with_file_but_no_key_returns_missing_key_state
      Dir.mktmpdir do |dir|
        write_enc(dir, "a: 1\n")
        credentials = load(dir)

        error = assert_raises(Credentials::MissingKey) { credentials.fetch(:a) }
        assert_equal "pedidos: config/credentials.yml.enc needs BOTO_MASTER_KEY or config/master.key", error.message
      end
    end

    def test_load_decrypts_and_merges_the_environment_block
      Dir.mktmpdir do |dir|
        write_enc(dir, "aws: x\nproduction:\n  aws: y\n  stripe: z\ndevelopment:\n  stripe: dev\n")
        credentials = load(dir, env: { "BOTO_MASTER_KEY" => KEY }, env_name: "production")

        assert_equal "y", credentials.fetch(:aws)
        assert_equal "z", credentials.fetch(:stripe)
        assert_nil credentials.dig(:development)
      end
    end

    private

    def write_enc(dir, yaml_text)
      FileUtils.mkdir_p(File.join(dir, "config"))
      Credentials::Store.write(enc_path: File.join(dir, "config", "credentials.yml.enc"), key: KEY, yaml_text:)
    end

    def load(dir, env: {}, env_name: "production")
      Credentials::Store.load(project: "pedidos", dir:, env:, env_name:, environment_names: NAMES)
    end
  end
end
