# frozen_string_literal: true

require "test_helper"
require "stringio"
require "fileutils"
require "tmpdir"
require_relative "../../support/jobs_project"

module Boto
  module Jobs
    # Shared by the SQLite and PostgreSQL classes: what the scheduler enqueues and leaves in the ledger, and what it
    # reports. Times are UTC of June 10th, 2026 unless a test says otherwise; the clock starts at 01:00.
    module SchedulerTests
      def setup
        super
        @dir = JobsProject.project_dir
        @namespace = JobsProject.create_namespace("SchedulerShop#{object_id}")
        Database::Connections.register(@namespace, @pool)
        @report = define_job("Report") { |time| { days: time.hour } }
        @plugin = JobsProject.attach(@namespace, plugin_with(queues: { default: 5 }))
        @clock = FixedClock.new(slot(1))
        @wall = slot(1)
        @output = StringIO.new
      end

      def teardown
        Database::Connections.unregister(@namespace)
        JobsProject.remove_namespace(@namespace.name)
        FileUtils.remove_entry(@dir)
        super
      end

      def test_a_new_schedule_does_not_fire_a_slot_already_past
        travel(slot(2, 30))
        sched = build_scheduler
        sched.start

        assert_equal 0, sched.tick
        assert_equal 0, count_jobs
      end

      def test_a_repeated_start_with_the_same_expression_keeps_the_missed_slot
        build_scheduler.start
        travel(slot(2, 30))
        sched = build_scheduler
        sched.start

        assert_equal 1, sched.tick
        assert_equal [slot(2)], scheduled_slots
      end

      def test_a_changed_expression_starts_the_row_from_now
        build_scheduler.start
        travel(slot(2, 30))
        changed = build_scheduler(schedules: { @report => daily("02:10") })
        changed.start

        assert_equal 0, changed.tick
        assert_equal ["10 2 * * *", slot(2, 30)], ledger_row
      end

      def test_a_due_slot_is_enqueued_with_its_scheduled_for_and_the_job_defaults
        sched = build_scheduler
        sched.start
        travel(at(2, 0, 5))

        assert_equal 1, sched.tick
        assert_equal [[@report.name, "default", 0, "queued", slot(2)]],
                     @pool.select("SELECT job, queue, priority, status, scheduled_for FROM boto_jobs")
        assert_equal slot(2), last_slot
      end

      def test_a_slot_is_enqueued_once_and_the_next_day_is_the_next_slot
        sched = build_scheduler
        sched.start
        travel(at(2, 0, 5))
        assert_equal 1, sched.tick
        travel(slot(2, 30))
        assert_equal 0, sched.tick
        travel(slot(2, day: 11))
        assert_equal 1, sched.tick

        assert_equal [slot(2), slot(2, day: 11)], scheduled_slots
      end

      def test_a_tick_with_nothing_due_queries_nothing
        sched = build_scheduler
        sched.start
        sched.tick
        travel(slot(1, 31))
        queries = []
        handle = @pool.instrument { |sql, _seconds| queries << sql }
        sched.tick
        @pool.unsubscribe(handle)

        assert_empty queries
      end

      def test_the_database_clock_decides_not_the_wall_clock
        sched = build_scheduler
        sched.start
        travel(at(1, 59, 50))
        @wall = slot(2, 10)
        assert_equal 0, sched.tick

        travel(slot(2))
        assert_equal 1, sched.tick
        assert_equal [slot(2)], scheduled_slots
      end

      def test_a_slot_up_to_59_minutes_late_is_enqueued
        assert_equal 1, start_and_tick(slot(2, 59))
        assert_equal [slot(2)], scheduled_slots
      end

      def test_a_slot_exactly_60_minutes_late_is_enqueued
        assert_equal 1, start_and_tick(slot(3))
        assert_equal [slot(2)], scheduled_slots
      end

      def test_a_slot_61_minutes_late_is_lost_and_only_the_ledger_moves
        assert_equal 0, start_and_tick(slot(3, 1))

        assert_equal 0, count_jobs
        assert_equal slot(2), last_slot
        assert_match(/schedule lost: slot #{slot(2)} /, @output.string)
      end

      def test_several_lost_slots_become_one_run_of_the_last
        every_quarter = { @report => cron("*/15 * * * *") }
        travel(slot(0))
        build_scheduler(schedules: every_quarter).start
        travel(slot(1, 50))

        assert_equal 1, build_scheduler(schedules: every_quarter).tick
        assert_equal [slot(1, 45)], scheduled_slots
      end

      def test_two_schedulers_on_one_database_create_one_job
        first = build_scheduler
        second = build_scheduler
        first.start
        second.start
        travel(at(2, 0, 5))

        assert_equal 1, first.tick + second.tick
        assert_equal 1, count_jobs
      end

      def test_an_old_and_a_new_version_keep_the_slot_of_the_new_one
        old = build_scheduler(schedules: { @report => daily("02:00") })
        new = build_scheduler(schedules: { @report => daily("03:00") })
        old.start
        travel(slot(1, 30))
        new.start
        travel(at(2, 5))
        assert_equal 1, old.tick
        travel(at(3, 5))

        assert_equal 1, new.tick
        assert_equal [slot(2), slot(3)], scheduled_slots
      end

      def test_the_slot_in_a_spring_forward_gap_runs_at_the_first_valid_minute
        schedules = { @report => daily("02:30", "America/New_York") }
        travel(Time.utc(2026, 3, 8, 6).to_i)
        build_scheduler(schedules:).start
        travel(Time.utc(2026, 3, 8, 7, 0, 5).to_i)

        assert_equal 1, build_scheduler(schedules:).tick
        assert_equal [Time.utc(2026, 3, 8, 7).to_i], scheduled_slots
      end

      def test_the_params_come_from_the_slot_time_in_the_application_zone
        schedules = { @report => daily("02:00", "America/Sao_Paulo") }
        build_scheduler(schedules:).start
        travel(at(5, 0, 5))

        assert_equal 1, build_scheduler(schedules:).tick
        assert_equal ['{"days":2}'], @pool.select("SELECT params FROM boto_jobs").flatten
      end

      def test_a_failing_block_is_reported_without_its_message_and_the_others_go_on
        broken = define_job("Broken") { raise "secret-value-9" }
        schedules = { broken => daily, @report => daily }
        build_scheduler(schedules:).start
        travel(at(2, 0, 5))

        assert_equal 1, build_scheduler(schedules:).tick
        assert_includes @output.string, "Broken"
        assert_includes @output.string, "RuntimeError"
        assert_match(/scheduler_test\.rb:\d+/, @output.string)
        refute_includes @output.string, "secret-value-9"
      end

      def test_invalid_params_are_reported_without_their_value
        wrong = define_job("Wrong") { |_time| { days: "secret-value-9" } }
        schedules = { wrong => daily }
        build_scheduler(schedules:).start
        travel(at(2, 0, 5))

        assert_equal 0, build_scheduler(schedules:).tick
        assert_includes @output.string, "InvalidParams"
        refute_includes @output.string, "secret-value-9"
      end

      def test_a_failing_job_keeps_its_last_slot_and_is_not_retried_every_second
        broken = define_job("Broken") { raise "boom" }
        sched = build_scheduler(schedules: { broken => daily })
        sched.start
        travel(at(2, 0, 5))
        sched.tick
        travel(at(2, 0, 6))
        sched.tick

        assert_equal slot(1), last_slot(broken)
        assert_equal 1, @output.string.lines.size
      end

      def test_a_failed_enqueue_leaves_no_job_and_no_last_slot
        crashing = define_crashing_job
        schedules = { crashing => daily }
        build_scheduler(schedules:).start
        travel(at(2, 0, 5))

        assert_equal 0, build_scheduler(schedules:).tick
        assert_equal 0, count_jobs
        assert_equal slot(1), last_slot(crashing)
        refute_includes @output.string, "boom"
      end

      def test_a_database_error_goes_up_and_the_next_second_retries
        sched = build_scheduler
        sched.start
        rename_ledger("boto_job_schedules", "boto_job_schedules_away")
        travel(at(2, 0, 5))
        assert_raises(Boto::Orm::Error) { sched.tick }
        rename_ledger("boto_job_schedules_away", "boto_job_schedules")

        assert_equal 1, sched.tick
      end

      def test_a_block_with_a_broken_query_does_not_hold_back_the_other_jobs
        pool = @pool
        broken = define_job("BrokenQuery") { pool.select("SELECT 1 FROM missing_table") }
        sched = build_scheduler(schedules: { broken => daily, @report => daily })
        sched.start
        travel(at(2, 0, 5))

        assert_raises(Boto::Orm::Error) { sched.tick }
        assert_equal [[@report.name]], @pool.select("SELECT job FROM boto_jobs")
      end

      def test_two_processes_enqueue_one_job
        skip "needs fork" unless Process.respond_to?(:fork)

        with_shared_database do |url|
          pool = JobDatabases.open(url)
          build_scheduler(pool:).start
          travel(at(2, 0, 5))

          total, statuses = tick_in_processes(url, 2)

          assert statuses.all?(&:success?), "a process failed"
          assert_equal 1, total
          assert_equal 1, count_jobs(pool)
        ensure
          pool&.disconnect
        end
      end

      private

      # The scheduler under test, on the test's database and clocks.
      def build_scheduler(schedules: { @report => daily }, pool: @pool)
        Scheduler.new(pool:, schedules:, clock: @clock, wall: -> { @wall }, output: @output)
      end

      def start_and_tick(seconds)
        sched = build_scheduler
        sched.start
        travel(seconds)
        sched.tick
      end

      def travel(seconds)
        @clock.advance(seconds - @clock.seconds)
        @wall = seconds
      end

      def slot(hour, minute = 0, day: 10) = Time.utc(2026, 6, day, hour, minute).to_i

      def at(hour, minute = 0, second = 0, day: 10) = Time.utc(2026, 6, day, hour, minute, second).to_i

      def daily(at = "02:00", zone = "UTC") = Boto::Jobs::Schedule.build(zone: Boto::TimeZone.find(zone), at:)

      def cron(text) = Boto::Jobs::Schedule.build(zone: Boto::TimeZone.find("UTC"), cron: text)

      def define_job(name, &)
        klass = Class.new(Boto::Job) do
          include JobsProject::Performs

          param :days, Integer
        end
        klass.schedule(at: "02:00", &)
        @namespace.const_set(name.to_sym, klass)
      end

      # Its enqueue_now fails after the row is written: the transaction must take the row back.
      def define_crashing_job
        klass = Class.new(Boto::Job) do
          include JobsProject::Performs

          param :days, Integer

          def self.enqueue_now(*args, **options) = super.tap { raise "boom" }
        end
        klass.schedule(at: "02:00") { |time| { days: time.hour } }
        @namespace.const_set(:Crashing, klass)
      end

      def plugin_with(**) = Boto::Plugins::Jobs.new(env_name: "test", project_dir: @dir, **)

      def count_jobs(pool = @pool) = pool.select("SELECT COUNT(*) FROM boto_jobs").first.first

      def scheduled_slots = @pool.select("SELECT scheduled_for FROM boto_jobs ORDER BY id").flatten

      def last_slot(job = @report)
        @pool.select_column("SELECT last_slot FROM boto_job_schedules WHERE job = #{mark(1)}", [job.name]).first
      end

      def ledger_row(job = @report)
        @pool.select("SELECT expression, last_slot FROM boto_job_schedules WHERE job = #{mark(1)}", [job.name]).first
      end

      def mark(index) = @pool.dialect.placeholder(index)

      def rename_ledger(from, to) = @pool.execute("ALTER TABLE #{from} RENAME TO #{to}")

      # Each child opens its own pool and registration, as a worker process does, then starts and ticks once.
      def tick_in_processes(url, count)
        pids = []
        readers = Array.new(count) do
          reader, writer = IO.pipe
          pids << fork do
            reader.close
            exit!(run_child(url, writer) ? 0 : 1)
          end
          writer.close
          reader
        end
        [readers.sum { it.read.to_i }, pids.map { Process.wait2(it).last }]
      ensure
        reap(pids)
      end

      def run_child(url, writer)
        pool = Boto::Orm.connect(url)
        Database::Connections.unregister(@namespace)
        Database::Connections.register(@namespace, pool)
        @plugin.stop
        sched = build_scheduler(pool:)
        sched.start
        writer.write(sched.tick.to_s)
        true
      rescue StandardError => e
        warn e.full_message
        false
      ensure
        pool&.disconnect
        writer.close
      end

      def reap(pids)
        pids.each do |pid|
          Process.wait(pid)
        rescue Errno::ECHILD
          nil
        end
      end
    end

    class SchedulerSqliteTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include SchedulerTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL

      def with_shared_database(&)
        Dir.mktmpdir do |dir|
          yield Boto::Database::SqliteUrl.from_path(File.join(dir, "jobs.sqlite3"))
        end
      end
    end

    class SchedulerPostgresTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include SchedulerTests

      def database_url = postgres_url_or_skip

      def with_shared_database = yield(postgres_url_or_skip)
    end
  end
end
