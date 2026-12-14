# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::AppStorageNameTest < Minitest::Test
  include StorageConfigHelpers

  def test_name_missing_from_the_file_fails_with_the_environments_that_pick_it
    configurations = { "development" => CONFIG.new("local"), "production" => CONFIG.new("amazon") }

    assert_equal ["orders: app.storage :amazon (production) names no service in apps/orders/config/storage.yml"],
                 failures_of(LOCAL_DISK, configurations)
  end

  def test_names_declared_in_the_file_are_fine
    assert_empty failures_of(LOCAL_DISK, { "development" => CONFIG.new("local") })
  end

  def test_app_storage_without_a_file_fails
    assert_equal 1, failures_of(nil, { "development" => CONFIG.new("local") }).size
  end

  def test_no_app_storage_is_fine
    assert_empty failures_of(LOCAL_DISK, { "development" => CONFIG.new(nil) })
  end

  private

  def failures_of(text, configurations)
    Dir.mktmpdir do |root|
      services = services_in(root, orders, text)
      Boto::CLI::Warnings::StorageConfig::AppStorageName.new(project: orders, services: services,
                                                             configurations: configurations).failures
    end
  end
end
