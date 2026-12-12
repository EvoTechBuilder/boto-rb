# frozen_string_literal: true

require "test_helper"

class ModelShapeTest < Minitest::Test
  def setup
    @pool = MemoryPool.open
  end

  def teardown
    @pool.disconnect
  end

  def test_table_without_id_or_timestamps_gives_the_model_neither
    @pool.execute("CREATE TABLE links (product_id INTEGER, tag_id INTEGER)")
    model = fresh_model

    Boto::Repository::Mapping::ModelShape.infer!(model, :links, @pool)

    refute_predicate model, :id?
    refute_predicate model, :timestamps?
  end

  def test_table_with_id_and_both_timestamps_keeps_them
    @pool.execute("CREATE TABLE things (id INTEGER PRIMARY KEY, created_at timestamp, updated_at timestamp)")
    model = fresh_model

    Boto::Repository::Mapping::ModelShape.infer!(model, :things, @pool)

    assert_predicate model, :id?
    assert_predicate model, :timestamps?
  end

  def test_one_timestamp_column_keeps_the_timestamps_for_the_schema_check
    @pool.execute("CREATE TABLE drafts (id INTEGER PRIMARY KEY, created_at timestamp)")
    model = fresh_model

    Boto::Repository::Mapping::ModelShape.infer!(model, :drafts, @pool)

    assert_predicate model, :timestamps?
  end

  def test_missing_table_leaves_the_model_as_it_is
    model = fresh_model

    Boto::Repository::Mapping::ModelShape.infer!(model, :nowhere, @pool)

    assert_predicate model, :id?
    assert_predicate model, :timestamps?
  end

  def test_compiled_model_is_left_alone
    @pool.execute("CREATE TABLE links (product_id INTEGER, tag_id INTEGER)")
    model = fresh_model.compile!

    Boto::Repository::Mapping::ModelShape.infer!(model, :links, @pool)

    assert_predicate model, :id?
  end

  private

  def fresh_model = Class.new(Boto::Model) { field :x, Integer }
end
