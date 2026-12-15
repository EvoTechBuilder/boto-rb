# frozen_string_literal: true

require "test_helper"
require "support/storage_config_helpers"

class Boto::CLI::StorageServicesTest < Minitest::Test
  include StorageConfigHelpers

  MIRROR_WITH_MISSING_PRIMARY = "#{LOCAL_DISK}mirror:\n  service: Mirror\n  primary: ghost\n  mirrors: [local]\n"
  MIRROR_OF_MIRROR = "#{LOCAL_DISK}mirror:\n  service: Mirror\n  primary: local\n  mirrors: [mirror2]\n" \
                     "mirror2:\n  service: Mirror\n  primary: local\n  mirrors: [local]\n"

  def test_reads_the_services_by_name_and_their_disk_roots
    Dir.mktmpdir do |root|
      services = services_in(root, orders, LOCAL_DISK)

      assert_equal ["local"], services.names
      assert_equal ["storage"], services.disk_roots
      assert_empty services.failures
    end
  end

  def test_missing_file_is_absent_without_failures
    Dir.mktmpdir do |root|
      services = services_in(root)

      refute_predicate services, :present?
      assert_empty services.failures
      assert_empty services.names
    end
  end

  def test_erb_reads_no_secret_and_is_not_a_failure
    Dir.mktmpdir do |root|
      services = services_in(root, orders, AMAZON_S3)

      assert_predicate services, :present?
      assert_empty services.failures
      assert_includes services.text, "<%= credentials.dig(:aws, :access_key_id) %>"
    end
  end

  def test_invalid_yaml_is_a_failure
    assert_failure("local: [", /could not be parsed/)
  end

  def test_empty_file_is_a_failure
    assert_failure("", /declares no storage service/)
  end

  def test_entry_without_a_service_is_a_failure
    assert_failure("local:\n  root: storage\n", /local needs a service/)
  end

  def test_mirror_with_a_missing_primary_is_a_failure
    assert_failure(MIRROR_WITH_MISSING_PRIMARY, /"ghost" is not declared in this file/)
  end

  def test_mirror_linked_to_another_mirror_is_a_failure
    assert_failure(MIRROR_OF_MIRROR, /is a Mirror, and a Mirror cannot be or contain another/)
  end

  def test_mirror_with_no_mirrors_is_a_failure
    assert_failure("#{LOCAL_DISK}mirror:\n  service: Mirror\n  primary: local\n  mirrors: []\n",
                   /mirrors must be a non-empty list/)
  end

  def test_valid_mirror_is_not_a_failure
    Dir.mktmpdir do |root|
      services = services_in(root, orders, "#{LOCAL_DISK}#{AMAZON_S3}mirror:\n  service: Mirror\n  " \
                                           "primary: local\n  mirrors: [amazon]\n")

      assert_empty services.failures
      assert_equal({ "mirror" => { "service" => "Mirror", "primary" => "local", "mirrors" => ["amazon"] } },
                   services.services_of("Mirror"))
    end
  end

  private

  def assert_failure(text, pattern)
    Dir.mktmpdir do |root|
      failures = services_in(root, orders, text).failures

      assert_equal 1, failures.size
      assert_match pattern, failures.first
    end
  end
end
