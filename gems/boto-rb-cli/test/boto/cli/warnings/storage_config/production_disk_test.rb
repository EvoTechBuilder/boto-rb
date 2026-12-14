# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::ProductionDiskTest < Minitest::Test
  include StorageConfigHelpers

  KLASS = Boto::CLI::Warnings::StorageConfig::ProductionDisk

  def test_disk_in_production_warns
    assert_equal [format(KLASS::DISK_MESSAGE, name: "orders", storage: "local")],
                 warnings_for(LOCAL_DISK, "production" => CONFIG.new("local"))
  end

  def test_memory_in_production_warns
    text = "local:\n  service: Memory\n"
    assert_equal [format(KLASS::MEMORY_MESSAGE, name: "orders", storage: "local")],
                 warnings_for(text, "production" => CONFIG.new("local"))
  end

  def test_s3_in_production_is_quiet
    assert_empty warnings_for(AMAZON_S3, "production" => CONFIG.new("amazon"))
  end

  def test_disk_outside_production_is_quiet
    assert_empty warnings_for(LOCAL_DISK, "development" => CONFIG.new("local"))
  end

  private

  def warnings_for(text, configurations)
    Dir.mktmpdir do |root|
      services = services_in(root, orders, text)
      KLASS.new(project: orders, services: services, configurations: configurations).warnings
    end
  end
end
