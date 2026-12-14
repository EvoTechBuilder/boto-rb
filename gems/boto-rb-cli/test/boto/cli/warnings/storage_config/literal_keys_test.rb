# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::LiteralKeysTest < Minitest::Test
  include StorageConfigHelpers

  LITERAL_LINE = "  access_key_id: AKIAEXAMPLE\n"
  MESSAGE = "apps/orders/config/storage.yml:%<line>d: %<key>s is written in the file; read it from credentials instead"

  def test_literal_access_key_warns_with_its_line
    text = "amazon:\n  service: S3\n  access_key_id: AKIAEXAMPLE\n"
    assert_equal [format(MESSAGE, line: 3, key: "access_key_id")], warnings_for(text)
  end

  def test_literal_secret_warns
    text = "amazon:\n  secret_access_key: abc123\n"
    assert_equal [format(MESSAGE, line: 2, key: "secret_access_key")], warnings_for(text)
  end

  def test_value_from_erb_is_quiet
    assert_empty warnings_for(AMAZON_S3)
  end

  def test_empty_value_or_a_comment_is_quiet
    assert_empty warnings_for("amazon:\n  access_key_id:\n  # access_key_id: AKIA\n")
  end

  private

  def warnings_for(text)
    Dir.mktmpdir do |root|
      services = services_in(root, orders, text)
      Boto::CLI::Warnings::StorageConfig::LiteralKeys.new(services: services).warnings
    end
  end
end
