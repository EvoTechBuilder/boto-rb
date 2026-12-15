# frozen_string_literal: true

require "test_helper"

class ConfigurationUploadsTest < Minitest::Test
  RHX_MIME = "application/x-rh-export"

  def config = Boto::Configuration.new(env_name: "test")

  def test_upload_max_size_defaults_to_ten_megabytes
    assert_equal 10 * 1024 * 1024, config.upload_max_size
  end

  def test_uploads_accepts_rack_multipart_limit
    limit = Boto::Configuration::RACK_MULTIPART_LIMIT

    assert_equal limit, config.uploads(max_size: limit).upload_max_size
  end

  def test_uploads_above_rack_multipart_limit_is_an_error
    error = assert_raises(ArgumentError) { config.uploads(max_size: 20 * (1024**3)) }

    assert_match(/above Rack's multipart limit \(10737418240 bytes\); raise RACK_MULTIPART_PARSER_BYTESIZE_LIMIT/,
                 error.message)
  end

  def test_uploads_sets_the_max_size
    assert_equal 20 * 1024 * 1024, config.uploads(max_size: 20 * 1024 * 1024).upload_max_size
  end

  def test_uploads_rejects_a_size_that_is_not_a_positive_integer
    [0, -1, "10", 1.5, nil].each do |size|
      assert_raises(ArgumentError) { config.uploads(max_size: size) }
    end
  end

  def test_file_type_and_file_types_reach_the_registry
    configuration = config
                    .file_type(RHX_MIME, signature: "RHX1", extensions: %w[rhx])
                    .file_types(:attachments, ["application/pdf", "image/*", RHX_MIME])
    registry = configuration.file_type_registry

    assert_equal [RHX_MIME], registry.extra_types.map(&:mime)
    assert_equal ["application/pdf", "image/*", RHX_MIME], registry.resolve(:attachments)
  end

  def test_set_with_an_unknown_type_fails_when_the_registry_is_built
    configuration = config.file_types(:avatar, ["image/pgn"])

    assert_raises(ArgumentError) { configuration.file_type_registry }
  end

  def test_set_can_use_a_file_type_declared_after_it
    configuration = config.file_types(:rhx, [RHX_MIME])
    configuration.file_type(RHX_MIME, signature: "RHX1")

    assert_equal [RHX_MIME], configuration.file_type_registry.resolve(:rhx)
  end

  def test_registry_is_frozen
    assert_predicate config.file_type_registry, :frozen?
  end

  def test_repeating_a_file_type_is_an_error
    configuration = config.file_type(RHX_MIME, signature: "RHX1")
    error = assert_raises(ArgumentError) { configuration.file_type(RHX_MIME, signature: "RHX2") }

    assert_equal "file_type application/x-rh-export already declared", error.message
  end

  def test_repeating_a_set_name_is_an_error
    configuration = config.file_types(:attachments, ["application/pdf"])
    error = assert_raises(ArgumentError) { configuration.file_types("attachments", ["image/png"]) }

    assert_equal "file_types :attachments already declared", error.message
  end

  def test_declarations_after_the_plugins_are_built_are_an_error
    configuration = config
    configuration.plugins

    assert_raises(ArgumentError) { configuration.uploads(max_size: 1) }
    assert_raises(ArgumentError) { configuration.file_type(RHX_MIME, signature: "RHX1") }
    assert_raises(ArgumentError) { configuration.file_types(:attachments, ["application/pdf"]) }
  end
end
