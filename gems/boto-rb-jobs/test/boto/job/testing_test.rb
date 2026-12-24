# frozen_string_literal: true

require "test_helper"
require "async"
require "fileutils"
require_relative "../../support/jobs_project"

# The project of the testing tests: its jobs run through the helpers of Boto::Job::Testing. The hook records what
# the jobs did; each test sets it. Jobs are defined before the plugin attaches, so the registry sees them.
module JobsTestingShop
  class Boom < StandardError; end

  BOOM_MESSAGE = "payment declined for the order"

  class << self
    attr_accessor :hook

    def reset = @hook = ->(_name, _value) {}
  end
  reset

  class Report < Boto::Job
    queue :default
    param :days, Integer

    def perform(days:) = JobsTestingShop.hook.call(:report, days)
  end

  class Chain < Boto::Job
    queue :default
    param :days, Integer

    def perform(days:) = Report.perform_later(days:)
  end

  class Forever < Boto::Job
    queue :default

    def perform(**) = Forever.perform_later
  end

  class Failing < Boto::Job
    queue :default
    param :id, Integer

    def perform(**) = raise(Boom, BOOM_MESSAGE)
  end

  class Retried < Boto::Job
    queue :default
    param :id, Integer
    retry_on Boom, attempts: 3, wait: 60

    def perform(**) = raise(Boom, BOOM_MESSAGE)
  end

  class Discarded < Boto::Job
    queue :default
    param :id, Integer
    discard_on Boom

    def perform(**) = raise(Boom, BOOM_MESSAGE)
  end

  class Scheduled < Boto::Job
    queue :default
    param :day, Date
    schedule(at: "02:00") { |time| { day: time.to_date - 1 } }

    def perform(day:) = JobsTestingShop.hook.call(:scheduled, day)
  end

  class Letters < Boto::Job::ItemReader
    ITEMS = %w[a b c d e].freeze

    def open(checkpoint)
      @at = checkpoint ? checkpoint.fetch("at") : 0
    end

    def read
      item = ITEMS[@at]
      @at += 1 unless item.nil?
      item
    end

    def checkpoint = { "at" => @at }
  end

  class Upcase < Boto::Job::ItemProcessor
    def process(item) = item.upcase
  end

  class Written < Boto::Job::ItemWriter
    def write(items)
      JobsTestingShop.hook.call(:write, items.dup)
      nil
    end
  end

  class Upper < Boto::Job::Step
    chunk 2, concurrency: 4
    reader Letters
    processor Upcase
    writer Written
  end

  class Finish < Boto::Job::Tasklet
    def call = JobsTestingShop.hook.call(:finish, nil)
  end

  class Batched < Boto::Job
    queue :default
    param :day, String
    step Upper
    step Finish
  end

  class Ledger < Boto::Repository; end
end

# A second project, so enqueued_jobs without a class is checked across projects.
module JobsTestingMail
  class Notice < Boto::Job
    queue :default

    def perform(**) = nil
  end
end

module Boto
  class Job
    # Shared by the SQLite and PostgreSQL classes. Each test starts with empty job tables and an attached project.
    module TestingTests
      include Boto::Job::Testing

      REPORT = JobsTestingShop::Report
      CHAIN = JobsTestingShop::Chain
      FOREVER = JobsTestingShop::Forever
      FAILING = JobsTestingShop::Failing
      RETRIED = JobsTestingShop::Retried
      DISCARDED = JobsTestingShop::Discarded
      SCHEDULED = JobsTestingShop::Scheduled
      BATCHED = JobsTestingShop::Batched
      LEDGER = JobsTestingShop::Ledger
      NOON_UTC = [2026, 12, 25].freeze

      def setup
        @dir = JobsProject.project_dir
        @pool = JobDatabases.open(database_url)
        JobsTestingShop.reset
        attach_project(JobsTestingShop)
      end

      def teardown
        [JobsTestingShop, JobsTestingMail].each { Boto::Database::Connections.unregister(it) }
        @pool&.disconnect
        FileUtils.remove_entry(@dir) if @dir
      end

      def test_enqueued_jobs_lists_the_queued_jobs_in_run_order
        REPORT.set(priority: 1).perform_later(days: 1)
        REPORT.perform_later(days: 2)
        REPORT.set(wait: 3600).perform_later(days: 3)

        assert_equal [[2, 0], [3, 0], [1, 1]], enqueued_jobs.map { [it.params[:days], it.priority] }
      end

      def test_an_entry_has_the_typed_params_queue_run_time_and_again
        REPORT.perform_later(days: "4")

        entry = enqueued_jobs(REPORT).first
        assert_equal [REPORT, { days: 4 }, :default, false], [entry.job, entry.params, entry.queue, entry.again]
        assert_in_delta Time.now.to_i, entry.run_at.to_i, 5
      end

      def test_enqueued_jobs_filters_by_job_class
        REPORT.perform_later(days: 1)
        FAILING.perform_later(id: 2)

        assert_equal [REPORT], enqueued_jobs(REPORT).map(&:job)
        assert_equal [REPORT, FAILING], enqueued_jobs.map(&:job)
      end

      def test_enqueued_jobs_lists_the_jobs_of_every_project
        attach_project(JobsTestingMail)
        JobsTestingMail::Notice.perform_later
        REPORT.perform_later(days: 1)

        assert_equal [JobsTestingMail::Notice, REPORT], enqueued_jobs.map(&:job).sort_by(&:name)
      end

      def test_run_jobs_runs_the_ready_jobs_in_order_and_keeps_the_waiting_ones
        ran = record_hook
        REPORT.perform_later(days: 1)
        REPORT.perform_later(days: 2)
        REPORT.set(wait: 3600).perform_later(days: 3)

        assert_equal 2, run_jobs
        assert_equal [[:report, 1], [:report, 2]], ran
        assert_equal [3], enqueued_jobs.map { it.params[:days] }
      end

      def test_run_jobs_runs_the_jobs_a_job_enqueues
        ran = record_hook
        CHAIN.perform_later(days: 4)

        assert_equal 2, run_jobs
        assert_equal [[:report, 4]], ran
        assert_empty enqueued_jobs
      end

      def test_run_jobs_with_a_class_runs_only_that_job
        ran = record_hook
        CHAIN.perform_later(days: 4)
        REPORT.perform_later(days: 1)

        assert_equal 1, run_jobs(REPORT)
        assert_equal [[:report, 1]], ran
        assert_equal [CHAIN], enqueued_jobs.map(&:job)
      end

      def test_run_jobs_raises_the_original_error_of_a_failed_job
        FAILING.perform_later(id: 7)

        error = assert_raises(JobsTestingShop::Boom) { run_jobs }
        assert_equal JobsTestingShop::BOOM_MESSAGE, error.message
      end

      def test_retry_on_leaves_the_retry_queued_without_raising
        RETRIED.perform_later(id: 1)

        assert_equal 1, run_jobs
        assert_operator enqueued_jobs(RETRIED).first.run_at, :>, Time.now
      end

      def test_discard_on_drops_the_job_without_raising
        DISCARDED.perform_later(id: 1)

        assert_equal 1, run_jobs
        assert_empty enqueued_jobs
      end

      def test_a_job_that_enqueues_itself_forever_hits_the_run_limit
        FOREVER.perform_later

        error = assert_raises(Boto::Job::Testing::RunLimit) { run_jobs }
        assert_includes error.message, Boto::Job::Testing::MAX_RUNS.to_s
      end

      def test_a_test_starts_with_no_jobs_a
        assert_empty enqueued_jobs
        REPORT.perform_later(days: 1)
      end

      def test_a_test_starts_with_no_jobs_b
        assert_empty enqueued_jobs
        REPORT.perform_later(days: 1)
      end

      def test_jobs_enqueued_in_a_test_transaction_are_rolled_back
        LEDGER.test_transaction do
          REPORT.perform_later(days: 1)
          assert_equal 1, enqueued_jobs.size
        end

        assert_empty enqueued_jobs
        REPORT.perform_later(days: 2)
        assert_equal [2], enqueued_jobs.map { it.params[:days] }
      end

      def test_run_jobs_inside_a_test_transaction_runs_and_rolls_back
        ran = record_hook

        LEDGER.test_transaction do
          CHAIN.perform_later(days: 5)
          assert_equal 2, run_jobs
        end

        assert_equal [[:report, 5]], ran
        assert_empty enqueued_jobs
      end

      def test_a_batch_runs_its_steps_with_concurrency_inside_a_test_transaction
        ran = record_hook

        LEDGER.test_transaction do
          BATCHED.perform_later(day: "2026-12-24")
          assert_equal 1, run_jobs
        end

        assert_equal batch_writes, ran
      end

      def test_a_batch_runs_with_concurrency_inside_a_reactor
        ran = record_hook

        Sync do
          BATCHED.perform_later(day: "2026-12-24")
          assert_equal 1, run_jobs
        end

        assert_equal batch_writes, ran
      end

      def test_run_jobs_works_inside_a_reactor
        ran = record_hook

        Sync do
          CHAIN.perform_later(days: 6)
          assert_equal 2, run_jobs
        end

        assert_equal [[:report, 6]], ran
      end

      def test_before_setup_creates_the_tables_on_a_fresh_database
        JobDatabases.reset(@pool)

        before_setup
        REPORT.perform_later(days: 1)

        assert_equal 1, enqueued_jobs.size
      end

      def test_travel_schedule_enqueues_the_run_at_its_time
        id = travel_schedule(SCHEDULED, to: Time.utc(*NOON_UTC, 2, 0))

        assert_kind_of Integer, id
        assert_equal [{ day: Date.new(2026, 12, 24) }], enqueued_jobs(SCHEDULED).map(&:params)
      end

      def test_travel_schedule_raises_at_a_time_the_job_does_not_run_with_the_next_one
        error = assert_raises(Boto::Job::Testing::ScheduleError) do
          travel_schedule(SCHEDULED, to: Time.utc(*NOON_UTC, 3, 0))
        end

        assert_includes error.message, "2026-12-26"
        assert_empty enqueued_jobs
      end

      def test_travel_schedule_to_the_same_time_again_enqueues_nothing
        travel_schedule(SCHEDULED, to: Time.utc(*NOON_UTC, 2, 0))

        assert_nil travel_schedule(SCHEDULED, to: Time.utc(*NOON_UTC, 2, 0))
        assert_equal 1, enqueued_jobs(SCHEDULED).size
      end

      def test_travel_schedule_refuses_a_job_without_a_schedule
        error = assert_raises(Boto::Job::Testing::ScheduleError) { travel_schedule(REPORT, to: Time.utc(*NOON_UTC)) }

        assert_includes error.message, "has no schedule"
      end

      def test_travel_schedule_uses_the_application_time_zone
        with_application_zone("America/Sao_Paulo") do
          attach_project(JobsTestingShop)

          travel_schedule(SCHEDULED, to: Time.utc(*NOON_UTC, 5, 0))
          assert_raises(Boto::Job::Testing::ScheduleError) { travel_schedule(SCHEDULED, to: Time.utc(*NOON_UTC, 2, 0)) }
        end

        assert_equal [{ day: Date.new(2026, 12, 24) }], enqueued_jobs(SCHEDULED).map(&:params)
      end

      def test_a_project_booted_outside_the_test_environment_keeps_its_jobs
        REPORT.perform_later(days: 1)
        attach_project(JobsTestingShop, env_name: "development")

        error = assert_raises(Boto::Jobs::Error) { before_setup }
        assert_includes error.message, "JobsTestingShop was booted in development"
        assert_equal 1, enqueued_jobs(REPORT).size
      end

      private

      # Records what the jobs do, in order, as [name, value] pairs.
      def record_hook
        ran = []
        JobsTestingShop.hook = ->(name, value) { ran << [name, value] }
        ran
      end

      def batch_writes
        [[:write, %w[A B]], [:write, %w[C D]], [:write, %w[E]], [:finish, nil]]
      end

      def attach_project(namespace, env_name: "test")
        Boto::Database::Connections.register(namespace, @pool)
        JobsProject.attach(namespace, Boto::Plugins::Jobs.new(env_name:, project_dir: @dir))
      end

      def with_application_zone(name)
        previous = Boto::TimeZone.application
        Boto::TimeZone.application = Boto::TimeZone.find(name)
        yield
      ensure
        Boto::TimeZone.application = previous
      end
    end

    class TestingSqliteTest < Minitest::Test
      include TestingTests

      def database_url = Boto::Database::SqliteUrl.from_path(File.join(@dir, "jobs.sqlite3"))
    end

    class TestingPostgresTest < Minitest::Test
      include TestingTests

      def database_url = postgres_url_or_skip
    end
  end
end
