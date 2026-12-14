# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Generators::FieldTypeTest < Minitest::Test
  FieldType = Boto::CLI::Generators::FieldType

  def test_file_keeps_its_mime_types_in_order
    type = FieldType.parse("file{image/png,image/jpeg}")

    assert_equal "file", type.word
    assert_equal({ types: %w[image/png image/jpeg] }, type.options)
  end

  def test_file_with_a_type_that_is_not_mime_is_not_a_type
    assert_nil FieldType.parse("file{png}")
    assert_nil FieldType.parse("file{image/png,}")
    assert_nil FieldType.parse("file{}")
  end

  def test_numeric_arguments_still_need_digits
    assert_nil FieldType.parse("string{abc}")
    assert_equal({ size: 120 }, FieldType.parse("string{120}").options)
  end

  def test_attachment_is_a_plain_word
    type = FieldType.parse("attachment")

    assert_equal "attachment", type.word
    assert_empty type.options
  end
end
