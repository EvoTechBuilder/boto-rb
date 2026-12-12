# frozen_string_literal: true

require "test_helper"
require "boto/database"

module PoolFakes
end

class DatabasePoolTest < Minitest::Test
  def setup
    @pool = Boto::Orm.connect("sqlite::memory:")
  end

  def teardown
    Boto::Database::Connections.unregister(PoolFakes)
    @pool.disconnect
  end

  def test_answers_nil_without_a_title
    assert_nil Boto::Telemetry::Metrics::DatabasePool.new(nil).call
  end

  def test_answers_nil_when_the_project_namespace_is_not_defined
    assert_nil Boto::Telemetry::Metrics::DatabasePool.new("NoSuchProject").call
  end

  def test_answers_nil_when_the_project_has_no_registered_database
    assert_nil Boto::Telemetry::Metrics::DatabasePool.new("PoolFakes").call
  end

  # An in-memory SQLite keeps one connection whatever the size asked for.
  def test_reads_the_size_and_the_connections_in_use_of_the_registered_pool
    Boto::Database::Connections.register(PoolFakes, @pool)

    assert_equal({ size: 1, in_use: 0 }, Boto::Telemetry::Metrics::DatabasePool.new("PoolFakes").call)
  end

  def test_in_use_counts_the_connection_held_by_a_running_transaction
    Boto::Database::Connections.register(PoolFakes, @pool)

    @pool.transaction do
      assert_equal 1, Boto::Telemetry::Metrics::DatabasePool.new("PoolFakes").call[:in_use]
    end
  end
end
