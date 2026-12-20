# frozen_string_literal: true

require "test_helper"
require "async"

# Connections with a fake target: the order of hand-overs is controlled, and no database is needed.
class PoolFairnessTest < Minitest::Test
  WAITERS = 3
  FIBERS = 100
  POOL_SIZE = 2
  POLL_INTERVAL = 0.001
  POLL_DEADLINE = 2
  CHECKOUT_TIMEOUT = 5
  SHORT_TIMEOUT = 0.01
  WORK_TIME = 0.001

  class FakeAdapter
    attr_accessor :alive

    def initialize
      @alive = true
      @closed = false
    end

    def alive?
      @alive
    end

    def idle_transaction?
      true
    end

    def close
      @closed = true
    end

    def closed?
      @closed
    end
  end

  class FakeAdapterClass
    attr_reader :opened

    def initialize
      @opened = []
    end

    def connect(**)
      FakeAdapter.new.tap { @opened << it }
    end
  end

  class FakeTarget
    attr_reader :adapter_class, :settings

    def initialize
      @adapter_class = FakeAdapterClass.new
      @settings = {}
    end
  end

  # Simulates the delivery that lands on the same instant the waiter gives up.
  class HandOffOnGiveUp < Boto::Orm::Pool::Connections
    attr_accessor :handed

    private

    def await(ticket)
      @mutex.synchronize { @waiters.hand_off?(handed) }
      withdraw(ticket)
    end
  end

  def connections(size: 1, checkout_timeout: CHECKOUT_TIMEOUT, target: FakeTarget.new)
    Boto::Orm::Pool::Connections.new(target, size: size, checkout_timeout: checkout_timeout)
  end

  def test_fibers_are_served_in_arrival_order
    pool = connections
    holder = pool.checkout
    served = []

    Sync do
      WAITERS.times do |i|
        Async do
          adapter = pool.checkout
          served << i
          pool.checkin(adapter)
        end
        wait_until("fiber #{i} queued") { pool.stats[:waiting] == i + 1 }
      end
      pool.checkin(holder)
    end

    assert_equal (0...WAITERS).to_a, served
  end

  def test_threads_are_served_in_arrival_order
    pool = connections
    holder = pool.checkout
    served = []
    lock = Mutex.new

    threads = Array.new(WAITERS) do |i|
      thread = Thread.new do
        adapter = pool.checkout
        lock.synchronize { served << i }
        pool.checkin(adapter)
      end
      wait_until("thread #{i} queued") { pool.stats[:waiting] == i + 1 }
      thread
    end
    pool.checkin(holder)
    threads.each(&:join)

    assert_equal (0...WAITERS).to_a, served
  end

  def test_newcomer_queues_behind_a_connection_just_handed_over
    pool = connections
    holder = pool.checkout
    served = []

    Sync do
      waiter = Async do
        adapter = pool.checkout
        served << :waiter
        pool.checkin(adapter)
      end
      wait_until("waiter queued") { pool.stats[:waiting] == 1 }

      pool.checkin(holder)
      newcomer = Async do
        adapter = pool.checkout
        served << :newcomer
        pool.checkin(adapter)
      end
      [waiter, newcomer].each(&:wait)
    end

    assert_equal %i[waiter newcomer], served
  end

  def test_delivery_at_the_timeout_instant_is_not_lost
    pool = HandOffOnGiveUp.new(FakeTarget.new, size: 1, checkout_timeout: SHORT_TIMEOUT)
    holder = pool.checkout
    pool.handed = holder

    assert_same holder, pool.checkout
    assert_equal 0, pool.stats[:waiting]
  end

  def test_timeout_without_delivery_raises_and_leaves_the_queue
    pool = connections(checkout_timeout: SHORT_TIMEOUT)
    holder = pool.checkout

    error = assert_raises(Boto::Orm::PoolTimeout) { pool.checkout }
    assert_equal "no connection available within #{SHORT_TIMEOUT}s", error.message
    assert_equal 0, pool.stats[:waiting]

    pool.checkin(holder)
    assert_same holder, pool.checkout, "the connection went to the gone waiter instead of the idle list"
  end

  def test_dead_connection_on_checkout_wakes_the_next_waiter_to_open_one
    target = FakeTarget.new
    pool = connections(target: target)
    holder = pool.checkout
    holder.alive = false
    served = []

    Sync do
      first = Async { served << pool.checkout.tap { pool.checkin(it) } }
      second = Async { served << pool.checkout.tap { pool.checkin(it) } }
      wait_until("two waiters queued") { pool.stats[:waiting] == 2 }

      pool.checkin(holder)
      [first, second].each(&:wait)
    end

    assert_equal 2, served.size
    assert served.all?(&:alive?)
    assert_equal 2, target.adapter_class.opened.size
    assert_equal 0, pool.stats[:in_use]
  end

  def test_connection_returned_to_a_closed_pool_is_closed_and_frees_its_slot
    pool = connections
    adapter = pool.checkout
    pool.close

    pool.checkin(adapter)

    assert_predicate adapter, :closed?
    assert_equal 0, pool.stats[:in_use]
  end

  def test_many_fibers_share_a_small_pool
    target = FakeTarget.new
    pool = connections(size: POOL_SIZE, target: target)
    done = 0

    Sync do
      Array.new(FIBERS) do
        Async do
          adapter = pool.checkout
          sleep WORK_TIME
          pool.checkin(adapter)
          done += 1
        end
      end.each(&:wait)
    end

    assert_equal FIBERS, done
    assert_equal POOL_SIZE, target.adapter_class.opened.size
  end

  def test_stats_count_the_queue
    pool = connections
    holder = pool.checkout

    Sync do
      tasks = Array.new(WAITERS) { Async { pool.checkin(pool.checkout) } }
      wait_until("#{WAITERS} queued") { pool.stats[:waiting] == WAITERS }
      assert_equal({ size: 1, in_use: 1, waiting: WAITERS }, pool.stats)

      pool.checkin(holder)
      tasks.each(&:wait)
    end

    assert_equal 0, pool.stats[:waiting]
  end

  private

  def wait_until(message)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + POLL_DEADLINE
    until yield
      raise "timed out waiting for: #{message}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep POLL_INTERVAL
    end
  end
end
