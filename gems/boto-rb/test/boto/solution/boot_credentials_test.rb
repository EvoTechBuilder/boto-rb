# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

class Boto::BootCredentialsTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/environment", __dir__)
  KEY = "a" * 64
  WRONG_KEY = "b" * 64
  PROJECT_DIR = "apps/orders"
  CREDENTIALS_PATH = "#{PROJECT_DIR}/config/credentials.yml.enc"
  MASTER_KEY_PATH = "#{PROJECT_DIR}/config/master.key"
  RECORDER = "Boto::BootCredentialsTest::Recorder"
  KEYED = "Boto::BootCredentialsTest::Keyed"
  COMMON_AND_BLOCKS = <<~YAML
    label: common
    limit: 1
    development:
      label: development
    production:
      label: production
  YAML

  # Takes its label from the credentials of the project, so a test can see what the plugin was given.
  class Recorder < Boto::Plugin
    attr_reader :label

    def configure(label:) = @label = label
  end

  # Takes a credentials: option of its own, as :cors and the basic :auth do.
  class Keyed < Boto::Plugin
    attr_reader :credentials

    def configure(credentials:) = @credentials = credentials
  end

  def setup
    @root = Dir.mktmpdir("boto-credentials")
    FileUtils.cp_r(File.join(FIXTURE, "."), @root)
    @boots = []
  end

  def teardown
    @boots.each(&:shutdown)
    FileUtils.remove_entry(@root)
  end

  def test_configuration_merges_the_environment_block_over_the_common_keys
    write_credentials(COMMON_AND_BLOCKS)
    write(MASTER_KEY_PATH, KEY)

    config = build_boot.configuration("orders", env_name: "production")

    assert_equal ["production", 1], [config.credentials.fetch(:label), config.credentials.fetch(:limit)]
  end

  def test_plugins_file_reads_the_credentials_while_it_declares_the_plugin
    write_credentials(COMMON_AND_BLOCKS)
    write(MASTER_KEY_PATH, KEY)
    write("#{PROJECT_DIR}/config/plugins.rb", <<~RUBY)
      Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, label: plugin.credentials.fetch(:label) }
    RUBY

    config = build_boot.configuration("orders", env_name: "development")

    assert_equal "development", config.plugin(:recorder).label
  end

  def test_built_plugin_gets_the_project_credentials
    write_credentials(COMMON_AND_BLOCKS)
    write(MASTER_KEY_PATH, KEY)
    write("#{PROJECT_DIR}/config/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use #{RECORDER}, label: \"x\" }")

    config = build_boot.configuration("orders", env_name: "production")

    assert_equal "production", config.plugin(:recorder).project_credentials.fetch(:label)
  end

  def test_plugin_option_named_credentials_still_reaches_configure
    write_credentials(COMMON_AND_BLOCKS)
    write(MASTER_KEY_PATH, KEY)
    write("#{PROJECT_DIR}/config/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use #{KEYED}, credentials: \"own\" }")

    plugin = build_boot.configuration("orders", env_name: "production").plugin(:keyed)

    assert_equal ["own", "production"], [plugin.credentials, plugin.project_credentials.fetch(:label)]
  end

  def test_project_context_reads_the_same_credentials
    write_credentials("label: common\ntest:\n  label: test\n")
    write(MASTER_KEY_PATH, KEY)

    build_boot.app("orders", env_name: "test")

    assert_equal "test", Orders.app.credentials.fetch(:label)
  end

  def test_environment_folder_adds_a_block_for_that_environment
    write_credentials("label: common\nstaging:\n  label: staging\n")
    write(MASTER_KEY_PATH, KEY)
    FileUtils.mkdir_p(File.join(@root, PROJECT_DIR, "config", "environments", "staging"))

    config = build_boot.configuration("orders", env_name: "staging")

    assert_equal "staging", config.credentials.fetch(:label)
  end

  def test_other_environment_blocks_are_dropped
    write_credentials(COMMON_AND_BLOCKS)
    write(MASTER_KEY_PATH, KEY)

    config = build_boot.configuration("orders", env_name: "production")

    assert_equal "production", config.credentials.fetch(:label)
    assert_nil config.credentials.dig(:development)
  end

  def test_missing_master_key_boots_and_fails_on_the_first_read
    write_credentials(COMMON_AND_BLOCKS)

    config = build_boot.configuration("orders", env_name: "production")

    assert_raises(Boto::Credentials::MissingKey) { config.credentials.fetch(:label) }
  end

  def test_master_key_of_the_project_env_wins_over_the_file
    write_credentials(COMMON_AND_BLOCKS)
    write(MASTER_KEY_PATH, WRONG_KEY)
    write("#{PROJECT_DIR}/.env", "BOTO_MASTER_KEY=#{KEY}\n")

    config = build_boot.configuration("orders", env_name: "production")

    assert_equal "production", config.credentials.fetch(:label)
  end

  def test_project_without_credentials_file_boots_with_empty_credentials
    config = build_boot.configuration("orders", env_name: "production")

    assert_nil config.credentials.dig(:label)
    assert_raises(KeyError) { config.credentials.fetch(:label) }
  end

  private

  def build_boot(env: {}, warn_output: StringIO.new)
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root,
                                                                            env: env, warn_output: warn_output)
    @boots << boot
    boot
  end

  def write_credentials(yaml_text)
    Boto::Credentials::Store.write(enc_path: File.join(@root, CREDENTIALS_PATH), key: KEY, yaml_text: yaml_text)
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
