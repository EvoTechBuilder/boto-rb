# frozen_string_literal: true

require "test_helper"

class ConfigurationUploadsClassTest < Minitest::Test
  def uploads = Boto::Configuration::Uploads.new

  def test_starts_with_the_default_max_size
    assert_equal Boto::Configuration::DEFAULT_UPLOAD_MAX_SIZE, uploads.max_size
  end

  def test_declare_max_size_replaces_the_size
    upload = uploads

    upload.declare_max_size(1024)

    assert_equal 1024, upload.max_size
  end

  def test_declare_max_size_rejects_a_value_that_is_not_a_positive_integer
    [0, -1, "1024", nil].each do |value|
      error = assert_raises(ArgumentError) { uploads.declare_max_size(value) }
      assert_equal Boto::Configuration::UPLOAD_SIZE_MESSAGE, error.message
    end
  end

  def test_declare_max_size_rejects_a_size_above_the_rack_limit
    limit = Boto::Configuration::RACK_MULTIPART_LIMIT
    skip "Rack sets no multipart limit here" unless limit

    assert_raises(ArgumentError) { uploads.declare_max_size(limit + 1) }
  end

  def test_a_repeated_file_type_is_an_error
    upload = uploads
    upload.declare_type("application/x-test", signature: "TEST".b, offset: 0, check: nil, extensions: [])

    error = assert_raises(ArgumentError) do
      upload.declare_type("application/x-test", signature: "TEST".b, offset: 0, check: nil, extensions: [])
    end
    assert_equal "file_type application/x-test already declared", error.message
  end

  def test_a_repeated_file_types_set_is_an_error
    upload = uploads
    upload.declare_set(:tests, ["application/x-test"])

    error = assert_raises(ArgumentError) { upload.declare_set("tests", ["application/x-test"]) }
    assert_equal "file_types :tests already declared", error.message
  end

  def test_type_registry_is_built_from_the_declared_sets
    upload = uploads
    upload.declare_set(:images, ["image/png"])

    assert_kind_of Boto::FormFile::TypeRegistry, upload.type_registry
  end
end
