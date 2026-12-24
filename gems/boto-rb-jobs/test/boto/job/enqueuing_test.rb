# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jobs_project"
require_relative "../../support/batch_test_jobs"
require "fileutils"

module Boto
  class Job
    # Shared by the SQLite and PostgreSQL classes: the rows perform_later and set write, and what a failure leaves.
    module EnqueuingTests
      NOW_TOLERANCE = 5

      def setup
        @dir = JobsProject.project_dir
        @namespace = JobsProject.create_namespace("EnqueuingShop#{object_id}")
        @pool = JobDatabases.open(database_url)
        Database::Connections.register(@namespace, @pool)
        @namespace.const_set(:Report, Class.new(Job) do
          include JobsProject::Performs

          queue :default
          param :days, Integer
        end)
        @namespace.const_set(:Batched, Class.new(Job) do
          queue :default
          param :days, Integer
          step BatchTestJobs::LoadStep
        end)
        @plugin = JobsProject.attach(@namespace, plugin_with(queues: { default: 5, mail: 2 }))
      end

      def test_again_is_refused_for_a_job_without_steps
        assert_raises(ArgumentError) { report.set(again: true) }
      end

      def test_again_must_be_true_or_false
        assert_raises(ArgumentError) { batched.set(again: "yes") }
      end

      def test_again_is_written_for_a_job_with_steps
        id = batched.set(again: true).perform_later(days: 3)

        assert_includes [1, true], row(id)["again"]
      end

      def teardown
        Database::Connections.unregister(@namespace)
        @pool&.disconnect
        JobsProject.remove_namespace(@namespace.name)
        FileUtils.remove_entry(@dir)
      end

      def test_perform_later_writes_the_job_row
        id = report.perform_later(days: 3)
        row = row(id)

        assert_equal [report.name, "default", 0, '{"days":3}', "queued"],
                     row.values_at("job", "queue", "priority", "params", "status")
        assert_in_delta Time.now.to_i, row["run_at"], NOW_TOLERANCE
      end

      def test_params_are_coerced_before_they_are_written
        assert_equal '{"days":3}', row(report.perform_later(days: "3"))["params"]
      end

      def test_a_param_of_the_wrong_type_writes_nothing_and_hides_its_value
        error = assert_raises(InvalidParams) { report.perform_later(days: "secret-value-9") }

        refute_includes error.message, "secret-value-9"
        assert_equal 0, count_jobs
      end

      def test_an_unknown_param_writes_nothing
        assert_raises(InvalidParams) { report.perform_later(nope: 1) }

        assert_equal 0, count_jobs
      end

      def test_wait_delays_the_run_time
        row = row(report.set(wait: 30).perform_later(days: 1))

        assert_in_delta Time.now.to_i + 30, row["run_at"], NOW_TOLERANCE
      end

      def test_wait_until_rounds_up_to_the_next_second
        row = row(report.set(wait_until: Time.at(2_000_000_000.5)).perform_later(days: 1))

        assert_equal 2_000_000_001, row["run_at"]
      end

      def test_wait_until_on_a_whole_second_keeps_it
        row = row(report.set(wait_until: Time.at(2_000_000_000)).perform_later(days: 1))

        assert_equal 2_000_000_000, row["run_at"]
      end

      def test_wait_and_wait_until_together_are_refused
        assert_raises(ArgumentError) { report.set(wait: 1, wait_until: Time.now) }
      end

      def test_wait_must_be_a_finite_number_from_zero
        [-1, "1", Float::INFINITY].each do |wait|
          assert_raises(ArgumentError) { report.set(wait:) }
        end
      end

      def test_wait_until_must_respond_to_to_time
        assert_raises(ArgumentError) { report.set(wait_until: "tomorrow") }
      end

      def test_set_takes_a_declared_queue
        assert_equal "mail", row(report.set(queue: :mail).perform_later(days: 1))["queue"]
      end

      def test_set_refuses_an_undeclared_queue
        assert_raises(ArgumentError) { report.set(queue: :critical) }
      end

      def test_set_takes_a_priority
        assert_equal 7, row(report.set(priority: 7).perform_later(days: 1))["priority"]
      end

      def test_priority_must_be_an_integer
        assert_raises(ArgumentError) { report.set(priority: "7") }
      end

      def test_the_pending_enqueue_is_immutable
        assert_predicate report.set(priority: 2), :frozen?
      end

      def test_an_enqueue_in_a_rolled_back_transaction_leaves_no_row
        assert_raises(RuntimeError) do
          @pool.transaction do
            report.perform_later(days: 1)
            raise "boom"
          end
        end

        assert_equal 0, count_jobs
      end

      def test_an_enqueue_in_a_committed_transaction_keeps_the_row
        @pool.transaction { report.perform_later(days: 1) }

        assert_equal 1, count_jobs
      end

      def test_a_project_without_the_plugin_is_refused
        bare = JobsProject.create_namespace("EnqueuingBare#{object_id}")
        bare.const_set(:Report, Class.new(Job) { param :days, Integer })
        JobsProject.bind(bare, [])

        error = assert_raises(Boto::Jobs::Error) { bare::Report.perform_later(days: 1) }

        assert_includes error.message, "plugin.use :jobs"
      ensure
        JobsProject.remove_namespace(bare.name)
      end

      def test_after_stop_the_queue_uses_the_pool_registered_next
        old_queue = @plugin.queue
        @plugin.stop
        next_pool = JobDatabases.open(database_url)
        Database::Connections.register(@namespace, next_pool)

        report.perform_later(days: 1)

        refute_same old_queue, @plugin.queue
        assert_equal 1, next_pool.select("SELECT COUNT(*) FROM boto_jobs").first.first
      ensure
        next_pool&.disconnect
      end

      private

      def report = @namespace::Report

      def batched = @namespace::Batched

      def plugin_with(**) = Boto::Plugins::Jobs.new(env_name: "test", project_dir: @dir, **)

      def count_jobs = @pool.select("SELECT COUNT(*) FROM boto_jobs").first.first

      def row(id)
        columns, rows = @pool.select_with_columns(
          "SELECT * FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}", [id]
        )
        columns.map(&:to_s).zip(rows.first).to_h
      end
    end

    class EnqueuingSqliteTest < Minitest::Test
      include EnqueuingTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL
    end

    class EnqueuingPostgresTest < Minitest::Test
      include EnqueuingTests

      def database_url = postgres_url_or_skip
    end
  end
end
