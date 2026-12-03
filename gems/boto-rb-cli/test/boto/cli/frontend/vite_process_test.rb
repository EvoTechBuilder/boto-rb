# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"

class Boto::CLI::ViteProcessTest < Minitest::Test
  PID = 4242
  PORT = 3000
  HOST = "127.0.0.1"
  ENV_VARS = { "BOTO_BASE_PATH" => "/painel" }.freeze
  TERM = "TERM"
  KILL = "KILL"
  STOP_TIMEOUT = 5
  NPM_COMMAND = ["npm", "run", "dev", "--", "--port", "3000", "--strictPort", "--host", "127.0.0.1"].freeze

  # Stands in for Process: records the signals and answers wait2 from a script.
  class FakeProcess
    attr_reader :signals

    def initialize(exits_on_term: true, gone: false)
      @signals = []
      @exits_on_term = exits_on_term
      @gone = gone
    end

    def kill(name, pid)
      raise Errno::ESRCH if @gone

      @signals << [name, pid]
    end

    def wait2(pid, flags = 0)
      raise Errno::ECHILD if @gone
      return [pid, :exited] if flags.zero? || exited?

      nil
    end

    private

    def exited?
      @signals.any? { |name, _| name == KILL } || (@exits_on_term && @signals.any? { |name, _| name == TERM })
    end
  end

  # Stands in for the clock and the pause: time only moves when the code waits.
  class FakeClock
    attr_reader :now

    def initialize = @now = 0.0

    def tick(seconds) = @now += seconds
  end

  def test_start_spawns_npm_dev_in_the_project_folder_and_its_own_group
    with_project do |dir|
      calls = []
      vite = build(dir, env: ENV_VARS, spawner: recorder(calls))

      assert_equal PID, vite.start
      assert_equal [[ENV_VARS, NPM_COMMAND, { pgroup: true, chdir: dir }]], calls
    end
  end

  def test_stop_sends_term_to_the_process_group_and_stops_there
    with_project do |dir|
      process = FakeProcess.new
      vite = started(dir, process: process)

      vite.stop
      vite.stop

      assert_equal [[TERM, -PID]], process.signals
    end
  end

  def test_stop_sends_kill_to_the_group_after_the_timeout
    with_project do |dir|
      process = FakeProcess.new(exits_on_term: false)
      clock = FakeClock.new
      vite = started(dir, process: process, clock: clock)

      vite.stop

      assert_equal [[TERM, -PID], [KILL, -PID]], process.signals
      assert_operator clock.now, :>=, STOP_TIMEOUT
    end
  end

  def test_stop_tolerates_a_group_that_is_already_gone
    with_project do |dir|
      process = FakeProcess.new(gone: true)
      vite = started(dir, process: process)

      vite.stop

      assert_empty process.signals
    end
  end

  def test_stop_without_start_does_nothing
    with_project do |dir|
      process = FakeProcess.new
      vite = build(dir, process: process)

      vite.stop

      assert_empty process.signals
    end
  end

  def test_start_without_node_modules_asks_for_npm_install
    with_project(modules: false) do |dir|
      calls = []
      vite = build(dir, spawner: recorder(calls))

      error = assert_raises(Boto::CLI::Error) { vite.start }

      assert_includes error.message, "run `npm install`"
      assert_empty calls
    end
  end

  def test_start_without_npm_in_path_says_so
    with_project do |dir|
      calls = []
      vite = build(dir, path: File.join(dir, "empty-bin"), spawner: recorder(calls))

      error = assert_raises(Boto::CLI::Error) { vite.start }

      assert_includes error.message, "npm was not found in PATH"
      assert_empty calls
    end
  end

  private

  def with_project(modules: true)
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "node_modules")) if modules
      Dir.mkdir(File.join(dir, "bin"))
      File.write(File.join(dir, "bin", "npm"), "")
      File.chmod(0o755, File.join(dir, "bin", "npm"))
      yield dir
    end
  end

  def build(dir, path: nil, env: {}, spawner: recorder([]), process: FakeProcess.new,
            clock: FakeClock.new)
    Boto::CLI::Frontend::ViteProcess.new(
      dir: dir, port: PORT, host: HOST, env: env, spawner: spawner,
      path: path || File.join(dir, "bin"), process: process,
      clock: -> { clock.now }, pause: clock.method(:tick), stop_timeout: STOP_TIMEOUT
    )
  end

  def started(dir, **options)
    build(dir, **options).tap(&:start)
  end

  def recorder(calls)
    lambda do |env, *argv, **options|
      calls << [env, argv, options]
      PID
    end
  end
end
