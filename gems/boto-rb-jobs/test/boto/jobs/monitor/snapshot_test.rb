# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "../../../support/queue_fixtures"

module Boto
  module Jobs
    class Monitor
      # The picture of the queue on one database: each section, the limit, the order and the masked params.
      module SnapshotTests
        class Mask
          def filtered?(name) = name == "password"
        end

        PROCESS_OWNER = -> { Queue::Owner.token(host: "box", pid: 42) }
        BATCHED = "Batched"

        def setup
          super
          @now = DatabaseClock.new(@pool).now
          @queue = Queue.new(@pool, tokens: PROCESS_OWNER)
          @snapshot = Snapshot.new(pool: -> { @pool }, queues: ["default"], schedules: {}, batch_names: [BATCHED])
        end

        def picture = @snapshot.call(mask: Mask.new)

        def enqueue(job: "Report", params: "{}", **)
          @queue.enqueue(job:, params:, queue: "default", **)
        end

        def finish(id, status, finished_at: @now - 5)
          @pool.execute("UPDATE boto_jobs SET status = #{mark(1)}, finished_at = #{mark(2)} WHERE id = #{mark(3)}",
                        [status, finished_at, id])
        end

        def insert(table, row) = JobDatabases.insert(@pool, table, row)

        def mark(index) = @pool.dialect.placeholder(index)

        def instance_id(digest)
          @pool.select_column("SELECT id FROM boto_job_instances WHERE params_digest = #{mark(1)}", [digest]).first
        end

        def test_the_queue_shows_the_ready_jobs_and_the_age_of_the_oldest
          enqueue(run_at: @now - 30)
          enqueue(run_at: @now - 10)

          queue = picture[:queues].first

          assert_equal ["default", 2], [queue[:queue], queue[:waiting]]
          assert_operator queue[:oldest_seconds], :>=, 30
        end

        def test_an_empty_queue_shows_zero_and_nil
          queue = picture[:queues].first

          assert_equal [0, nil], [queue[:waiting], queue[:oldest_seconds]]
        end

        def test_a_running_job_shows_the_process_and_not_the_token
          id = enqueue(run_at: @now - 1)
          @queue.claim(queue: "default", limit: 1, jobs: ["Report"])

          running = picture[:running]
          item = running[:items].first

          assert_equal [1, id, "box:42", 1], [running[:total], item[:id], item[:process], item[:attempt]]
          refute_includes JSON.generate(running), PROCESS_OWNER.call.split(":").last
        end

        def test_a_scheduled_job_is_a_wait_and_a_retry_is_a_retry
          enqueue(run_at: @now + 600)
          retried = enqueue(run_at: @now + 60)
          @pool.execute("UPDATE boto_jobs SET attempts = 2 WHERE id = #{mark(1)}", [retried])

          scheduled = picture[:scheduled]

          assert_equal [2, %w[retry wait], [3, 1]], [scheduled[:total], scheduled[:items].map { it[:kind] },
                                                     scheduled[:items].map { it[:attempt] }]
        end

        def test_a_failed_job_shows_its_error_and_whether_it_is_a_batch
          plain = enqueue(run_at: @now - 9)
          batch = enqueue(job: BATCHED, run_at: @now - 9)
          finish(plain, "failed")
          finish(batch, "failed")

          flags = picture[:failed][:items].to_h { [it[:id], it[:batch]] }

          assert_equal({ plain => false, batch => true }, flags)
        end

        def test_failed_jobs_are_listed_newest_first_and_capped
          ids = Array.new(60) do |index|
            enqueue(run_at: @now - 100).tap { |id| finish(id, "failed", finished_at: @now - index) }
          end

          failed = picture[:failed]

          assert_equal [60, 50, ids.first], [failed[:total], failed[:items].size, failed[:items].first[:id]]
        end

        def test_completed_jobs_do_not_count_in_the_sections
          finish(enqueue(run_at: @now - 1), "completed")

          assert_equal [0, 0], [picture[:failed][:total], picture[:running][:total]]
        end

        def test_params_of_a_job_are_masked_and_cut
          enqueue(params: JSON.generate("password" => "hunter2", "note" => "x" * 300), run_at: @now - 1)
          @queue.claim(queue: "default", limit: 1, jobs: ["Report"])

          params = picture[:running][:items].first[:params]

          assert_equal ["[FILTERED]", 200], [params["password"], params["note"].length]
        end

        def test_a_batch_shows_its_steps_of_its_own_run
          insert(:boto_job_instances, instance_row("a", "running", 1))
          insert(:boto_job_instances, instance_row("b", "failed", 1))
          id = instance_id("a")
          insert(:boto_job_steps, step_row(id, 1, "read_rows", 0))
          insert(:boto_job_steps, step_row(id, 2, "old_run", 0))

          batches = picture[:batches]
          steps = batches[:items].find { it[:id] == id }[:steps]

          assert_equal [2, ["read_rows"]], [batches[:total], steps.map { it[:name] }]
        end

        def test_the_batch_list_puts_running_then_failed_then_completed
          insert(:boto_job_instances, instance_row("done", "completed", 1))
          insert(:boto_job_instances, instance_row("fail", "failed", 1))
          insert(:boto_job_instances, instance_row("run", "running", 1))

          statuses = picture[:batches][:items].map { it[:status] }

          assert_equal %w[running failed completed], statuses
        end

        private

        def instance_row(digest, status, run)
          { job: BATCHED, params_digest: digest, params: "{}", run:, status:, created_at: @now - 10,
            finished_at: status == "running" ? nil : @now - 1 }
        end

        def step_row(instance_id, run, name, position)
          { instance_id:, run:, name:, position:, status: "completed" }
        end
      end

      class SnapshotSqliteTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include SnapshotTests

        def database_url = JobsTestHelper::SQLITE_MEMORY_URL
      end

      class SnapshotPostgresTest < Minitest::Test
        include JobDatabases::JobDatabaseTests
        include SnapshotTests

        def database_url = postgres_url_or_skip
      end
    end
  end
end
