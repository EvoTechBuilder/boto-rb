# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateAttachmentTest < Minitest::Test
  include GenerateCommandHelpers

  def test_model_declares_an_attachment_field_and_its_migration_a_json_column
    generate(%w[model catalogo product name:string image:attachment], clock: clock_at(CLOCK_TIME))

    assert_includes read(MODEL_PATH), "  field :image, Boto::Attachment\n"
    assert_includes read(PRODUCT_MIGRATION_PATH), "    t.json :image, null: false\n"
  end

  def test_optional_attachment_is_not_required
    generate(%w[model catalogo product image:attachment?], clock: clock_at(CLOCK_TIME))

    assert_includes read(MODEL_PATH), "  field :image, Boto::Attachment, required: false\n"
    assert_includes read(PRODUCT_MIGRATION_PATH), "    t.json :image\n"
  end

  def test_attachment_test_builds_the_model_with_a_valid_attachment
    generate(%w[model catalogo product image:attachment], clock: clock_at(CLOCK_TIME))

    assert_includes read(MODEL_TEST_PATH),
                    "image: Boto::Attachment.new(\n        service: \"local\", key: \"files/a.png\", filename: \"a.png\",\n"
    assert_includes read(MODEL_TEST_PATH), "def test_requires_image"
  end

  def test_migration_with_an_attachment_creates_the_json_column
    generate(%w[migration catalogo create_products image:attachment?], clock: clock_at(CLOCK_TIME))

    assert_includes read(PRODUCT_MIGRATION_PATH), "    t.json :image\n"
  end

  def test_attachment_in_a_schema_is_refused_with_the_upload_and_model_hints
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product image:attachment]) }

    assert_equal "attachment only applies to model and migration; in a schema, use file{image/png} for an upload",
                 error.message
    refute File.exist?(File.join(@dir, SCHEMA_PATH))
  end

  def test_attachment_list_is_not_a_model_field
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product images:[attachment]]) }

    assert_equal %(model field "images" must be a scalar type or references), error.message
  end
end
