# frozen_string_literal: true

require "test_helper"
require "English"
require "json"
require_relative "../support/jobs_solution"

module Boto
  module Jobs
    # `boto deploy` with real processes: a supervisor, two web workers and one jobs process.
    module DeployTests
      ALL_ITEMS = (1..100).to_a

      def setup
        @solution = JobsSolution.new(database_url: database_url)
        @solution.start
      end

      def teardown
        @solution&.close
      end

      def test_a_job_enqueued_by_a_request_runs_in_the_jobs_process
        reply = @solution.enqueue("note")
        name, pid = @solution.wait_until("the job to run") { @solution.effects.first }

        assert_equal "note", name
        refute_equal reply["pid"], pid
        @solution.wait_until("the job to complete") { @solution.job(reply["id"]).first == "completed" }
      end

      def test_a_batch_cut_by_kill_9_loses_and_repeats_no_item
        @solution.hold
        id = @solution.enqueue("import")["id"]
        @solution.wait_until("half of the batch") { @solution.numbers.size == 50 }
        Process.kill("KILL", @solution.owner_pid(id))
        @solution.release
        # A dead process is noticed after 5 minutes without a heartbeat: the test ages the last one.
        @solution.pool.execute("UPDATE boto_jobs SET heartbeat_at = heartbeat_at - 600 WHERE id = #{id}")

        @solution.wait_until("the batch to resume and complete") { @solution.job(id).first == "completed" }

        assert_equal ALL_ITEMS, @solution.numbers
        assert_equal 1, @solution.job(id).last
        assert @solution.get("/health/live")
      end

      def test_sigterm_waits_for_the_running_job_and_leaves_no_process
        id = @solution.enqueue("note", seconds: 1.5)["id"]
        @solution.wait_until("the job to start") { @solution.job(id).first == "running" }
        group = @solution.pid

        assert_equal 0, @solution.stop, @solution.log
        assert_equal "completed", @solution.job(id).first
        assert_raises(Errno::ESRCH) { Process.kill(0, -group) }
      end

      def test_the_api_answers_while_a_job_uses_the_cpu
        @solution.enqueue("burn", seconds: 3.0)
        @solution.wait_until("the job to start") { @solution.effects.any? }
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        answers = Array.new(10) { @solution.get("/health/live") }
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

        assert_predicate answers, :all?
        assert_equal ["burning"], @solution.effects.map(&:first)
        assert_operator elapsed, :<, 1
      end
    end

    class DeploySqliteTest < Minitest::Test
      include DeployTests

      def database_url = nil
    end

    class DeployPostgresTest < Minitest::Test
      include DeployTests

      def database_url = postgres_url_or_skip
    end
  end
end
