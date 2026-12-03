# frozen_string_literal: true

require "test_helper"

class FormFileTypeRegistryTest < Minitest::Test
  RHX_MIME = "application/x-rh-export"

  def registry
    Boto::FormFile::TypeRegistry.new(
      extra_types: [Boto::FormFile::ExtraType.new(mime: RHX_MIME, signature: "RHX1", extensions: %w[rhx])],
      sets: { attachments: ["application/pdf", "image/*", RHX_MIME], empty: [] }
    )
  end

  def test_resolves_a_list_of_marcel_types
    assert_equal ["application/pdf"], registry.resolve(["application/pdf"])
  end

  def test_resolves_a_wildcard
    assert_equal ["image/*"], registry.resolve(["image/*"])
  end

  def test_resolves_an_extra_type
    assert_equal [RHX_MIME], registry.resolve([RHX_MIME])
  end

  def test_resolves_a_named_set
    assert_equal ["application/pdf", "image/*", RHX_MIME], registry.resolve(:attachments)
  end

  def test_unknown_set_lists_the_defined_ones
    error = assert_raises(ArgumentError) { registry.resolve(:avatar) }

    assert_equal "unknown file type set :avatar (defined: attachments, empty)", error.message
  end

  def test_unknown_set_on_the_default_registry_says_none_defined
    error = assert_raises(ArgumentError) { Boto::FormFile::TypeRegistry::DEFAULT.resolve(:avatar) }

    assert_equal "unknown file type set :avatar (defined: none)", error.message
  end

  def test_unknown_type_points_to_file_type
    error = assert_raises(ArgumentError) { registry.resolve(["image/pgn"]) }

    assert_equal %(unknown file type "image/pgn"; declare it with app.file_type), error.message
  end

  def test_empty_list_is_an_error
    error = assert_raises(ArgumentError) { registry.resolve([]) }

    assert_equal "types: must not be empty", error.message
    assert_raises(ArgumentError) { registry.resolve(:empty) }
  end

  def test_default_is_empty_and_frozen
    default = Boto::FormFile::TypeRegistry::DEFAULT

    assert_predicate default, :frozen?
    assert_empty default.extra_types
    assert_equal ["application/pdf"], default.resolve(["application/pdf"])
  end

  def test_registry_and_its_lists_are_frozen
    types = registry.resolve(:attachments)

    assert_predicate registry, :frozen?
    assert_predicate registry.extra_types, :frozen?
    assert_predicate types, :frozen?
  end
end
