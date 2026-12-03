# frozen_string_literal: true

require "test_helper"

class Boto::CLI::ModelFieldTest < Minitest::Test
  NAMESPACE = "Catalogo"

  def test_string_with_size_is_declared_with_max_and_sized_column
    field = model_field("name:string{120}")

    assert_equal "field :name, String, max: 120", field.declaration
    assert_equal "t.string :name, null: false, size: 120", field.column
  end

  def test_string_without_size_is_declared_without_max
    field = model_field("name:string")

    assert_equal "field :name, String", field.declaration
    assert_equal "t.string :name, null: false", field.column
  end

  def test_optional_text_is_declared_as_text_and_its_column_is_nullable
    field = model_field("description:text?")

    assert_equal "field :description, String, required: false, text: true", field.declaration
    assert_equal "t.text :description", field.column
  end

  def test_decimal_has_precision_and_scale_in_both_places
    field = model_field("price:decimal{10,2}")

    assert_equal "field :price, BigDecimal, precision: 10, scale: 2", field.declaration
    assert_equal "t.decimal :price, null: false, precision: 10, scale: 2", field.column
  end

  def test_bare_scalar_has_no_constraints
    assert_equal "field :stock, Integer", model_field("stock:integer").declaration
    assert_equal "t.integer :stock, null: false", model_field("stock:integer").column
  end

  def test_optional_scalar_is_not_required
    assert_equal "field :stock, Integer, required: false", model_field("stock:integer?").declaration
  end

  def test_reference_is_a_belongs_to_and_a_foreign_key_column
    field = model_field("category:references")

    assert_equal "belongs_to :category", field.line
    assert_equal "t.references :category", field.column
    assert_equal "category_id", field.key
  end

  def test_optional_reference_is_not_required_and_nullable
    field = model_field("category:references?")

    assert_equal "belongs_to :category, required: false", field.line
    assert_equal "t.references :category, null: true", field.column
  end

  private

  def model_field(spec)
    Boto::CLI::Generators::ModelField.new(Boto::CLI::Generators::FieldSpec.parse(spec, namespace: NAMESPACE))
  end
end
