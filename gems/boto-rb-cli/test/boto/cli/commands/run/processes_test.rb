# frozen_string_literal: true

require "test_helper"
require "support/inline_worker_pool"
require "support/run_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::RunProcessesTest < Minitest::Test
  include RunCommandHelpers

  def test_invalid_processes_raises_even_with_reload
    error = assert_raises(Boto::CLI::Error) { run_command(%w[--processes 0]) }
    assert_equal %(invalid processes "0" (a positive integer or auto)), error.message
  end

  def test_processes_option_is_accepted_without_reload
    pools = []
    factory = InlineWorkerPool.factory(pools)

    assert_equal 0, run_command(%w[--no-reload --processes 2], worker_pool_factory: factory)
    assert_equal 0, run_command(%w[--no-reload --processes auto], worker_pool_factory: factory)
  end

  def test_one_process_serves_without_a_worker_pool
    pool_factory = ->(**) { flunk "one process must not use a worker pool" }

    assert_equal 0, run_command(%w[--no-reload --processes 1], worker_pool_factory: pool_factory)
    refute @server.bound
  end

  def test_several_processes_bind_then_stop_the_apps_and_start_them_in_the_worker
    LifecycleRecorder::EVENTS.clear
    pools = []
    out = StringIO.new
    Dir.mktmpdir do |root|
      dir = self.class.create_solution(root, [["webapi", LIFECYCLE]])
      declare_lifecycle_recorder(dir)

      status = run_command(%w[--no-reload --processes 2 --shutdown-timeout 3 --drain-delay 1], cwd: dir, out: out,
                                                                                               worker_pool_factory: InlineWorkerPool.factory(pools))
      assert_equal 0, status
    end

    assert @server.bound
    assert_includes out.string, "2 processes\n"
    assert_equal 1, pools.size
    assert_equal 2, pools.first.count
    assert_in_delta(9.0, pools.first.timeout)
    assert_equal %i[start stop start stop], LifecycleRecorder::EVENTS
  end
end
