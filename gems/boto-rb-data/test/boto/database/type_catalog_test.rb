# frozen_string_literal: true

require "test_helper"

class TypeCatalogTest < Minitest::Test
  CATALOG = Boto::Database::TypeCatalog

  def test_string_uses_the_size_and_defaults_to_255
    assert_equal "varchar(120)", CATALOG.sql_type(:string, :postgres, size: 120)
    assert_equal "varchar(255)", CATALOG.sql_type(:string, :sqlite)
  end

  def test_decimal_is_numeric_on_postgres_and_sqlite_and_decimal_on_mysql
    assert_equal "numeric(10,2)", CATALOG.sql_type(:decimal, :postgres, precision: 10, scale: 2)
    assert_equal "numeric(10,2)", CATALOG.sql_type(:decimal, :sqlite, precision: 10, scale: 2)
    assert_equal "decimal(10,2)", CATALOG.sql_type(:decimal, :mysql, precision: 10, scale: 2)
  end

  def test_json_is_jsonb_text_and_json
    assert_equal ["jsonb", "text", "json"], adapters_for(:json)
  end

  def test_uuid_is_native_or_a_36_character_string
    assert_equal ["uuid", "varchar(36)", "char(36)"], adapters_for(:uuid)
  end

  def test_boolean_is_tinyint_on_mysql
    assert_equal ["boolean", "boolean", "tinyint(1)"], adapters_for(:boolean)
  end

  def test_integer_and_bigint
    assert_equal ["integer", "integer", "int"], adapters_for(:integer)
    assert_equal ["bigint", "integer", "bigint"], adapters_for(:bigint)
  end

  def test_every_type_maps_every_adapter
    CATALOG::SQL.each do |type, mapping|
      assert_equal CATALOG::ADAPTERS.sort, mapping.keys.sort, "#{type} misses an adapter"
    end
  end

  def test_common_options_are_valid_for_any_type
    assert_empty CATALOG.validate(:integer, null: false, default: 0, unique: true, index: true)
  end

  def test_size_is_not_an_option_of_integer
    assert_equal ["size is not an option of integer"], CATALOG.validate(:integer, size: 10)
  end

  def test_decimal_requires_precision_and_scale
    assert_equal ["decimal requires precision:", "decimal requires scale:"], CATALOG.validate(:decimal, {})
  end

  def test_numeric_options_must_be_valid
    assert_equal ["size must be a positive Integer"], CATALOG.validate(:string, size: 0)
    assert_equal ["scale must be an Integer >= 0"], CATALOG.validate(:decimal, precision: 10, scale: -1)
    assert_equal ["precision must be a positive Integer"], CATALOG.validate(:decimal, precision: "10", scale: 2)
  end

  def test_unknown_type_lists_the_known_ones
    messages = CATALOG.validate(:strng, {})

    assert_equal 1, messages.size
    assert_includes messages.first, "unknown type :strng"
    assert_includes messages.first, "string"
  end

  def test_check_raises_every_message_joined
    error = assert_raises(ArgumentError) { CATALOG.check!(:decimal, {}) }

    assert_equal "decimal requires precision:; decimal requires scale:", error.message
  end

  def test_sql_type_refuses_invalid_options
    assert_raises(ArgumentError) { CATALOG.sql_type(:decimal, :postgres, {}) }
  end

  def test_unsupported_adapter_is_an_error
    error = assert_raises(ArgumentError) { CATALOG.sql_type(:string, :oracle) }

    assert_equal "oracle is not a supported adapter", error.message
  end

  def test_column_options_keep_only_what_the_column_takes
    assert_equal({ null: false }, CATALOG.column_options(size: 10, null: false))
  end

  def test_compatible_reads_the_sql_type_of_each_column
    assert CATALOG.compatible?(:integer, column("integer"))
    assert CATALOG.compatible?(:bigint, column("bigint"))
    assert CATALOG.compatible?(:time, column("timestamp"))
    refute CATALOG.compatible?(:string, column("integer"))
    refute CATALOG.compatible?(:unknown, column("varchar(255)"))
  end

  def test_compatible_reads_the_postgres_db_type
    assert CATALOG.compatible?(:string, column("character varying(120)"))
    assert CATALOG.compatible?(:text, column("text"))
    refute CATALOG.compatible?(:text, column("character varying(255)"))
    refute CATALOG.compatible?(:string, column("text"))
    assert CATALOG.compatible?(:json, column("jsonb"))
    refute CATALOG.compatible?(:string, column("jsonb"))
    assert CATALOG.compatible?(:uuid, column("uuid"))
    refute CATALOG.compatible?(:uuid, column("integer"))
    assert CATALOG.compatible?(:decimal, column("numeric(10,2)"))
    refute CATALOG.compatible?(:decimal, column("double precision"))
  end

  def test_compatible_tells_text_string_json_uuid_and_decimal_apart_on_sqlite
    refute CATALOG.compatible?(:text, column("varchar(255)"))
    refute CATALOG.compatible?(:string, column("text"))
    refute CATALOG.compatible?(:json, column("varchar(255)"))
    refute CATALOG.compatible?(:uuid, column("varchar(255)"))
    refute CATALOG.compatible?(:decimal, column("varchar(255)"))
    assert CATALOG.compatible?(:uuid, column("varchar(36)"))
    assert CATALOG.compatible?(:decimal, column("numeric(10,2)"))
    assert CATALOG.compatible?(:integer, column("integer"))
  end

  def test_unknown_type_suggests_the_closest_one
    assert_equal ["unknown type :strin (did you mean :string?)"], CATALOG.validate(:strin, {})
  end

  private

  def adapters_for(type)
    CATALOG::ADAPTERS.map { CATALOG.sql_type(type, _1) }
  end

  # The column the Orm reads, with its SQL type in lowercase, as compatible? expects.
  def column(db_type) = Boto::Orm::Column.new(name: :value, type: nil, db_type: db_type, null: true, default: nil,
                                              primary_key: false)
end
