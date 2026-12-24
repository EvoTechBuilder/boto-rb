# frozen_string_literal: true

require "fileutils"
require "stringio"
require "tmpdir"
require "async"
require_relative "job_databases"
require_relative "runner_jobs"

# A runner test: a job database, a queue on the database clock, and a Runner with a short poll. Every scenario runs
# under a deadline, so a bug shows up as a failure, not a hung suite. Include it in a class that defines database_url.
module RunnerHarness
  DEADLINE = 5
  POLL = 0.01
  STOP_TIMEOUT = 1

  def setup
    RunnerTestJobs.reset
    @pool = JobDatabases.open(database_url)
    @queue = Boto::Jobs::Queue.new(@pool)
    @output = StringIO.new
  end

  def teardown
    @pool&.disconnect
  end

  def build_runner(queue: @queue, queues: { default: 5 }, poll: POLL, **)
    Boto::Jobs::Runner.new(pool: @pool, queue:, registry: Boto::Jobs::Registry.new(RunnerTestJobs),
                           queues:, output: @output, poll:, **)
  end

  def enqueue(job = "Quick", queue: "default", **)
    @queue.enqueue(job: "RunnerTestJobs::#{job}", params: "{}", queue:, **)
  end

  def row(id)
    columns, rows = @pool.select_with_columns("SELECT * FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}",
                                              [id])
    columns.map(&:to_s).zip(rows.first).to_h
  end

  # Runs the block inside a reactor. The deadline cancels it, so a scenario that waits forever fails the test.
  def scenario(deadline: DEADLINE, &)
    Sync { |task| task.with_timeout(deadline) { yield task } }
  end

  # Runs the loop in a task while the block works, and stops it however the block ends.
  def running(runner)
    loop_task = Async::Task.current.async { runner.run }
    yield
  ensure
    runner.stop(timeout: STOP_TIMEOUT)
    loop_task.wait
  end

  # Polls the condition inside the reactor; the scenario deadline is the limit.
  def wait_for
    sleep(POLL) until yield
  end

  # A SQLite file, not memory: the loop, the heartbeat thread and the test each get a connection of their own.
  module SqliteFile
    def setup
      @dir = Dir.mktmpdir("boto-runner")
      super
    end

    def teardown
      super
      FileUtils.remove_entry(@dir)
    end

    def database_url = Boto::Database::SqliteUrl.from_path(File.join(@dir, "jobs.sqlite3"))
  end
end
