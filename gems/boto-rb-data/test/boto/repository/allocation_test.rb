# frozen_string_literal: true

require "test_helper"

# Allocations per call of the repository hot paths, on SQLite in memory. The ceilings are the numbers measured for
# this repository, rounded up; the Sequel baselines (benchmarks/results/2026-12-11-sequel-baseline.md) must stay above
# them, so a change that makes a call allocate more than the Sequel one fails here.
module AllocationTestShop
  Account = Data.define(:id, :name, :created_at)

  class AccountRepository < Boto::Repository
    entity Account
    table :accounts
  end

  class WideAccount < Boto::Model
    timestamps false
    field :name, String, max: 255
    field :active, Boto::Boolean
  end

  class WideAccountRepository < Boto::Repository
    entity WideAccount
    table :wide_accounts
  end
end

class AllocationTest < Minitest::Test
  REPO = AllocationTestShop::AccountRepository
  ROW_COUNT = 1_000
  GROUP_COUNT = 50
  WHERE_ROW_COUNT = 20
  CALLS = 500
  WARMUP_ROUNDS = 3
  # The lowest of a few rounds: YJIT may allocate a stray object of its own in one of them.
  MEASURE_ROUNDS = 3
  SEED_TIME = Time.utc(2026, 12, 11)
  GROUP_NAMES = Array.new(GROUP_COUNT) { "group #{it}" }.freeze

  FIND_CEILING = 10
  WHERE_CEILING = 170
  CREATE_CEILING = 22
  SEQUEL_FIND = 128
  SEQUEL_WHERE = 1306
  SEQUEL_CREATE = 168
  WIDE_ROW_COUNT = 100
  WIDE_NAME = "wide"
  WIDE_REPO = AllocationTestShop::WideAccountRepository
  # Model rows: the read builds the model from the row without a Hash per row (the Data path above is unchanged).
  MODEL_FIND_CEILING = 7
  MODEL_WIDE_CEILING = 510
  # The update of a model checks and writes the names given only: 34 objects before that, 22 measured after it.
  MODEL_UPDATE_CEILING = 24
  # SQLite builds an Array per row in the driver; the column is not copied again (133 when each row was, 128 now on
  # Ruby 4.0, 130 on a CI cell of the matrix): the ceiling keeps a little room under the 133 of the copy.
  VALUES_ONE_COLUMN_CEILING = 132
  # insert_many: the objects each row adds, from the difference between 100 and 10 rows (8.02 measured).
  BULK_ROW_CEILING = 9

  def setup
    @pool = MemoryPool.open(
      "CREATE TABLE accounts (id INTEGER PRIMARY KEY, name VARCHAR(255) NOT NULL, created_at TIMESTAMP NOT NULL)",
      <<~SQL,
        WITH RECURSIVE numbers(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM numbers WHERE n < #{ROW_COUNT})
        INSERT INTO accounts (id, name, created_at)
        SELECT n, 'group ' || ((n - 1) % #{GROUP_COUNT}), '2026-12-11 00:00:00.000000' FROM numbers
      SQL
      "CREATE TABLE wide_accounts (id INTEGER PRIMARY KEY, name VARCHAR(255) NOT NULL, active INTEGER NOT NULL)",
      <<~SQL
        WITH RECURSIVE numbers(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM numbers WHERE n < #{WIDE_ROW_COUNT})
        INSERT INTO wide_accounts (id, name, active) SELECT n, '#{WIDE_NAME}', 1 FROM numbers
      SQL
    )
    Boto::Database::Connections.register(AllocationTestShop, @pool)
    REPO.prepare!(@pool)
    WIDE_REPO.prepare!(@pool)
    REPO.clock = -> { SEED_TIME }
  end

  def teardown
    REPO.clock = nil
    Boto::Database::Connections.unregister(AllocationTestShop)
    @pool.disconnect
  end

  def test_find_allocates_under_the_ceiling_and_under_sequel
    assert_operator allocations_per_call { |index| REPO.find((index % ROW_COUNT) + 1) }, :<=, FIND_CEILING
    assert_operator FIND_CEILING, :<, SEQUEL_FIND
  end

  def test_where_of_twenty_rows_allocates_under_the_ceiling_and_under_sequel
    assert_equal WHERE_ROW_COUNT, REPO.where(name: GROUP_NAMES[0]).size

    assert_operator allocations_per_call { |index| REPO.where(name: group_name(index)) }, :<=, WHERE_CEILING
    assert_operator WHERE_CEILING, :<, SEQUEL_WHERE
  end

  def test_create_allocates_under_the_ceiling_and_under_sequel
    assert_operator allocations_per_call { |index| REPO.create(name: group_name(index)) }, :<=, CREATE_CEILING
    assert_operator CREATE_CEILING, :<, SEQUEL_CREATE
  end

  def test_a_model_find_allocates_under_its_ceiling
    assert_operator allocations_per_call { |index| WIDE_REPO.find((index % WIDE_ROW_COUNT) + 1) },
                    :<=, MODEL_FIND_CEILING
  end

  def test_a_model_where_and_all_of_a_hundred_rows_allocate_under_their_ceiling
    assert_equal WIDE_ROW_COUNT, WIDE_REPO.where(name: WIDE_NAME).size

    assert_operator allocations_per_call { WIDE_REPO.where(name: WIDE_NAME) }, :<=, MODEL_WIDE_CEILING
    assert_operator allocations_per_call { WIDE_REPO.all }, :<=, MODEL_WIDE_CEILING
  end

  # values reads one column of each row with no entity and no Hash: it must allocate less than all of the same rows.
  def test_values_of_one_column_of_a_hundred_rows_allocate_less_than_all
    assert_equal WIDE_ROW_COUNT, WIDE_REPO.send(:shared_instance).query.values(:id).size

    values = allocations_per_call { WIDE_REPO.send(:shared_instance).query.values(:id) }
    entities = allocations_per_call { WIDE_REPO.all }

    assert_operator values, :<, entities
  end

  def test_values_of_one_column_allocate_under_its_ceiling
    allocations = allocations_per_call { WIDE_REPO.send(:shared_instance).query.values(:id) }
    assert_operator allocations, :<=, VALUES_ONE_COLUMN_CEILING
  end

  def test_a_model_update_of_two_names_allocates_under_its_ceiling
    allocations = allocations_per_call do |index|
      WIDE_REPO.update((index % WIDE_ROW_COUNT) + 1, name: WIDE_NAME, active: false)
    end

    assert_operator allocations, :<=, MODEL_UPDATE_CEILING
  end

  def test_insert_many_allocates_a_constant_amount_per_row
    per_row = (bulk_insert_allocations(100) - bulk_insert_allocations(10)) / 90.0

    assert_operator per_row, :<=, BULK_ROW_CEILING
  end

  def test_insert_many_costs_less_per_row_than_a_create
    create = allocations_per_call { |index| REPO.create(name: group_name(index)) }

    assert_operator bulk_insert_allocations(100) / 100.0, :<, create
  end

  private

  # Warm-up first: the statement for this row count is compiled and kept before the count starts.
  def bulk_insert_allocations(count)
    rows = Array.new(count) { |index| { name: group_name(index) } }
    REPO.insert_many(rows)
    allocations_during { REPO.insert_many(rows) }
  end

  def group_name(index) = GROUP_NAMES[index % GROUP_COUNT]

  # The block runs once per call with the call's index. Warm-up rounds fill the statement caches first, so the
  # measured calls are the steady state.
  def allocations_per_call(&)
    WARMUP_ROUNDS.times { CALLS.times(&) }
    Array.new(MEASURE_ROUNDS) { allocations_of_one_round(&) }.min
  end

  def allocations_of_one_round(&)
    before = GC.stat(:total_allocated_objects)
    CALLS.times(&)
    (GC.stat(:total_allocated_objects) - before).fdiv(CALLS).round(2)
  end
end
