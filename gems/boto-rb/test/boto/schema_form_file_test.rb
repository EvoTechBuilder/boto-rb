# frozen_string_literal: true

require "test_helper"
require "tempfile"

module SchemaFormFileTestShop
  class ProductImageSchema < Boto::Schema
    field :image, Boto::FormFile, max: 5 * 1024 * 1024, types: %w[image/png image/jpeg]
    field :photos, [Boto::FormFile], max: 10, types: :gallery
    field :alt, String, max: 120, required: false
  end

  class PlainSchema < Boto::Schema
    field :name, String
  end

  class InnerFileSchema < Boto::Schema
    field :file, Boto::FormFile, types: %w[image/png]
  end

  class MiddleSchema < Boto::Schema
    field :inner, InnerFileSchema
  end

  class NestedFileSchema < Boto::Schema
    field :inner, InnerFileSchema
  end

  class DeepNestedSchema < Boto::Schema
    field :middle, MiddleSchema
  end

  class ListNestedSchema < Boto::Schema
    field :items, [InnerFileSchema]
  end

  class GridSchema < Boto::Schema
    field :grid, [[Boto::FormFile]], types: %w[image/png]
  end

  class CycleA < Boto::Schema
    field :name, String
  end

  class CycleB < Boto::Schema
    field :a, CycleA
  end

  CycleA.field :b, CycleB
end

class SchemaFormFileTest < Minitest::Test
  ProductImage = SchemaFormFileTestShop::ProductImageSchema

  def form_file(size: 10)
    Boto::FormFile.new(filename: "a.png", content_type: "image/png", size:, tempfile: Tempfile.new("upload"))
  end

  def errors_for(schema, input)
    error = assert_raises(Boto::Types::Invalid) { schema.coerce(input) }
    error.errors.map { |item| [item[:path], item[:message]] }
  end

  def test_coerce_accepts_files_in_a_field_and_in_a_list
    image = form_file
    photos = [form_file, form_file]
    product = ProductImage.coerce({ image:, photos: })

    assert_same image, product.image
    assert_equal photos, product.photos
  end

  def test_coerce_reports_a_bad_list_item_with_its_index
    errors = errors_for(ProductImage, { image: form_file, photos: [form_file, "a.png"] })

    assert_equal [["photos[1]", "must be a file"]], errors
  end

  def test_coerce_reports_a_file_over_the_field_size_with_the_field_name
    big = form_file(size: (5 * 1024 * 1024) + 1)

    assert_equal [["image", "must have at most 5242880 bytes"]], errors_for(ProductImage, { image: big, photos: [] })
  end

  def test_form_file_fields_lists_top_level_files
    expected = [["image", %w[image/png image/jpeg], false], ["photos", :gallery, true]]

    assert_equal expected, ProductImage.form_file_fields
    assert_predicate ProductImage.form_file_fields, :frozen?
    assert_predicate ProductImage, :form_file?
  end

  def test_schema_without_files_has_no_form_file_fields
    assert_equal [], SchemaFormFileTestShop::PlainSchema.form_file_fields
    refute_predicate SchemaFormFileTestShop::PlainSchema, :form_file?
  end

  def test_file_field_is_binary_in_json_schema
    assert_equal({ "type" => "string", "format" => "binary" }, ProductImage.json_schema["properties"]["image"])
  end

  def test_types_is_an_error_on_a_non_file_field
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Schema) { field :name, String, types: %w[image/png] }
    end

    assert_equal "types: is only supported for Boto::FormFile", error.message
  end

  def test_nested_file_is_rejected_with_the_body_schema_name
    error = assert_raises(ArgumentError) { SchemaFormFileTestShop::NestedFileSchema.form_file_fields }

    assert_equal "NestedFileSchema: Boto::FormFile is only supported in top-level fields of a body schema",
                 error.message
  end

  def test_file_nested_deeper_than_one_level_is_rejected
    error = assert_raises(ArgumentError) { SchemaFormFileTestShop::DeepNestedSchema.form_file_fields }
    assert_match(/only supported in top-level fields/, error.message)
  end

  def test_file_inside_a_list_of_schemas_is_rejected
    assert_raises(ArgumentError) { SchemaFormFileTestShop::ListNestedSchema.form_file_fields }
  end

  def test_list_of_lists_of_files_is_rejected
    assert_raises(ArgumentError) { SchemaFormFileTestShop::GridSchema.form_file_fields }
  end

  def test_cyclic_schemas_without_files_terminate
    refute_predicate SchemaFormFileTestShop::CycleA, :form_file?
  end
end
