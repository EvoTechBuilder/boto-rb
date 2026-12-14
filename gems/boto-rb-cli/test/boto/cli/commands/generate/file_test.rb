# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateFileTest < Minitest::Test
  include GenerateCommandHelpers

  FILE_HINT = "file needs its types in quotes, e.g. 'image:file{image/png,image/jpeg}'"
  FILE_ONLY_SCHEMA = "file only applies to schema (a model or migration stores an attachment)"

  def test_schema_file_declares_a_form_file_with_its_types
    generate(%w[schema catalogo product name:string image:file{image/png,image/jpeg}])

    assert_includes read(SCHEMA_PATH), "  field :image, Boto::FormFile, types: %w[image/png image/jpeg]\n"
  end

  def test_optional_file_keeps_required_false_before_its_types
    generate(%w[schema catalogo product avatar:file{image/png}?])

    assert_includes read(SCHEMA_PATH), "  field :avatar, Boto::FormFile, required: false, types: %w[image/png]\n"
  end

  def test_file_without_types_is_refused_with_the_hint
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product image:file]) }

    assert_equal %(invalid field "image:file" (#{FILE_HINT})), error.message
    refute File.exist?(File.join(@dir, SCHEMA_PATH))
  end

  def test_file_with_an_empty_type_list_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product image:file{}]) }

    assert_equal %(invalid field "image:file{}" (#{FILE_HINT})), error.message
  end

  def test_file_with_a_malformed_type_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product image:file{png,image/jpeg}]) }

    assert_equal %(invalid field "image:file{png,image/jpeg}" (#{FILE_HINT})), error.message
  end

  def test_file_expanded_by_the_shell_says_to_quote_it
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product image:fileimage/png]) }

    assert_includes error.message, FILE_HINT
  end

  def test_file_list_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product images:[file{image/png}]]) }

    assert_includes error.message, "invalid field"
  end

  def test_file_in_a_model_is_refused
    error = assert_raises(Boto::CLI::Error) do
      generate(%w[model catalogo product image:file{image/png} --skip-repository --skip-migration])
    end

    assert_equal FILE_ONLY_SCHEMA, error.message
    refute File.exist?(File.join(@dir, MODEL_PATH))
  end

  def test_file_in_a_migration_is_refused
    error = assert_raises(Boto::CLI::Error) do
      generate(%w[migration catalogo create_products image:file{image/png}], clock: clock_at(CLOCK_TIME))
    end

    assert_equal FILE_ONLY_SCHEMA, error.message
    refute File.exist?(File.join(@dir, PRODUCT_MIGRATION_PATH))
  end
end
