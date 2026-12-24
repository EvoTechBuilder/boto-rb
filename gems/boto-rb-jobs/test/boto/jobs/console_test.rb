# frozen_string_literal: true

require "test_helper"
require "delegate"
require "fileutils"
require "json"
require "tmpdir"
require_relative "../../support/job_databases"
require_relative "../../support/runner_harness"
require_relative "../../support/console_jobs"

module Boto
  module Jobs
    # The console on a job database. Each test starts from empty tables. The heartbeat runs in a thread, so the tests
    # use a SQLite file (or PostgreSQL), never memory.
    module ConsoleTests
      DAY = "2026-12-24"
      MS = 0.01

      # Counts the heartbeats the run sends: they are the sign of life that keeps the job from being recovered.
      class CountingQueue < SimpleDelegator
        attr_reader :beats

        def initialize(queue)
          super
          @beats = 0
        end

        def heartbeat(records)
          @beats += 1
          __getobj__.heartbeat(records)
        end
      end

      def setup
        ConsoleTestJobs.reset
        @pool = JobDatabases.open(database_url)
        @queue = Queue.new(@pool)
        @registry = Registry.new(ConsoleTestJobs)
        @console = Console.new(pool: @pool, queue: @queue, registry: @registry)
      end

      def teardown
        @pool&.disconnect
      end

      def test_jobs_lists_the_newest_first_up_to_the_limit
        ids = Array.new(3) { enqueue }

        assert_equal ids.last(2).reverse, @console.jobs(limit: 2).map(&:id)
      end

      def test_jobs_filters_by_status_and_by_job_name
        quick = enqueue
        failed = enqueue("Failing")
        fail_job(failed)

        assert_equal [failed], @console.jobs(status: "failed").map(&:id)
        assert_equal [quick], @console.jobs(job: "quick").map(&:id)
      end

      def test_jobs_refuses_a_status_that_does_not_exist
        error = assert_raises(Console::Refused) { @console.jobs(status: "zombie") }

        assert_equal "unknown status \"zombie\"; statuses: #{Console::STATUSES.join(', ')}", error.message
      end

      def test_detail_shows_the_error_and_only_the_names_of_the_params
        id = enqueue("Quick", params: { "count" => 5, "note" => "hunter2" })
        fail_job(id)

        detail = @console.detail(id)
        assert_equal ["ConsoleTestJobs::Boom"], [detail.error.class_name]
        assert_equal %w[count note], detail.param_names
        refute_includes detail.inspect, "hunter2"
      end

      def test_detail_of_an_unknown_id_is_refused
        error = assert_raises(Console::Refused) { @console.detail(999) }

        assert_equal "no job with id 999", error.message
      end

      def test_requeue_moves_only_a_failed_job_back_with_its_attempts_counted_again
        id = enqueue
        assert_equal "job #{id} is queued, not failed", assert_raises(Console::Refused) { @console.requeue(id) }.message

        fail_job(id)
        assert_equal :retried, @console.requeue(id)
        assert_equal ["queued", 0, nil], [row(id)["status"], row(id)["attempts"], row(id)["error_class"]]
      end

      def test_run_completes_the_job_with_its_params_coerced
        seen = []
        ConsoleTestJobs.hook = ->(_name, params) { seen << params }

        result = @console.run("quick", params: { "count" => "3", "tags" => "a,b" })

        assert_equal [:completed, [[3, %w[a b]]]], [result.status, seen.map { [it[:count], it[:tags]] }]
        assert_equal "completed", row(result.record.id)["status"]
      end

      def test_run_refuses_an_invalid_or_unknown_param_without_its_value
        error = assert_raises(Console::Refused) { @console.run("quick", params: { "count" => "zz9" }) }
        refute_includes error.message, "zz9"
        assert_raises(Console::Refused) { @console.run("quick", params: { "ghost" => "1" }) }
      end

      def test_run_refuses_an_unknown_job_and_lists_the_jobs
        error = assert_raises(Console::Refused) { @console.run("nope") }

        assert_match(/\Aunknown job "nope"; jobs: .*quick/, error.message)
      end

      def test_run_again_is_refused_for_a_job_without_steps
        assert_raises(Console::Refused) { @console.run("quick", again: true) }
      end

      def test_run_reports_a_failure_with_its_error
        result = @console.run("failing")

        assert_equal [:failed, "ConsoleTestJobs::Boom"], [result.status, result.error.error_class]
      end

      def test_a_job_started_by_run_is_not_taken_by_another_claim
        @queue.enqueue_running(job: "ConsoleTestJobs::Quick", params: "{}", queue: "default", again: false)

        assert_empty @queue.claim(queue: "default", limit: 10, jobs: ["ConsoleTestJobs::Quick"])
      end

      def test_the_run_sends_heartbeats_while_the_job_works
        ConsoleTestJobs.hook = ->(_name, _params) { 30.times { sleep(MS) } }
        counting = CountingQueue.new(@queue)
        record = @queue.enqueue_running(job: "ConsoleTestJobs::Quick", params: "{}", queue: "default", again: false)

        ManualRun.new(pool: @pool, queue: counting, registry: @registry, heartbeat_every: MS).call(record)

        assert_operator counting.beats, :>=, 2
      end

      def test_an_interrupt_stops_a_job_and_returns_it_to_the_queue
        started = false
        ConsoleTestJobs.hook = lambda { |_name, _params|
          started = true
          50.times { sleep(MS) }
        }
        calls = 0
        interrupt = -> { (calls += 1) > 1 ? :int : nil }

        result = @console.run("quick", interrupt:)

        assert_equal [true, :released, :int], [started, result.status, result.signal]
        assert_equal ["queued", 0], [row(result.record.id)["status"], row(result.record.id)["attempts"]]
      end

      def test_an_interrupt_ends_a_batch_before_its_next_step_and_returns_it
        result = @console.run("batched", params: { "day" => DAY }, interrupt: -> { :term })

        assert_equal [:released, :term, "queued"], [result.status, result.signal, row(result.record.id)["status"]]
      end

      def test_a_batch_runs_once_then_refuses_a_repeat_unless_again
        params = { "day" => DAY }
        assert_equal :completed, @console.run("batched", params:).status
        assert_equal :already_completed, @console.run("batched", params:).status
        assert_equal :completed, @console.run("batched", params:, again: true).status
      end

      def test_prune_deletes_completed_instances_with_their_steps_and_keeps_the_rest
        @console.run("batched", params: { "day" => DAY })
        @pool.execute("UPDATE boto_job_instances SET finished_at = 0 WHERE status = 'completed'")
        JobDatabases.insert(@pool, :boto_job_instances, job: "x", params_digest: "d", params: "{}", run: 1,
                                                        status: "running", created_at: 0)

        assert_equal 1, @console.prune(older_than: 86_400)
        assert_equal [0, 1], [count("boto_job_steps"), count("boto_job_instances")]
      end

      def test_prune_keeps_a_recent_completed_instance
        @console.run("batched", params: { "day" => DAY })

        assert_equal 0, @console.prune(older_than: 86_400)
      end

      private

      def enqueue(job = "Quick", params: {})
        @queue.enqueue(job: "ConsoleTestJobs::#{job}", params: JSON.generate(params), queue: "default")
      end

      # Claims the job and fails it, as a worker would.
      def fail_job(id)
        job = row(id)["job"]
        record = @queue.claim(queue: "default", limit: 10, jobs: [job]).find { it.id == id }
        @queue.fail(record, error: ErrorInfo.new(error_class: "ConsoleTestJobs::Boom", code: nil, location: "x.rb:1"))
      end

      def row(id)
        columns, rows = @pool.select_with_columns("SELECT * FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}",
                                                  [id])
        columns.map(&:to_s).zip(rows.first).to_h
      end

      def count(table) = @pool.select_column("SELECT COUNT(*) FROM #{table}").first
    end

    class ConsoleSqliteTest < Minitest::Test
      include ConsoleTests
      include RunnerHarness::SqliteFile
    end

    class ConsolePostgresTest < Minitest::Test
      include ConsoleTests

      def database_url = postgres_url_or_skip
    end
  end
end
