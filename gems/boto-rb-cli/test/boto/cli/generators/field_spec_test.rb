# frozen_string_literal: true

require "test_helper"

class Boto::CLI::FieldSpecTest < Minitest::Test
  NAMESPACE = "Catalogo"

  def test_maps_primitive_types
    {
      "string" => "String",
      "integer" => "Integer",
      "float" => "Float",
      "boolean" => "Boto::Boolean",
      "date" => "Date",
      "time" => "Time",
      "local_time" => "Boto::LocalTime"
    }.each do |type, expected|
      assert_equal expected, parse("field:#{type}").type_source, type
    end
  end

  def test_maps_list_of_primitive
    assert_equal "[String]", parse("tags:[string]").type_source
  end

  def test_maps_name_to_project_schema
    assert_equal "Catalogo::CategorySchema", parse("category:category").type_source
  end

  def test_maps_underscored_name_to_camel_schema
    assert_equal "Catalogo::LineItemSchema", parse("item:line_item").type_source
  end

  def test_does_not_duplicate_schema_suffix
    assert_equal "Catalogo::ProductSchema", parse("item:product_schema").type_source
  end

  def test_maps_list_of_project_schema
    assert_equal "[Catalogo::CategorySchema]", parse("categories:[category]").type_source
  end

  def test_fields_are_required_by_default
    assert parse("price:float").required
  end

  def test_trailing_question_mark_makes_field_optional
    field = parse("available_on:date?")

    assert_equal "Date", field.type_source
    refute field.required
  end

  def test_trailing_question_mark_works_on_lists
    field = parse("tags:[string]?")

    assert_equal "[String]", field.type_source
    refute field.required
  end

  def test_declaration_for_required_field
    assert_equal "field :price, Float", parse("price:float").declaration
  end

  def test_declaration_for_optional_field
    assert_equal "field :available_on, Date, required: false", parse("available_on:date?").declaration
  end

  def test_declaration_of_string_with_size_has_max
    assert_equal "field :name, String, max: 120", parse("name:string{120}").declaration
  end

  def test_declaration_of_decimal_has_precision_and_scale
    assert_equal "field :price, BigDecimal, precision: 10, scale: 2", parse("price:decimal{10,2}").declaration
  end

  def test_declaration_of_optional_decimal_puts_required_first
    assert_equal "field :price, BigDecimal, required: false, precision: 10, scale: 2",
                 parse("price:decimal{10,2}?").declaration
  end

  def test_declaration_of_text_and_plain_string_has_no_constraints
    assert_equal "field :note, String", parse("note:text").declaration
    assert_equal "field :code, String", parse("code:string").declaration
    assert_equal "field :code, String, required: false", parse("code:string?").declaration
  end

  def test_constraints_of_each_field
    assert_equal ["max: 120"], parse("name:string{120}").constraints
    assert_equal ["precision: 10", "scale: 2"], parse("price:decimal{10,2}").constraints
    assert_equal [], parse("note:text").constraints
    assert_equal [], parse("code:string").constraints
    assert_equal [], parse("tags:[string]").constraints
    assert_equal [], parse("category:references").constraints
  end

  def test_instances_are_immutable
    assert_predicate parse("price:float"), :frozen?
  end

  def test_rejects_spec_without_type
    assert_invalid "price"
  end

  def test_rejects_spec_with_empty_type
    assert_invalid "price:"
  end

  def test_rejects_spec_with_empty_name
    assert_invalid ":float"
  end

  def test_rejects_invalid_name
    assert_invalid "Price:float"
    assert_invalid "price name:float"
  end

  def test_rejects_list_of_list
    assert_invalid "matrix:[[string]]"
  end

  def test_rejects_empty_list
    assert_invalid "tags:[]"
  end

  def test_rejects_extra_colon
    assert_invalid "price:float:int"
  end

  def test_rejects_double_optional_marker
    assert_invalid "price:float??"
  end

  def test_rejects_invalid_type_name
    assert_invalid "price:Float"
  end

  def test_scalar_types_have_no_schema_reference
    assert_nil parse("price:float").schema_reference
    assert_nil parse("tags:[string]").schema_reference
  end

  def test_schema_reference_is_the_schema_file_of_a_name
    assert_equal "category_schema", parse("category:category").schema_reference
    assert_equal "category_schema", parse("categories:[category]").schema_reference
    assert_equal "line_item_schema", parse("item:line_item").schema_reference
  end

  def test_schema_reference_does_not_duplicate_schema_suffix
    assert_equal "product_schema", parse("item:product_schema").schema_reference
  end

  def test_unknown_type_name_is_a_schema_reference
    assert_equal "money_schema", parse("price:money").schema_reference
  end

  def test_maps_the_database_types
    {
      "text" => "String",
      "bigint" => "Integer",
      "decimal{10,2}" => "BigDecimal",
      "json" => "Boto::Json",
      "uuid" => "Boto::Uuid"
    }.each do |type, expected|
      assert_equal expected, parse("field:#{type}").type_source, type
    end
  end

  def test_decimal_needs_precision_and_scale_with_a_hint
    error = assert_raises(Boto::CLI::Error) { parse("price:decimal") }

    assert_equal %(invalid field "price:decimal" (decimal needs precision and scale, e.g. price:decimal{10,2})),
                 error.message
  end

  def test_references_has_no_type_source_or_schema_reference
    field = parse("category:references")

    assert_predicate field, :references?
    assert_nil field.type_source
    assert_nil field.schema_reference
  end

  def test_references_accepts_the_optional_marker
    refute parse("category:references?").required
  end

  def test_references_is_not_a_list
    assert_invalid "categories:[references]"
  end

  def test_reference_names_the_project_of_its_model
    field = parse("catalog/product:references?")

    assert_equal "catalog", field.owner
    assert_equal "product", field.name
    refute field.required
  end

  def test_a_field_without_a_project_has_no_owner
    assert_nil parse("product:references").owner
  end

  def test_only_references_names_a_project
    assert_invalid "catalog/product:string"
  end

  def test_arguments_are_only_for_string_and_decimal
    assert_invalid "stock:integer{5}"
    assert_invalid "category:references{1}"
  end

  def test_string_arguments_are_refused_without_one_number
    assert_invalid "name:string{1,2}"
  end

  def test_scalar_fields
    assert_predicate parse("id:integer"), :scalar?
    refute_predicate parse("tags:[string]"), :scalar?
    refute_predicate parse("category:category"), :scalar?
  end

  private

  def parse(spec) = Boto::CLI::Generators::FieldSpec.parse(spec, namespace: NAMESPACE)

  def assert_invalid(spec)
    error = assert_raises(Boto::CLI::Error) { parse(spec) }
    assert_includes error.message, %("#{spec}")
  end
end
