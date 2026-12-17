# frozen_string_literal: true

require "test_helper"

# On PostgreSQL the UPDATE returns the row, so an update of a model is one statement. The SQLite tests in
# model_writing_test.rb cover the read-back that the other dialects do.
module ModelWritingPostgresShop
  class Item < Boto::Model
    field :name, String, max: 20
    field :qty, Integer
  end

  class ItemRepository < Boto::Repository
    entity Item
    table :model_writing_pg_items
  end
end

ModelWritingPostgresShop::Item.compile!(ids: :integer)

class PostgresModelWritingTest < Minitest::Test
  ITEMS = ModelWritingPostgresShop::ItemRepository
  NOW = Time.utc(2026, 12, 17, 12)

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    @pool.execute("DROP TABLE IF EXISTS model_writing_pg_items")
    @pool.execute("CREATE TABLE model_writing_pg_items (id SERIAL PRIMARY KEY, name VARCHAR(20) NOT NULL, " \
                  "qty INTEGER NOT NULL, created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)")
    Boto::Database::Connections.register(ModelWritingPostgresShop, @pool)
    ITEMS.prepare!(@pool)
    ITEMS.clock = -> { NOW }
    ITEMS.create(name: "caneca", qty: 1)
  end

  def teardown
    ITEMS.clock = nil
    Boto::Database::Connections.unregister(ModelWritingPostgresShop)
    @pool.execute("DROP TABLE IF EXISTS model_writing_pg_items")
    @pool.disconnect
  end

  def test_update_is_one_statement_that_returns_the_model
    updated = nil
    sqls = sql_during { updated = ITEMS.update(1, name: "camiseta") }

    assert_equal 1, sqls.size
    assert_match(/RETURNING/, sqls.first)
    assert_equal "camiseta", updated.name
    assert_equal 1, updated.qty
    assert_equal NOW, updated.updated_at
  end

  def test_update_of_a_missing_id_returns_nil_from_the_returning_statement
    assert_nil ITEMS.update(99, name: "nada")
  end

  private

  def sql_during
    sqls = []
    handle = @pool.instrument { |sql, _seconds| sqls << sql }
    yield
    sqls
  ensure
    @pool.unsubscribe(handle)
  end
end
