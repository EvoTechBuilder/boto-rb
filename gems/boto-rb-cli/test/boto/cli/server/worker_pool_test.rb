# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"

class Boto::CLI::WorkerPoolTest < Minitest::Test
  POLL = 0.01
  WAIT_POLLS = 500
  JOIN_LIMIT = 10
  READY_PREFIX = "ready-"
  RESTART_MESSAGE = "starting another"

  def setup
    skip "fork is not available here" unless Process.respond_to?(:fork)
  end

  def test_stop_drains_the_workers_and_leaves_none_running
    Dir.mktmpdir do |dir|
      pool = Boto::CLI::Server::WorkerPool.new(count: 2, timeout: JOIN_LIMIT, err: StringIO.new)

      run_pool(pool, ready_worker(dir)) do |thread|
        wait_until { ready_pids(dir).size == 2 }
        pool.stop
        assert_equal 0, thread.value
      end

      ready_pids(dir).each { |pid| assert_worker_gone(pid) }
    end
  end

  def test_a_worker_that_exits_alone_is_replaced
    err = StringIO.new
    pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: err)

    run_pool(pool, -> { exit!(3) }) do |thread|
      wait_until { err.string.include?(RESTART_MESSAGE) }
      pool.stop
      thread.join(JOIN_LIMIT)
    end

    assert_match(/\A\[boto\] worker \d+ exited \(pid \d+ exit 3\), starting another in 0\.5s\n/, err.string)
  end

  def test_quick_exits_restart_after_a_doubling_delay
    err = StringIO.new
    pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: err, first_restart_delay: 0.01,
                                             max_quick_exits: 4)

    run_pool(pool, -> { exit!(3) }) { |thread| thread.join(JOIN_LIMIT) }

    delays = err.string.scan(/starting another in ([\d.]+)s/).flatten.map(&:to_f)
    assert_equal [0.01, 0.02, 0.04], delays
  end

  # Each read of this clock is 20 s later, so every worker looks like it served for a while before exiting.
  def test_a_worker_that_lived_for_a_while_is_replaced_at_once_and_never_gives_up
    err = StringIO.new
    ticks = 0
    clock = -> { ticks += 20 }
    pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: err, clock: clock, max_quick_exits: 2)

    run_pool(pool, -> { exit!(3) }) do |thread|
      wait_until { err.string.scan(RESTART_MESSAGE).size >= 4 }
      pool.stop
      thread.join(JOIN_LIMIT)
    end

    refute_includes err.string, "stopping"
    assert_equal ["0"], err.string.scan(/starting another in (\d+)s/).flatten.uniq
  end

  # A worker that dies on boot would otherwise be forked again forever.
  def test_the_pool_gives_up_after_too_many_quick_exits
    err = StringIO.new
    pool = Boto::CLI::Server::WorkerPool.new(count: 2, timeout: JOIN_LIMIT, err: err, first_restart_delay: 0.01,
                                             max_quick_exits: 3)

    run_pool(pool, -> { exit!(3) }) do |thread|
      assert_equal 1, thread.value
    end

    assert_includes err.string, "3 workers exited within 10s of starting; stopping"
  end

  def test_a_worker_that_ignores_term_is_killed_after_the_timeout
    Dir.mktmpdir do |dir|
      pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: 0.3, err: StringIO.new)
      stubborn = lambda do
        trap("TERM", "IGNORE")
        File.write(File.join(dir, "#{READY_PREFIX}#{Process.pid}"), "")
        sleep
      end

      run_pool(pool, stubborn) do |thread|
        wait_until { ready_pids(dir).size == 1 }
        pool.stop
        assert_equal 1, thread.value
      end

      ready_pids(dir).each { |pid| assert_worker_gone(pid) }
    end
  end

  private

  # Each worker announces its pid with a file, after it traps TERM, so a stop never reaches it too early.
  def ready_worker(dir)
    lambda do
      trap("TERM") { exit!(0) }
      File.write(File.join(dir, "#{READY_PREFIX}#{Process.pid}"), "")
      sleep
    end
  end

  def ready_pids(dir)
    Dir.children(dir).grep(/\A#{READY_PREFIX}/o).map { |name| name.delete_prefix(READY_PREFIX).to_i }
  end

  # The pool runs in a thread so the test can stop it; the pool is always stopped and joined, even when a
  # test fails, so no worker outlives the test.
  def run_pool(pool, worker)
    thread = Thread.new { pool.run(&worker) }
    yield thread
  ensure
    pool.stop if thread&.alive?
    thread&.join(JOIN_LIMIT)
  end

  def wait_until
    WAIT_POLLS.times do
      return if yield

      sleep POLL
    end
    flunk "the condition was not reached in time"
  end

  def assert_worker_gone(pid)
    assert_raises(Errno::ESRCH) { Process.kill(0, pid) }
  end
end
