# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "tmpdir"

class Boto::CLI::Warnings::CredentialsKeyTest < Minitest::Test
  PROJECT = Struct.new(:name, :path).new("orders", "apps/orders")
  KEY_PATH = "apps/orders/config/master.key"
  ENCRYPTED_PATH = "apps/orders/config/credentials.yml.enc"
  IGNORE_RULE = "*.key\n"
  EXPOSED_MESSAGE = "orders: config/master.key is exposed to git (not ignored, or in the index); " \
                    "add *.key to .gitignore and run git rm --cached #{KEY_PATH}"
  UNREADABLE_MESSAGE = "orders: config/credentials.yml.enc could not be read with the local key " \
                       "(credentials could not be decrypted: wrong key or corrupted file)"
  MISSING_GIT_RUNNER = ->(*_args) { raise Errno::ENOENT }

  def test_key_not_ignored_by_git_warns
    require_git
    Dir.mktmpdir do |root|
      git(root, "init", "-q")
      write(root, KEY_PATH, Boto::Credentials::KeySource.generate)

      assert_equal [EXPOSED_MESSAGE], warnings(root)
    end
  end

  def test_key_ignored_by_gitignore_is_quiet
    require_git
    Dir.mktmpdir do |root|
      git(root, "init", "-q")
      write(root, ".gitignore", IGNORE_RULE)
      write(root, KEY_PATH, Boto::Credentials::KeySource.generate)

      assert_empty warnings(root)
    end
  end

  def test_ignored_key_added_to_the_index_warns
    require_git
    Dir.mktmpdir do |root|
      git(root, "init", "-q")
      write(root, ".gitignore", IGNORE_RULE)
      write(root, KEY_PATH, Boto::Credentials::KeySource.generate)
      git(root, "add", "-f", KEY_PATH)

      assert_equal [EXPOSED_MESSAGE], warnings(root)
    end
  end

  def test_key_outside_a_git_repository_is_quiet
    Dir.mktmpdir do |root|
      write(root, KEY_PATH, Boto::Credentials::KeySource.generate)

      assert_empty warnings(root)
    end
  end

  def test_missing_git_binary_is_quiet
    Dir.mktmpdir do |root|
      write(root, KEY_PATH, Boto::Credentials::KeySource.generate)

      assert_empty warnings(root, runner: MISSING_GIT_RUNNER)
    end
  end

  def test_credentials_that_do_not_open_with_the_local_key_warn
    Dir.mktmpdir do |root|
      write_encrypted(root, Boto::Credentials::KeySource.generate)
      write(root, KEY_PATH, Boto::Credentials::KeySource.generate)

      assert_equal [UNREADABLE_MESSAGE], warnings(root)
    end
  end

  def test_credentials_that_open_with_the_local_key_are_quiet
    Dir.mktmpdir do |root|
      key = Boto::Credentials::KeySource.generate
      write_encrypted(root, key)
      write(root, KEY_PATH, key)

      assert_empty warnings(root)
    end
  end

  def test_credentials_open_with_the_env_key
    Dir.mktmpdir do |root|
      key = Boto::Credentials::KeySource.generate
      write_encrypted(root, key)

      assert_empty warnings(root, env: { "BOTO_MASTER_KEY" => key })
    end
  end

  def test_without_a_local_key_is_quiet
    Dir.mktmpdir do |root|
      write_encrypted(root, Boto::Credentials::KeySource.generate)

      assert_empty warnings(root)
    end
  end

  private

  def warnings(root, env: {}, runner: Open3.method(:capture2e))
    Boto::CLI::Warnings::CredentialsKey.new(project: PROJECT, root: root, env: env, runner: runner).warnings
  end

  def write_encrypted(root, key)
    Boto::Credentials::Store.write(enc_path: File.join(root, ENCRYPTED_PATH), key: key, yaml_text: "a: 1\n")
  end

  def require_git
    skip "git is not installed" unless system("git", "--version", out: File::NULL, err: File::NULL)
  end

  def git(root, *args)
    system("git", "-C", root, *args, out: File::NULL, err: File::NULL)
  end

  def write(root, relative_path, content)
    path = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
