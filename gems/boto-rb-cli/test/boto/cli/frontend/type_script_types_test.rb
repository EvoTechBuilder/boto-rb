# frozen_string_literal: true

require "test_helper"

module TypeScriptTypesTestShop
  class AddressSchema < Boto::Schema
    field :street, String
    field :zip, String, required: false
  end

  class OrderSchema < Boto::Schema
    field :id, Boto::Uuid
    field :status, String, enum: %w[paid open]
    field :total, BigDecimal
    field :placed_on, Date
    field :placed_at, Time
    field :paid, Boto::Boolean
    field :quantity, Integer
    field :weight, Float
    field :tags, [String], required: false
    field :address, AddressSchema
    field :payload, Boto::Json, required: false
  end
end

class TypeScriptTypesTest < Minitest::Test
  GOLDEN = File.expand_path("../../../fixtures/type_script/types.ts", __dir__)

  def test_integer_and_number_map_to_number
    assert_fields({ "a" => { "type" => "integer" }, "b" => { "type" => "number" } }, "a: number", "b: number")
  end

  def test_string_and_its_formats_map_to_string
    formats = { "date" => "date", "date_time" => "date-time", "decimal" => "decimal", "uuid" => "uuid" }
    properties = formats.transform_values { |format| { "type" => "string", "format" => format } }
    assert_fields(properties.merge("plain" => { "type" => "string" }), *formats.keys.map do |key|
      "#{key}: string"
    end, "plain: string")
  end

  def test_boolean_maps_to_boolean
    assert_fields({ "flag" => { "type" => "boolean" } }, "flag: boolean")
  end

  def test_json_type_array_maps_to_unknown
    assert_fields({ "payload" => { "type" => %w[object array] } }, "payload: unknown")
  end

  def test_binary_format_maps_to_blob
    assert_fields({ "file" => { "type" => "string", "format" => "binary" } }, "file: Blob")
  end

  def test_enum_maps_to_a_union_of_literals
    assert_fields({ "status" => { "type" => "string", "enum" => %w[paid open] } }, %(status: "paid" | "open"))
  end

  def test_integer_enum_maps_to_numeric_literals
    assert_fields({ "level" => { "type" => "integer", "enum" => [1, 2] } }, "level: 1 | 2")
  end

  def test_empty_enum_maps_to_never
    assert_fields({ "level" => { "enum" => [] } }, "level: never")
  end

  def test_array_maps_to_suffix_brackets
    assert_fields({ "tags" => { "type" => "array", "items" => { "type" => "string" } } }, "tags: string[]")
  end

  def test_array_of_union_uses_array_generic
    items = { "type" => "string", "enum" => %w[a b] }
    assert_fields({ "codes" => { "type" => "array", "items" => items } }, %(codes: Array<"a" | "b">))
  end

  def test_array_without_items_maps_to_unknown_list
    assert_fields({ "things" => { "type" => "array" } }, "things: unknown[]")
  end

  def test_ref_maps_to_the_referenced_type_name
    assert_fields({ "address" => { "$ref" => "#/components/schemas/Address" } }, "address: Address")
  end

  def test_fields_outside_required_become_optional
    schema = { "type" => "object", "properties" => { "a" => { "type" => "string" }, "b" => { "type" => "string" } },
               "required" => ["a"] }

    assert_equal "export interface Thing {\n  a: string;\n  b?: string;\n}\n", source("Thing" => schema)
  end

  def test_inline_object_in_an_array_uses_a_type_literal
    item = { "type" => "object", "properties" => { "param" => { "type" => "string" } }, "required" => ["param"] }
    assert_fields({ "errors" => { "type" => "array", "items" => item } }, "errors: Array<{ param: string }>")
  end

  def test_nested_schema_is_referenced_by_its_name
    document = document_for(TypeScriptTypesTestShop::AddressSchema, TypeScriptTypesTestShop::OrderSchema)
    output = Boto::CLI::Frontend::TypeScriptTypes.new(document).source

    assert_includes output, "  address: AddressSchema;\n"
    assert_includes output, "export interface AddressSchema {\n  street: string;\n  zip?: string;\n}\n"
  end

  def test_schema_name_is_made_a_valid_identifier_and_refs_follow_it
    schemas = { "Admin::Order.Schema" => { "type" => "object", "properties" => {} },
                "2fa" => { "type" => "object", "required" => ["x"],
                           "properties" => { "x" => { "$ref" => "#/components/schemas/Admin::Order.Schema" } } } }

    assert_equal "export interface _2fa {\n  x: Admin__Order_Schema;\n}\n\nexport interface Admin__Order_Schema {}\n",
                 source(schemas)
  end

  def test_property_names_that_are_not_identifiers_are_quoted
    assert_fields({ "first-name" => { "type" => "string" } }, %("first-name": string))
  end

  def test_empty_object_schema_becomes_empty_interface
    assert_equal "export interface Empty {}\n", source("Empty" => { "type" => "object", "properties" => {} })
  end

  def test_schema_without_properties_becomes_type_alias
    assert_equal "export type Tags = string[];\n",
                 source("Tags" => { "type" => "array", "items" => { "type" => "string" } })
  end

  def test_interfaces_come_in_alphabetical_order_whatever_the_document_order
    schemas = { "Zeta" => empty_object, "Alpha" => empty_object }

    assert_equal "export interface Alpha {}\n\nexport interface Zeta {}\n", source(schemas)
  end

  def test_two_schemas_with_the_same_identifier_are_rejected
    schemas = { "A.B" => empty_object, "A_B" => empty_object }

    assert_raises(ArgumentError) { source(schemas) }
  end

  def test_document_without_components_is_empty
    assert_equal "", Boto::CLI::Frontend::TypeScriptTypes.new({ "openapi" => "3.1.0" }).source
  end

  def test_full_document_matches_the_golden_file
    document = document_for(TypeScriptTypesTestShop::AddressSchema, TypeScriptTypesTestShop::OrderSchema)

    assert_equal File.read(GOLDEN), Boto::CLI::Frontend::TypeScriptTypes.new(document).source
  end

  private

  def assert_fields(properties, *expected)
    schema = { "type" => "object", "properties" => properties, "required" => properties.keys }
    output = source("Thing" => schema)

    expected.each { |line| assert_includes output, "  #{line};\n" }
  end

  def source(schemas) = Boto::CLI::Frontend::TypeScriptTypes.new({ "components" => { "schemas" => schemas } }).source

  def document_for(*schemas)
    { "components" => { "schemas" => schemas.to_h { |schema| [schema.schema_name, schema.json_schema] } } }
  end

  def empty_object = { "type" => "object", "properties" => {} }
end
