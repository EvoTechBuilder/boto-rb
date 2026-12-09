# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Credentials::MasterKeyTest < Minitest::Test
  ENV_NAME = "BOTO_MASTER_KEY"

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_fetch_is_nil_without_env_or_file
    assert_nil master_key({}).fetch
  end

  def test_create_writes_an_owner_only_file_that_fetch_reads_back
    key = master_key({}).create

    assert_equal key, master_key({}).fetch
    assert_equal 0o600, File.stat(path).mode & 0o777
  end

  def test_the_env_key_wins_over_the_file
    env_key = ::Boto::Credentials::KeySource.generate
    master_key({}).create

    assert_equal env_key, master_key({ ENV_NAME => env_key }).fetch
  end

  def test_the_key_of_the_project_env_file_is_used
    key = ::Boto::Credentials::KeySource.generate
    File.write(File.join(@dir, ".env"), "#{ENV_NAME}=#{key}\n")

    assert_equal key, master_key({}).fetch
  end

  private

  def path = File.join(@dir, "config", "master.key")

  def master_key(env) = Boto::CLI::Credentials::MasterKey.new(@dir, env: env, env_name: "development")
end
