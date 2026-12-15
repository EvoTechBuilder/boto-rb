# frozen_string_literal: true

require "test_helper"

module RepositoryTestShop
  Item = Data.define(:id, :name)

  class ItemRepository < Boto::Repository
    entity Item
    table :items
  end

  class NoEntityRepository < Boto::Repository
    table :items
  end

  class NoTableRepository < Boto::Repository
    entity Item
  end

  class UnpreparedRepository < Boto::Repository
    entity Item
    table :items
  end
end

class RepositoryTest < Minitest::Test
  ITEMS_TABLE = "CREATE TABLE items (id INTEGER PRIMARY KEY, name VARCHAR(255))"

  def setup
    @pool = MemoryPool.open(ITEMS_TABLE, "INSERT INTO items (name) VALUES ('Caneca')")
    Boto::Database::Connections.register(RepositoryTestShop, @pool)
    RepositoryTestShop::ItemRepository.prepare!(@pool)
  end

  def teardown
    Boto::Database::Connections.unregister(RepositoryTestShop)
    @pool.disconnect
  end

  def test_declared_needs_both_an_entity_and_a_table
    assert_predicate RepositoryTestShop::ItemRepository, :declared?
    refute_predicate RepositoryTestShop::NoEntityRepository, :declared?
    refute_predicate RepositoryTestShop::NoTableRepository, :declared?
  end

  def test_entity_defines_a_finder_for_each_member
    assert_respond_to RepositoryTestShop::ItemRepository, :find_by_id
    assert_respond_to RepositoryTestShop::ItemRepository, :find_by_name
  end

  def test_check_passes_when_every_member_is_a_column
    assert_nil RepositoryTestShop::ItemRepository.check!(@pool)
  end

  def test_check_names_the_missing_column
    db = MemoryPool.open("CREATE TABLE items (id INTEGER PRIMARY KEY)")

    error = assert_raises(Boto::Repository::SchemaMismatch) { RepositoryTestShop::ItemRepository.check!(db) }

    assert_equal %(RepositoryTestShop::ItemRepository: column "name" of RepositoryTestShop::Item ) +
                 "is missing in table items", error.message
  ensure
    db&.disconnect
  end

  def test_check_names_a_missing_table
    db = MemoryPool.open

    error = assert_raises(Boto::Repository::SchemaMismatch) { RepositoryTestShop::ItemRepository.check!(db) }

    assert_equal "RepositoryTestShop::ItemRepository: table items does not exist", error.message
  ensure
    db&.disconnect
  end

  def test_a_repository_without_entity_explains_how_to_declare_it
    error = assert_raises(Boto::Repository::MissingDeclarationError) do
      RepositoryTestShop::NoEntityRepository.find(1)
    end

    assert_equal "RepositoryTestShop::NoEntityRepository has no entity; declare it with `entity YourData`",
                 error.message
  end

  def test_a_repository_without_table_explains_how_to_declare_it
    error = assert_raises(Boto::Repository::MissingDeclarationError) do
      RepositoryTestShop::NoTableRepository.find(1)
    end

    assert_equal "RepositoryTestShop::NoTableRepository has no table; declare it with `table :name`", error.message
  end

  def test_a_repository_without_a_database_explains_how_to_add_one
    Boto::Database::Connections.unregister(RepositoryTestShop)

    error = assert_raises(Boto::Database::MissingDatabaseError) { RepositoryTestShop::ItemRepository.find(1) }

    assert_includes error.message, "add plugin.use :database"
  end

  def test_a_repository_that_was_never_prepared_explains_prepare
    error = assert_raises(Boto::Repository::MissingDeclarationError) do
      RepositoryTestShop::UnpreparedRepository.find(1)
    end

    assert_equal "RepositoryTestShop::UnpreparedRepository is not prepared: call prepare! with its database first",
                 error.message
  end

  def test_the_connection_is_read_on_each_call
    other = MemoryPool.open(ITEMS_TABLE, "INSERT INTO items (name) VALUES ('Outra')")
    assert_equal "Caneca", RepositoryTestShop::ItemRepository.find(1).name

    Boto::Database::Connections.register(RepositoryTestShop, other)

    assert_equal "Outra", RepositoryTestShop::ItemRepository.find(1).name
  ensure
    other&.disconnect
  end
end
