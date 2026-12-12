# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class ConnectionsTest < Minitest::Test
  module CatalogoTestShop; end

  def setup
    @pool = Boto::Orm.connect("sqlite::memory:")
  end

  def teardown
    Boto::Database::Connections.unregister(CatalogoTestShop)
    @pool.disconnect
  end

  def test_register_then_for_returns_the_pool
    Boto::Database::Connections.register(CatalogoTestShop, @pool)

    assert_same @pool, Boto::Database::Connections.for(CatalogoTestShop)
    assert Boto::Database::Connections.registered?(CatalogoTestShop)
  end

  def test_unregister_removes_the_pool
    Boto::Database::Connections.register(CatalogoTestShop, @pool)
    Boto::Database::Connections.unregister(CatalogoTestShop)

    refute Boto::Database::Connections.registered?(CatalogoTestShop)
  end

  def test_for_without_registration_explains_how_to_add_the_database
    error = assert_raises(Boto::Database::MissingDatabaseError) do
      Boto::Database::Connections.for(CatalogoTestShop)
    end

    assert_equal "#{CatalogoTestShop} has no database: create config/database.yml, or add plugin.use :database to its config/plugins.rb",
                 error.message
  end

  def test_open_connects_to_a_sqlite_file_in_a_new_folder
    Dir.mktmpdir do |dir|
      pool = Boto::Database::Connections.open("sqlite://#{dir}/nova/x.sqlite3", size: 1)

      assert_equal [[1]], pool.select("SELECT 1")
    ensure
      pool&.disconnect
    end
  end

  def test_open_by_url_alone
    pool = Boto::Database::Connections.open("sqlite::memory:", size: 1)

    assert_equal [[1]], pool.select("SELECT 1")
  ensure
    pool&.disconnect
  end

  def test_open_by_options_alone
    pool = Boto::Database::Connections.open(nil, { adapter: "sqlite", database: ":memory:" }, size: 1)

    assert_equal [[1]], pool.select("SELECT 1")
  ensure
    pool&.disconnect
  end

  def test_open_failure_raises_connection_error_without_the_url
    error = assert_raises(Boto::Database::ConnectionError) do
      Boto::Database::Connections.open("postgres://app:s3cret@127.0.0.1:1/nada", size: 1)
    end

    assert_match(/\Adatabase: could not connect \(\w+(::\w+)*\)\z/, error.message)
    refute_includes error.message, "s3cret"
    assert_nil error.cause
  end
end
