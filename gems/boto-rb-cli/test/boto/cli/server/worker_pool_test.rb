# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"

class Boto::CLI::WorkerPoolTest < Minitest::Test
  POLL = 0.01
  WAIT_POLLS = 500
  JOIN_LIMIT = 10
  READY_PREFIX = "ready-"
  JOBS_PREFIX = "jobs-"
  RESTART_MESSAGE = "starting another"
  JOBS_RESTART = "[boto] jobs process"
  JOBS_QUICK_EXITS = 11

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

  def test_web_and_jobs_processes_run_their_own_blocks_and_stop_together
    Dir.mktmpdir do |dir|
      pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: StringIO.new)

      jobs = ready_worker(dir, prefix: JOBS_PREFIX)
      run_pool(pool, ready_worker(dir), background: jobs, background_count: 1) do |thread|
        wait_until { ready_pids(dir).size == 1 && ready_pids(dir, JOBS_PREFIX).size == 1 }
        pool.stop
        assert_equal 0, thread.value
      end

      (ready_pids(dir) + ready_pids(dir, JOBS_PREFIX)).each { |pid| assert_worker_gone(pid) }
    end
  end

  def test_background_count_needs_a_background_callable
    pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: StringIO.new)

    assert_raises(ArgumentError) { pool.run(background_count: 1) { nil } }
  end

  # Eleven quick exits of a jobs process would stop a pool that counted them with the web workers.
  def test_quick_exits_of_a_jobs_process_never_stop_the_pool
    Dir.mktmpdir do |dir|
      err = StringIO.new
      pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: err, first_restart_delay: 0.001,
                                               max_restart_delay: 0.002)

      run_pool(pool, ready_worker(dir), background: -> { exit!(3) }, background_count: 1) do |thread|
        wait_until { err.string.scan(JOBS_RESTART).size >= JOBS_QUICK_EXITS }
        pool.stop
        assert_equal 0, thread.value
      end

      refute_match(/\[boto\] worker /, err.string)
      refute_includes err.string, "stopping"
    end
  end

  def test_the_jobs_restart_delay_doubles_up_to_the_ceiling
    err = StringIO.new
    pool = Boto::CLI::Server::WorkerPool.new(count: 0, timeout: JOIN_LIMIT, err: err, first_restart_delay: 0.01,
                                             max_restart_delay: 0.03)

    run_pool(pool, nil, background: -> { exit!(3) }, background_count: 1) do |thread|
      wait_until { err.string.scan(JOBS_RESTART).size >= 4 }
      pool.stop
      thread.join(JOIN_LIMIT)
    end

    delays = err.string.scan(/starting another in ([\d.]+)s/).flatten.map(&:to_f)
    assert_equal [0.01, 0.02, 0.03, 0.03], delays.first(4)
  end

  # Each read of this clock is 20 s later, so the jobs process looks like it served for a while before exiting.
  def test_a_jobs_process_that_lived_for_a_while_restarts_at_once
    err = StringIO.new
    ticks = 0
    clock = -> { ticks += 20 }
    pool = Boto::CLI::Server::WorkerPool.new(count: 0, timeout: JOIN_LIMIT, err: err, clock: clock)

    run_pool(pool, nil, background: -> { exit!(3) }, background_count: 1) do |thread|
      wait_until { err.string.scan(JOBS_RESTART).size >= 3 }
      pool.stop
      thread.join(JOIN_LIMIT)
    end

    refute_includes err.string, "stopping"
    assert_equal ["0"], err.string.scan(/starting another in (\d+)s/).flatten.uniq
  end

  def test_a_jobs_process_that_exits_0_alone_is_replaced
    err = StringIO.new
    pool = Boto::CLI::Server::WorkerPool.new(count: 0, timeout: JOIN_LIMIT, err: err)

    run_pool(pool, nil, background: -> { exit!(0) }, background_count: 1) do |thread|
      wait_until { err.string.include?(JOBS_RESTART) }
      pool.stop
      thread.join(JOIN_LIMIT)
    end

    assert_match(/\A\[boto\] jobs process \d+ exited \(pid \d+ exit 0\), starting another in 0\.5s\n/, err.string)
  end

  # Web quick exits keep their own count: three of them give up, and the jobs process is stopped with them.
  def test_giving_up_on_the_web_workers_also_stops_the_jobs_processes
    Dir.mktmpdir do |dir|
      err = StringIO.new
      pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: err, first_restart_delay: 0.01,
                                               max_quick_exits: 3)
      web = lambda do
        sleep POLL until ready_pids(dir, JOBS_PREFIX).any?
        exit!(3)
      end

      run_pool(pool, web, background: ready_worker(dir, prefix: JOBS_PREFIX), background_count: 1) do |thread|
        assert_equal 1, thread.value
      end

      assert_includes err.string, "3 workers exited within 10s of starting; stopping"
      ready_pids(dir, JOBS_PREFIX).each { |pid| assert_worker_gone(pid) }
    end
  end

  def test_a_jobs_process_that_ignores_term_is_killed_and_the_pool_exits_cleanly
    Dir.mktmpdir do |dir|
      pool = Boto::CLI::Server::WorkerPool.new(count: 0, timeout: 0.3, err: StringIO.new)
      stubborn = lambda do
        trap("TERM", "IGNORE")
        File.write(File.join(dir, "#{JOBS_PREFIX}#{Process.pid}"), "")
        sleep
      end

      run_pool(pool, nil, background: stubborn, background_count: 1) do |thread|
        wait_until { ready_pids(dir, JOBS_PREFIX).size == 1 }
        pool.stop
        assert_equal 0, thread.value
      end

      ready_pids(dir, JOBS_PREFIX).each { |pid| assert_worker_gone(pid) }
    end
  end

  # The job goes back to the queue on its own, so a jobs process that fails on stop does not fail the pool.
  def test_a_jobs_process_that_fails_on_stop_does_not_make_the_pool_fail
    Dir.mktmpdir do |dir|
      pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: StringIO.new)

      run_pool(pool, ready_worker(dir), background: ready_worker(dir, prefix: JOBS_PREFIX, status: 3),
                                        background_count: 1) do |thread|
        wait_until { ready_pids(dir, JOBS_PREFIX).size == 1 }
        pool.stop
        assert_equal 0, thread.value
      end
    end
  end

  private

  # Each worker announces its pid with a file, after it traps TERM, so a stop never reaches it too early.
  def ready_worker(dir, prefix: READY_PREFIX, status: 0)
    lambda do
      trap("TERM") { exit!(status) }
      File.write(File.join(dir, "#{prefix}#{Process.pid}"), "")
      sleep
    end
  end

  def ready_pids(dir, prefix = READY_PREFIX)
    Dir.children(dir).select { |name| name.start_with?(prefix) }.map { |name| name.delete_prefix(prefix).to_i }
  end

  # The pool runs in a thread so the test can stop it; the pool is always stopped and joined, even when a
  # test fails, so no worker outlives the test.
  def run_pool(pool, worker, **)
    thread = Thread.new { pool.run(**, &worker) }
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
