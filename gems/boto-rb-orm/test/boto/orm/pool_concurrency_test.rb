# frozen_string_literal: true

require "test_helper"
require "async"

# Fibers on one reactor share the pool; these tests need PostgreSQL because only pg yields to the scheduler.
class PoolConcurrencyTest < Minitest::Test
  FIBERS = 6
  # FROM, not a column: pg_sleep returns void, which the type map warns about.
  SLEEP_SQL = "SELECT 1 FROM pg_sleep(0.1)"
  LONG_SLEEP_SQL = "SELECT 1 FROM pg_sleep(0.3)"
  PID_SQL = "SELECT pg_backend_pid()"
  # Six 0.1 s queries in a row take 0.6 s; two connections bring them near 0.3 s.
  PARALLEL_CEILING = 0.5

  def pool(size:, checkout_timeout: 5)
    Boto::Orm.connect(postgres_url_or_skip, size: size, checkout_timeout: checkout_timeout)
  end

  def test_fibers_share_two_connections_and_some_wait
    pool = pool(size: 2)
    waiting_seen = 0
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    Sync do
      FIBERS.times.map do
        Async do
          waiting_seen = [waiting_seen, pool.stats[:waiting]].max
          pool.select(SLEEP_SQL)
        end
      end.each(&:wait)
    end

    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    assert_operator elapsed, :<, PARALLEL_CEILING, "took #{elapsed}s: the fibers did not run in parallel"
    assert_operator waiting_seen, :>, 0
  ensure
    pool&.disconnect
  end

  def test_fiber_waiting_longer_than_checkout_timeout_gets_pool_timeout
    pool = pool(size: 1, checkout_timeout: 0.05)

    Sync do
      holder = Async { pool.transaction { pool.execute(LONG_SLEEP_SQL) } }
      waiter = Async { pool.select("SELECT 1") }

      error = assert_raises(Boto::Orm::PoolTimeout) { waiter.wait }
      assert_equal "no connection available within 0.05s", error.message
      holder.wait
    end
  ensure
    pool&.disconnect
  end

  def test_child_fiber_does_not_inherit_the_transaction_connection
    pool = pool(size: 2)

    Sync do
      pool.transaction do
        outer_pid = pool.select(PID_SQL).first.first
        child_pid = Async { pool.select(PID_SQL).first.first }.wait

        refute_equal outer_pid, child_pid
      end
    end
  ensure
    pool&.disconnect
  end

  def test_child_fiber_inside_a_transaction_waits_when_no_other_connection_is_free
    pool = pool(size: 1, checkout_timeout: 0.05)

    Sync do
      pool.transaction do
        error = assert_raises(Boto::Orm::PoolTimeout) { Async { pool.select("SELECT 1") }.wait }

        assert_includes error.message, "no connection available"
      end
    end
  ensure
    pool&.disconnect
  end
end
