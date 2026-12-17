# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../lib/orm_bench/database"
require_relative "../../lib/orm_bench/operations"

class OperationsTest < Minitest::Test
  DATASET = 10_000

  # Answers the batch checks from a Hash of stored scores (keys: emails or ids), as the pg gem would.
  class FakeDatabase
    def initialize(stored) = @stored = stored

    def scores_by_email(emails) = @stored.slice(*emails)
    def scores_by_id(ids) = @stored.slice(*ids)
  end

  def setup
    @operations = OrmBench::Operations.new(dataset: DATASET, database: FakeDatabase.new({}))
  end

  def test_full_group_score_sum_matches_the_seeded_scores
    scores = (1..1000).map { (it * OrmBench::Operations::STRIDE) % 1000 }

    assert_equal scores.sum, OrmBench::Operations::FULL_GROUP_SCORE_SUM
  end

  def test_values_expects_the_ids_of_its_group_in_any_order
    input = @operations.inputs(:values, 1).first

    assert_equal ((input.value * 100) + 1)..((input.value * 100) + 100), input.expected
    assert @operations.valid?(:values, input.expected.to_a.reverse, input)
    refute @operations.valid?(:values, input.expected.to_a.drop(1), input)
  end

  def test_sum_expects_the_full_group_sum
    input = @operations.inputs(:sum, 1).first

    assert_equal OrmBench::Operations::FULL_GROUP_SCORE_SUM, input.expected
    assert @operations.valid?(:sum, input.expected, input)
    refute @operations.valid?(:sum, input.expected + 1, input)
  end

  def test_insert_many_builds_fresh_batches_with_distinct_emails
    inputs = @operations.inputs(:insert_many, 3)
    emails = inputs.flat_map { |input| input.value.map { it[:email] } }

    assert(inputs.all? { it.value.size == OrmBench::Operations::BATCH_SIZE })
    assert_equal emails.uniq, emails
  end

  def test_insert_many_checks_every_row_landed
    input = @operations.inputs(:insert_many, 1).first
    database = FakeDatabase.new(input.expected)

    assert OrmBench::Operations.new(dataset: DATASET, database: database).valid?(:insert_many, nil, input)
    partial = FakeDatabase.new(input.expected.drop(1).to_h)
    refute OrmBench::Operations.new(dataset: DATASET, database: partial).valid?(:insert_many, nil, input)
  end

  def test_upsert_many_targets_seeded_rows_without_repeating_a_key
    input = @operations.inputs(:upsert_many, 1).first
    ids = input.value.map { it[:email] }

    assert_equal OrmBench::Operations::BATCH_SIZE, ids.uniq.size
    assert(input.value.all? { it[:email] == "seed#{it[:name].split.last}@example.com" })
    assert_equal input.value.map { it[:email] }.sort, input.expected.keys.sort
  end

  def test_upsert_many_checks_the_new_scores
    input = @operations.inputs(:upsert_many, 1).first
    stored = input.expected.dup
    database = FakeDatabase.new(stored)

    assert OrmBench::Operations.new(dataset: DATASET, database: database).valid?(:upsert_many, nil, input)
    stale = FakeDatabase.new(stored.transform_values { it - 1 })
    refute OrmBench::Operations.new(dataset: DATASET, database: stale).valid?(:upsert_many, nil, input)
  end

  def test_update_many_targets_seeded_ids_and_checks_their_scores
    input = @operations.inputs(:update_many, 1).first
    ids = input.value.map { it[:id] }

    assert_equal OrmBench::Operations::BATCH_SIZE, ids.uniq.size
    assert(ids.all? { it.between?(1, OrmBench::Database::UPDATE_ROWS) })
    assert_equal input.value.map { it[:id] }.sort, input.expected.keys.sort
    assert OrmBench::Operations.new(dataset: DATASET, database: FakeDatabase.new(input.expected))
                               .valid?(:update_many, nil, input)
  end

  def test_create_keeps_its_row_and_expected_email
    input = @operations.inputs(:create, 1).first

    assert_equal input.value[:email], input.expected
  end
end
