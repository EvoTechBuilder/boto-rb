# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::AppStorageMissingTest < Minitest::Test
  include StorageConfigHelpers

  def test_services_that_no_environment_picks_warn
    assert_equal [format(Boto::CLI::Warnings::StorageConfig::AppStorageMissing::MESSAGE, name: "orders",
                                                                                         path: STORAGE_PATH)],
                 warnings({ "development" => CONFIG.new(nil), "production" => CONFIG.new(nil) })
  end

  def test_an_environment_that_picks_a_service_is_fine
    assert_empty warnings({ "development" => CONFIG.new(nil), "production" => CONFIG.new("local") })
  end

  def test_no_configuration_is_fine
    assert_empty warnings({})
  end

  private

  def warnings(configurations)
    Dir.mktmpdir do |root|
      services = services_in(root, orders, LOCAL_DISK)
      Boto::CLI::Warnings::StorageConfig::AppStorageMissing.new(project: orders, services: services,
                                                                configurations: configurations).warnings
    end
  end
end
