# frozen_string_literal: true

require "test_helper"
require "delegate"
require_relative "../../../support/runner_harness"

# prepare runs once in the parent before the fork. Two replicas may apply the schema to an empty database together.
module RunnerPrepareTests
  class OutageError < StandardError; end

  # Fails the first execute, as a racing migrator does, and passes everything else through.
  class FlakyPool < SimpleDelegator
    def initialize(pool)
      super
      @failed = false
    end

    def execute(...)
      unless @failed
        @failed = true
        raise OutageError
      end

      __getobj__.execute(...)
    end
  end

  def test_prepare_applies_the_schema_to_an_empty_database
    JobDatabases.reset(@pool)
    build_runner.prepare

    assert_includes @pool.schema.tables, :boto_jobs
  end

  def test_a_failed_apply_is_retried_after_a_wait
    JobDatabases.reset(@pool)
    pauses = []
    runner = Boto::Jobs::Runner.new(pool: FlakyPool.new(@pool), queue: @queue, registry: registry,
                                    queues: { default: 1 }, output: @output)

    runner.prepare(pause: ->(seconds) { pauses << seconds })

    assert_equal [Boto::Jobs::Runner::PREPARE_WAIT], pauses
    assert_includes @pool.schema.tables, :boto_jobs
  end

  def test_two_processes_prepare_an_empty_database_together
    skip "needs fork" unless Process.respond_to?(:fork)

    JobDatabases.reset(@pool)
    url = database_url
    @pool.disconnect
    statuses = fork_replicas(url)

    assert statuses.all?(&:success?), "a replica failed to prepare"
    assert_equal migration_files, applied_count(url)
  end

  private

  def registry = Boto::Jobs::Registry.new(RunnerTestJobs)

  def prepare_in_child(url)
    pool = Boto::Orm.connect(url)
    runner = Boto::Jobs::Runner.new(pool:, queue: Boto::Jobs::Queue.new(pool), registry:,
                                    queues: { default: 1 }, output: StringIO.new)
    runner.prepare
    0
  rescue StandardError
    1
  end

  # Two children prepare at once. Every child is collected in the ensure, even when a fork or a wait fails.
  def fork_replicas(url)
    pids = []
    2.times { pids << fork { exit!(prepare_in_child(url)) } }
    pids.map { Process.wait2(it).last }
  ensure
    pids&.each { reap(it) }
  end

  def reap(pid)
    Process.wait(pid)
  rescue Errno::ECHILD
    nil
  end

  def migration_files = Dir.glob(File.join(Boto::Jobs::Schema::MIGRATIONS_DIR, "*.rb")).size

  def applied_count(url)
    pool = Boto::Orm.connect(url)
    pool.select_column("SELECT COUNT(*) FROM #{Boto::Jobs::Schema::CONTROL_TABLE}").first
  ensure
    pool&.disconnect
  end
end

class RunnerPrepareSqliteTest < Minitest::Test
  include RunnerHarness
  include SqliteFile
  include RunnerPrepareTests
end

class RunnerPreparePostgresTest < Minitest::Test
  include RunnerHarness
  include RunnerPrepareTests

  def database_url = postgres_url_or_skip
end
