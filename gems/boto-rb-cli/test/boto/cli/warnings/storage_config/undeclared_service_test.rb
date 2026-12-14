# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::Warnings::StorageConfig::UndeclaredServiceTest < Minitest::Test
  include StorageConfigHelpers

  S3_MESSAGE = "apps/orders/config/storage.yml uses S3, from \"boto-rb-storage-s3\", which apps/orders/Gemfile " \
               "does not declare (nor its refs).\n" \
               "Add `gem \"boto-rb-storage-s3\"` to apps/orders/Gemfile and run `boto bundle`."

  def test_service_whose_gem_is_not_declared_fails_with_the_gem_name
    assert_equal [S3_MESSAGE], failures_of(AMAZON_S3, allowed: ["boto-rb-storage"])
  end

  def test_service_whose_gem_is_declared_is_fine
    assert_empty failures_of(AMAZON_S3, allowed: ["boto-rb-storage", "boto-rb-storage-s3"])
  end

  def test_disk_needs_boto_rb_storage
    assert_equal [], failures_of(LOCAL_DISK, allowed: ["boto-rb-storage"])
    assert_equal 1, failures_of(LOCAL_DISK, allowed: []).size
  end

  def test_unknown_service_type_is_not_checked
    assert_empty failures_of("x:\n  service: Custom\n", allowed: [])
  end

  def test_project_without_gemfile_is_not_checked
    assert_empty failures_of(AMAZON_S3, allowed: nil)
  end

  private

  def failures_of(text, allowed:)
    Dir.mktmpdir do |root|
      services = services_in(root, orders, text)
      Boto::CLI::Warnings::StorageConfig::UndeclaredService.new(project: orders, services: services,
                                                                allowed_gems: allowed).failures
    end
  end
end
