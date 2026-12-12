# frozen_string_literal: true

require "test_helper"

class ColumnTypeTest < Minitest::Test
  # The db_types both databases report, with the logical type Sequel gave them (json from jsonb, as pg_json does).
  CASES = {
    "integer" => :integer, "int(11)" => :integer, "bigint" => :integer, "smallint" => :integer,
    "numeric(10,0)" => :integer, "varchar(120)" => :string, "character varying(120)" => :string,
    "char(36)" => :string, "text" => :string, "boolean" => :boolean, "numeric(10,2)" => :decimal,
    "decimal(5,1)" => :decimal, "double precision" => :float, "real" => :float, "date" => :date,
    "timestamp without time zone" => :datetime, "timestamp with time zone" => :datetime,
    "time without time zone" => :time, "jsonb" => :json, "json" => :json, "bytea" => :blob, "blob" => :blob,
    "uuid" => nil, "interval" => nil, "" => nil
  }.freeze

  def test_each_db_type_maps_to_its_logical_type
    CASES.each do |db_type, type|
      actual = Boto::Orm::ColumnType.for(db_type)
      type.nil? ? assert_nil(actual, db_type.inspect) : assert_equal(type, actual, db_type.inspect)
    end
  end
end
