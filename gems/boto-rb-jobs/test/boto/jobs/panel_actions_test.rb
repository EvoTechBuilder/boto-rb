# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../support/queue_fixtures"

module Boto
  module Jobs
    # What the panel asks for, checked again on the project's side. Shared by the SQLite and PostgreSQL classes.
    module PanelActionsTests
      def test_retry_and_delete_of_failed_jobs_are_done
        retried = fail_job(enqueue)
        deleted = fail_job(enqueue)

        results = actions.call([item(id: 1, job_id: retried), item(id: 2, job_id: deleted, action: "delete")])

        assert_equal [{ "id" => 1, "status" => "done" }, { "id" => 2, "status" => "done" }], results
        assert_equal "queued", row(retried)["status"]
        refute exists?(deleted)
      end

      def test_a_job_that_is_not_failed_is_refused_and_untouched
        running = claim_job
        queued = enqueue
        completed = enqueue
        set_status(completed, "completed")

        results = actions.call([queued, running, completed].each_with_index.map { |id, i| item(id: i + 1, job_id: id) })

        assert_equal %w[refused refused refused], results.map { it["status"] }
        assert_equal "queued", row(queued)["status"]
        assert_equal "running", row(running)["status"]
      end

      def test_a_missing_job_is_refused
        assert_equal [{ "id" => 1, "status" => "refused" }], actions.call([item(id: 1, job_id: 999_999)])
      end

      def test_a_repeated_delivery_changes_nothing_the_second_time
        id = fail_job(enqueue)

        first = actions.call([item(id: 1, job_id: id)])
        second = actions.call([item(id: 1, job_id: id)])

        assert_equal "done", first.first["status"]
        assert_equal "refused", second.first["status"]
      end

      def test_the_class_and_the_params_come_from_the_project_not_the_panel
        id = fail_job(enqueue(job: "Report"))
        extra = { "id" => 1, "job_id" => id, "action" => "retry", "user" => "ana", "class" => "Other",
                  "params" => '{"a":1}' }

        assert_equal [{ "id" => 1, "status" => "done" }], actions.call([extra])
        assert_equal ["Report", "{}"], row(id).values_at("job", "params")
      end

      def test_a_batch_is_never_deleted
        id = fail_job(enqueue(job: "CloseDay"))

        results = actions(batch_jobs: ["CloseDay"]).call([item(id: 1, job_id: id, action: "delete")])

        assert_equal "refused", results.first["status"]
        assert_equal "failed", row(id)["status"]
      end

      def test_nothing_runs_without_panel_actions
        id = fail_job(enqueue)
        statements = []
        handle = @pool.instrument { |sql, _seconds| statements << sql }

        assert_empty actions(enabled: false).call([item(id: 1, job_id: id)])
        assert_empty statements
        assert_equal "failed", row(id)["status"]
      ensure
        @pool.unsubscribe(handle)
      end

      def test_hostile_items_are_ignored
        id = fail_job(enqueue)
        hostile = [
          { "id" => "1; DROP TABLE boto_jobs", "job_id" => id, "action" => "delete", "user" => "ana" },
          { "id" => 3.0, "job_id" => id, "action" => "delete", "user" => "ana" },
          { "id" => -1, "job_id" => id, "action" => "delete", "user" => "ana" },
          { "id" => 4, "job_id" => id.to_s, "action" => "delete", "user" => "ana" },
          { "id" => 5, "job_id" => id, "action" => "drop", "user" => "ana" },
          { "id" => 6, "job_id" => id, "action" => "delete" },
          { "id" => 7, "job_id" => id, "action" => "delete", "user" => 12 },
          { "id" => 2**63, "job_id" => id, "action" => "delete", "user" => "ana" },
          "retry", nil
        ]

        assert_empty actions.call(hostile)
        assert_equal "failed", row(id)["status"]
      end

      def test_a_list_of_any_size_is_cut_to_twenty_items
        results = actions.call(Array.new(10_000) { item(id: it + 1, job_id: 999_999) })

        assert_equal 20, results.size
      end

      def test_a_list_that_is_not_an_array_is_ignored
        assert_empty actions.call({ "id" => 1 })
      end

      def test_the_user_is_cleaned_before_it_reaches_the_log
        id = fail_job(enqueue)
        output = StringIO.new

        actions(output:).call([item(id: 1, job_id: id, user: "ana\n[boto] forged\r\x7f#{'x' * 100}")])

        user = "ana[boto] forged#{'x' * 100}"[0, 64]
        assert_equal "[boto] jobs: job #{id} retried by #{user} (panel)\n", output.string
      end

      def test_a_database_error_fails_one_item_and_the_others_go_on
        failing = fail_job(enqueue)
        good = fail_job(enqueue)
        queue = FlakyQueue.new(@queue, failing_id: failing)

        results = actions(queue: -> { queue }).call([item(id: 1, job_id: failing), item(id: 2, job_id: good)])

        assert_equal [{ "id" => 1, "status" => "failed" }, { "id" => 2, "status" => "done" }], results
      end

      private

      def actions(enabled: true, batch_jobs: [], output: StringIO.new, queue: -> { @queue })
        PanelActions.new(queue:, batch_jobs:, enabled:, output:)
      end

      def item(id:, job_id:, action: "retry", user: "ana")
        { "id" => id, "job_id" => job_id, "action" => action, "user" => user }
      end

      def claim_job
        enqueue
        claim.first.id
      end

      def exists?(id)
        !@pool.select("SELECT id FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}", [id]).empty?
      end

      def fail_job(id)
        set_status(id, "failed")
        id
      end

      def set_status(id, status)
        @pool.execute("UPDATE boto_jobs SET status = #{@pool.dialect.placeholder(1)} " \
                      "WHERE id = #{@pool.dialect.placeholder(2)}", [status, id])
      end

      # A queue whose retry fails for one job, as a lost connection would.
      class FlakyQueue
        def initialize(queue, failing_id:)
          @queue = queue
          @failing_id = failing_id
        end

        def retry_failed(id)
          raise "connection lost" if id == @failing_id

          @queue.retry_failed(id)
        end

        def delete_failed(id, batch_jobs:) = @queue.delete_failed(id, batch_jobs:)
      end
    end

    class PanelActionsSqliteTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include QueueFixtures
      include PanelActionsTests

      def database_url = JobsTestHelper::SQLITE_MEMORY_URL
    end

    class PanelActionsPostgresTest < Minitest::Test
      include JobDatabases::JobDatabaseTests
      include QueueFixtures
      include PanelActionsTests

      def database_url = postgres_url_or_skip
    end
  end
end
