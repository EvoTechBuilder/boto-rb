# frozen_string_literal: true

require "test_helper"

# Repositories over the same table: one entity has an id (the default order of last), the other does not.
module LastShop
  Row = Data.define(:id, :name, :score)

  class Score < Boto::Model
    id false
    timestamps false
    field :name, String
    field :score, Integer
  end

  class RowRepository < Boto::Repository
    entity Row
    table :last_rows
  end

  class ScoreRepository < Boto::Repository
    entity Score
    table :last_rows
  end
end

LastShop::Score.compile!

# The names repeat, so the second order decides between the rows of one name.
module LastContract
  CREATE_SQL = "CREATE TABLE last_rows (id INTEGER PRIMARY KEY, name VARCHAR(20) NOT NULL, score INTEGER NOT NULL)"
  INSERT_SQL = "INSERT INTO last_rows (id, name, score) VALUES " \
               "(1, 'ana', 10), (2, 'bia', 30), (3, 'ana', 20), (4, 'cy', 30)"

  def setup_last_table
    @pool.execute("DROP TABLE IF EXISTS last_rows")
    @pool.execute(CREATE_SQL)
    @pool.execute(INSERT_SQL)
  end

  def teardown_last_table
    @pool.execute("DROP TABLE IF EXISTS last_rows")
    @pool.disconnect
  end

  def rows = @pool.query(:last_rows)

  def test_last_inverts_an_ascending_order
    assert_equal 4, rows.order(:id).last[:id]
  end

  def test_last_inverts_a_descending_order
    assert_equal 1, rows.order(rows[:id].desc).last[:id]
  end

  # Sequence of name asc, score desc: 3, 1, 2, 4 (last 4). Sequence of name desc, score asc: 4, 2, 1, 3 (last 3).
  def test_last_inverts_each_order_and_keeps_the_column_sequence
    assert_equal 4, rows.order(:name, rows[:score].desc).last[:id]
    assert_equal 3, rows.order(rows[:name].desc, :score).last[:id]
    assert_equal 4, rows.order(:name).order(:score).last[:id]
  end

  def test_last_without_an_order_raises_on_the_pool
    assert_raises(ArgumentError) { rows.last }
  end

  def test_last_with_a_limit_raises
    assert_raises(ArgumentError) { rows.order(:id).limit(2).last }
  end

  def test_last_with_an_offset_raises
    assert_raises(ArgumentError) { rows.order(:id).offset(1).last }
  end

  def test_last_of_no_rows_is_nil
    assert_nil rows.where(id: 99).order(:id).last
  end
end

class LastOnSqliteTest < Minitest::Test
  include LastContract

  def setup
    @pool = Boto::Orm.connect(sqlite_url, size: 2)
    setup_last_table
    Boto::Database::Connections.register(LastShop, @pool)
    [LastShop::RowRepository, LastShop::ScoreRepository].each { it.prepare!(@pool) }
  end

  def teardown
    Boto::Database::Connections.unregister(LastShop)
    teardown_last_table
  end

  def builder(repo) = repo.send(:shared_instance).query

  def test_the_repository_sorts_last_by_id_when_there_is_no_order
    assert_equal 4, builder(LastShop::RowRepository).last.id
  end

  def test_the_repository_refuses_last_without_an_order_when_the_entity_has_no_id
    assert_raises(ArgumentError) { builder(LastShop::ScoreRepository).last }
  end

  def test_the_repository_keeps_the_order_when_it_is_given
    last = builder(LastShop::ScoreRepository).order(:name, :score).last

    assert_equal ["cy", 30], [last.name, last.score]
  end
end

class LastOnPostgresTest < Minitest::Test
  include LastContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_last_table
  end

  def teardown = teardown_last_table
end
