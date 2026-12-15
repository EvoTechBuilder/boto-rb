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
end

class AllocationTest < Minitest::Test
  REPO = AllocationTestShop::AccountRepository
  ROW_COUNT = 1_000
  GROUP_COUNT = 50
  WHERE_ROW_COUNT = 20
  CALLS = 500
  WARMUP_ROUNDS = 3
  SEED_TIME = Time.utc(2026, 12, 11)
  GROUP_NAMES = Array.new(GROUP_COUNT) { "group #{it}" }.freeze

  FIND_CEILING = 10
  WHERE_CEILING = 170
  CREATE_CEILING = 22
  SEQUEL_FIND = 128
  SEQUEL_WHERE = 1306
  SEQUEL_CREATE = 168

  def setup
    @pool = MemoryPool.open(
      "CREATE TABLE accounts (id INTEGER PRIMARY KEY, name VARCHAR(255) NOT NULL, created_at TIMESTAMP NOT NULL)",
      <<~SQL
        WITH RECURSIVE numbers(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM numbers WHERE n < #{ROW_COUNT})
        INSERT INTO accounts (id, name, created_at)
        SELECT n, 'group ' || ((n - 1) % #{GROUP_COUNT}), '2026-12-11 00:00:00.000000' FROM numbers
      SQL
    )
    Boto::Database::Connections.register(AllocationTestShop, @pool)
    REPO.prepare!(@pool)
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

  private

  def group_name(index) = GROUP_NAMES[index % GROUP_COUNT]

  # The block runs once per call with the call's index. Warm-up rounds fill the statement caches first, so the
  # measured calls are the steady state.
  def allocations_per_call
    WARMUP_ROUNDS.times { CALLS.times { yield it } }
    before = GC.stat(:total_allocated_objects)
    CALLS.times { yield it }
    (GC.stat(:total_allocated_objects) - before).fdiv(CALLS).round(2)
  end
end
