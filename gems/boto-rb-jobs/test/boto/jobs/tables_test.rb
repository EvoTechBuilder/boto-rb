# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    # Shared by the SQLite and PostgreSQL classes: the constraints and the time columns of the job tables.
    module TablesTests
      def test_a_scheduled_job_without_a_slot_can_repeat
        2.times { JobDatabases.insert(@pool, :boto_jobs, job_row(scheduled_for: nil)) }

        assert_equal 2, job_count
      end

      def test_the_same_scheduled_slot_of_a_job_is_refused
        JobDatabases.insert(@pool, :boto_jobs, job_row(scheduled_for: 100))

        assert_raises(Boto::Orm::UniqueViolation) do
          JobDatabases.insert(@pool, :boto_jobs, job_row(scheduled_for: 100))
        end
      end

      def test_a_time_keeps_values_above_32_bits
        run_at = FixedClock.new(2**40).now
        JobDatabases.insert(@pool, :boto_jobs, job_row(run_at: run_at))

        assert_equal [run_at], @pool.select("SELECT run_at FROM boto_jobs").flatten
      end

      def test_the_job_id_goes_above_32_bits
        JobDatabases.insert(@pool, :boto_jobs, job_row(id: 2**40))

        assert_equal [2**40], @pool.select("SELECT id FROM boto_jobs").flatten
      end

      def test_the_same_job_and_params_digest_is_one_instance
        JobDatabases.insert(@pool, :boto_job_instances, instance_row(params_digest: "a"))
        JobDatabases.insert(@pool, :boto_job_instances, instance_row(params_digest: "b"))

        assert_raises(Boto::Orm::UniqueViolation) do
          JobDatabases.insert(@pool, :boto_job_instances, instance_row(params_digest: "a"))
        end
      end

      def test_the_same_step_of_an_instance_run_is_refused
        JobDatabases.insert(@pool, :boto_job_steps, step_row(run: 1))
        JobDatabases.insert(@pool, :boto_job_steps, step_row(run: 2))

        assert_raises(Boto::Orm::UniqueViolation) do
          JobDatabases.insert(@pool, :boto_job_steps, step_row(run: 1))
        end
      end

      private

      def job_count = @pool.select("SELECT COUNT(*) FROM boto_jobs").first.first

      def job_row(**overrides)
        { job: "Report", queue: "default", params: "{}", status: "queued", run_at: 1, created_at: 1 }
          .merge(overrides)
      end

      def instance_row(**overrides)
        { job: "Import", params_digest: "a", params: "{}", status: "running", created_at: 1 }.merge(overrides)
      end

      def step_row(**overrides)
        { instance_id: 1, run: 1, name: "read", position: 0, status: "running" }.merge(overrides)
      end
    end

    class TablesSqliteTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include TablesTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL
    end

    class TablesPostgresTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include TablesTests

      def database_url = postgres_url_or_skip
    end
  end
end
