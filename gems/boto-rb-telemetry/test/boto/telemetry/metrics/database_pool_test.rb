# frozen_string_literal: true

require "test_helper"
require "boto/database"
require "sequel"

module PoolFakes
end

class DatabasePoolTest < Minitest::Test
  def teardown
    Boto::Database::Connections.unregister(PoolFakes)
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

  def test_reads_the_size_and_the_connections_in_use_of_the_registered_database
    database = Sequel.sqlite
    Boto::Database::Connections.register(PoolFakes, database)

    pool = Boto::Telemetry::Metrics::DatabasePool.new("PoolFakes").call

    assert_equal database.pool.max_size, pool[:size]
    if database.pool.respond_to?(:allocated)
      assert_equal database.pool.allocated.size, pool[:in_use]
    else
      assert_nil pool[:in_use]
    end
  ensure
    database&.disconnect
  end
end
