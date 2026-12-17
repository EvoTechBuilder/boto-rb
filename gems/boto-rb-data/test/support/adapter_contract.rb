# frozen_string_literal: true

require "bigdecimal"
require "date"

# Behaviour both adapters share. The including test defines `open_adapter` (a connected adapter)
# and `schema_statements` (the fixture tables, in each dialect's DDL).
module AdapterContract
  ITEMS = "contract_items"
  PARENTS = "contract_parents"
  DROP_STATEMENTS = ["DROP TABLE IF EXISTS contract_items", "DROP TABLE IF EXISTS contract_parents"].freeze

  def setup
    super
    @adapter = open_adapter
    DROP_STATEMENTS.each { @adapter.execute(it) }
    schema_statements.each { @adapter.execute(it) }
  end

  def teardown
    super
    return unless @adapter&.alive?

    DROP_STATEMENTS.each { @adapter.execute(it) }
    @adapter.close
  end

  def test_integer_round_trip
    assert_equal(-7, round_trip("quantity", :integer, -7))
  end

  def test_string_round_trip_keeps_unicode
    assert_equal "ação ✓", round_trip("label", :string, "ação ✓")
  end

  def test_boolean_round_trip
    assert_equal true, round_trip("active", :boolean, true)
    assert_equal false, round_trip("active", :boolean, false)
  end

  def test_decimal_round_trip_keeps_the_digits
    ["10.50", "10.55", "1234.56", "-0.01"].each do |text|
      assert_equal BigDecimal(text), round_trip("amount", :decimal, BigDecimal(text)), text
    end
  end

  def test_date_round_trip
    assert_equal Date.new(2024, 1, 2), round_trip("issued_on", :date, Date.new(2024, 1, 2))
  end

  def test_time_round_trip_is_utc_with_microseconds
    read = round_trip("happened_at", :time, Time.utc(2024, 1, 2, 3, 4, 5, 123_456))

    assert_equal Time.utc(2024, 1, 2, 3, 4, 5, 123_456), read
    assert_predicate read, :utc?
  end

  def test_json_round_trip
    assert_equal({ "a" => 1, "b" => [true, nil] }, round_trip("payload", :json, { "a" => 1, "b" => [true, nil] }))
    assert_equal [1, "x"], round_trip("payload", :json, [1, "x"])
  end

  def test_nil_comes_back_as_nil_for_every_type
    assert_nil round_trip("quantity", :integer, nil)
    assert_nil round_trip("happened_at", :time, nil)
    assert_nil round_trip("payload", :json, nil)
  end

  def test_select_column_gives_a_flat_array_decoded
    first = insert_item(happened_at: Time.utc(2024, 1, 2, 3, 4, 5))
    insert_item(happened_at: nil)
    decoder = Boto::Orm::Decoder.for(:time, dialect.name)

    values = @adapter.select_column("SELECT #{q(:happened_at)} FROM #{q(ITEMS)} ORDER BY #{q(:id)}", decoder: decoder)

    assert_equal [Time.utc(2024, 1, 2, 3, 4, 5), nil], values
    by_id = "SELECT #{q(:id)} FROM #{q(ITEMS)} WHERE #{q(:id)} = #{dialect.placeholder(1)}"

    assert_equal [first], @adapter.select_column(by_id, [first])
  end

  def test_select_column_with_no_rows_is_empty
    assert_empty @adapter.select_column("SELECT #{q(:id)} FROM #{q(PARENTS)}")
  end

  def test_select_with_columns_names_the_columns_as_symbols
    @adapter.execute("INSERT INTO #{q(PARENTS)} (id) VALUES (5)")

    columns, rows = @adapter.select_with_columns("SELECT id AS parent_id FROM #{q(PARENTS)}")

    assert_equal [:parent_id], columns
    assert_predicate columns, :frozen?
    assert_equal [[5]], rows
  end

  def test_select_with_columns_keeps_the_names_when_there_are_no_rows
    columns, rows = @adapter.select_with_columns("SELECT id FROM #{q(PARENTS)} WHERE id < 0")

    assert_equal [:id], columns
    assert_empty rows
  end

  def test_insert_returns_the_id
    id = insert_item(label: "a")

    assert_kind_of Integer, id
    assert_operator id, :>, 0
  end

  def test_execute_returns_the_affected_rows
    insert_item(label: "a", quantity: 1)
    insert_item(label: "b", quantity: 1)

    assert_equal 2, @adapter.execute("UPDATE #{q(ITEMS)} SET #{q(:quantity)} = #{q(:quantity)} + 1")
  end

  def test_unique_violation_does_not_carry_the_value
    insert_item(label: "a", code: "secret-code-1")
    error = assert_raises(Boto::Orm::UniqueViolation) { insert_item(label: "b", code: "secret-code-1") }

    refute_includes error.message, "secret-code-1"
    assert_nil error.cause
  end

  def test_foreign_key_violation_does_not_carry_the_value
    error = assert_raises(Boto::Orm::ForeignKeyViolation) { insert_item(label: "a", parent_id: 424_242) }

    refute_includes error.message, "424242"
  end

  def test_not_null_violation
    assert_raises(Boto::Orm::NotNullViolation) { insert_item(label: nil) }
  end

  def test_other_driver_errors_become_the_base_error
    error = assert_raises(Boto::Orm::Error) { @adapter.select("SELECT * FROM contract_missing") }

    assert_instance_of Boto::Orm::Error, error
    assert_nil error.cause
  end

  def test_select_without_block_returns_arrays_in_column_order
    insert_item(label: "x", quantity: 2)

    rows = @adapter.select("SELECT #{q(:label)}, #{q(:quantity)} FROM #{q(ITEMS)} ORDER BY #{q(:id)}")

    assert_equal [["x", 2]], rows
    assert_kind_of Array, rows.first
  end

  def test_select_with_block_yields_arrays
    insert_item(label: "x", quantity: 2)
    rows = []

    @adapter.select("SELECT #{q(:label)}, #{q(:quantity)} FROM #{q(ITEMS)}") { rows << it }

    assert_equal [["x", 2]], rows
  end

  def test_alive_until_closed
    assert_predicate @adapter, :alive?

    @adapter.close

    refute_predicate @adapter, :alive?
  end

  private

  def dialect
    @adapter.dialect
  end

  def q(name)
    dialect.quote(name)
  end

  def returning
    dialect.returning? ? " RETURNING #{q(:id)}" : ""
  end

  def round_trip(column, type, value)
    id = insert_item(column.to_sym => value)
    row = @adapter.select(
      "SELECT #{q(column)} FROM #{q(ITEMS)} WHERE #{q(:id)} = #{dialect.placeholder(1)}",
      [id],
      decoders: [Boto::Orm::Decoder.for(type, dialect.name)]
    )
    row.first.first
  end

  def insert_item(label: "a", **values)
    values = { label: label, **values }
    columns = values.keys.map { q(it) }.join(", ")
    placeholders = (1..values.size).map { dialect.placeholder(it) }.join(", ")
    @adapter.insert("INSERT INTO #{q(ITEMS)} (#{columns}) VALUES (#{placeholders})#{returning}", values.values)
  end
end
