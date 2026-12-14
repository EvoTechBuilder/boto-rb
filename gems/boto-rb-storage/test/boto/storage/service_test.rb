# frozen_string_literal: true

require "test_helper"
require "securerandom"

class ServiceTest < Minitest::Test
  BucketService = Class.new(Boto::Storage::Service) do
    options required: %i[bucket], optional: %i[region]
  end

  def setup
    @saved_registry = Boto::Storage::Service.registry
  end

  def teardown
    Boto::Storage::Service.registry = @saved_registry
  end

  def test_missing_required_option_raises_with_service_and_option_names
    error = assert_raises(ArgumentError) { BucketService.new(name: "photos") }

    assert_includes error.message, "photos"
    assert_includes error.message, "bucket"
  end

  def test_unknown_option_raises_with_service_and_option_names
    error = assert_raises(ArgumentError) { BucketService.new(name: "photos", bucket: "b", colour: "red") }

    assert_includes error.message, "photos"
    assert_includes error.message, "colour"
  end

  def test_accepts_declared_and_common_options
    service = BucketService.new(name: "photos", bucket: "b", region: "sa", prefix: "products", url_expires_in: 60)

    assert_equal "b", service.option(:bucket)
    assert_equal "products", service.prefix
    assert_equal 60, service.url_expires_in
  end

  def test_url_expires_in_defaults_to_300
    assert_equal 300, BucketService.new(name: "photos", bucket: "b").url_expires_in
  end

  def test_invalid_prefix_raises
    assert_raises(ArgumentError) { BucketService.new(name: "photos", bucket: "b", prefix: "../x") }
  end

  def test_url_expires_in_must_be_a_positive_integer
    [0, -1, "10", nil].each do |value|
      assert_raises(ArgumentError) { BucketService.new(name: "photos", bucket: "b", url_expires_in: value) }
    end
  end

  def test_path_defaults_to_the_storage_route_and_accepts_an_absolute_path
    assert_equal "/_boto/storage", BucketService.new(name: "photos", bucket: "b").path
    assert_equal "/files", BucketService.new(name: "photos", bucket: "b", path: "/files").path
  end

  def test_path_must_start_with_a_slash
    assert_raises(ArgumentError) { BucketService.new(name: "photos", bucket: "b", path: "files") }
  end

  def test_provider_methods_are_not_implemented_by_default
    service = Boto::Storage::Service.new(name: "base")

    assert_raises(NotImplementedError) { service.write("k", StringIO.new, content_type: "x", checksum: "y") }
    assert_raises(NotImplementedError) { service.open("k") }
    assert_raises(NotImplementedError) { service.exist?("k") }
    assert_raises(NotImplementedError) { service.delete("k") }
  end

  def test_base_service_has_no_signed_url
    refute Boto::Storage::Service.new(name: "base").respond_to?(:signed_url)
  end

  def test_register_and_lookup
    name = unique_name
    Boto::Storage::Service.register(name, BucketService)

    assert_same BucketService, Boto::Storage::Service.lookup(name)
  end

  def test_register_called_from_a_subclass_lands_on_service
    name = unique_name
    BucketService.register(name, BucketService)

    assert_same BucketService, Boto::Storage::Service.lookup(name)
  end

  def test_register_of_a_repeated_name_raises
    name = unique_name
    Boto::Storage::Service.register(name, BucketService)

    assert_raises(ArgumentError) { Boto::Storage::Service.register(name, BucketService) }
  end

  def test_lookup_of_an_unknown_name_raises
    assert_raises(Boto::Storage::UnknownService) { Boto::Storage::Service.lookup(unique_name) }
  end

  def test_memory_type_is_registered_on_load
    assert_same Boto::Storage::MemoryService, Boto::Storage::Service.lookup("Memory")
  end

  private

  def unique_name = "Type#{SecureRandom.hex(4)}"
end
