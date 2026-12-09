# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Boto
  class CredentialsKeySourceTest < Minitest::Test
    ENV_KEY = "c" * 64
    FILE_KEY = "d" * 64

    def test_env_wins_over_the_file
      Dir.mktmpdir do |dir|
        path = write_key(dir, FILE_KEY)

        assert_equal ENV_KEY, Credentials::KeySource.key(env: { "BOTO_MASTER_KEY" => ENV_KEY }, path:)
      end
    end

    def test_blank_env_falls_back_to_the_file
      Dir.mktmpdir do |dir|
        path = write_key(dir, FILE_KEY)

        assert_equal FILE_KEY, Credentials::KeySource.key(env: { "BOTO_MASTER_KEY" => "  " }, path:)
      end
    end

    def test_file_with_trailing_newline_is_stripped
      Dir.mktmpdir do |dir|
        path = write_key(dir, "#{FILE_KEY}\n")

        assert_equal FILE_KEY, Credentials::KeySource.key(env: {}, path:)
      end
    end

    def test_no_env_and_no_file_returns_nil
      Dir.mktmpdir do |dir|
        assert_nil Credentials::KeySource.key(env: {}, path: File.join(dir, "master.key"))
      end
    end

    def test_invalid_format_raises_invalid_key
      error = assert_raises(Credentials::InvalidKey) do
        Credentials::KeySource.key(env: { "BOTO_MASTER_KEY" => "nao-hex" }, path: "/nonexistent")
      end

      assert_equal "master key must be 64 hex characters", error.message
    end

    def test_generate_matches_the_key_pattern
      key = Credentials::KeySource.generate

      assert_match Credentials::KeySource::KEY_PATTERN, key
      assert_equal 64, key.length
    end

    private

    def write_key(dir, content)
      File.join(dir, "master.key").tap { |path| File.write(path, content) }
    end
  end
end
