# frozen_string_literal: true

require "test_helper"
require_relative "../batch_fixture"

module Boto
  module ManagementUi
    module Monitor
      class BatchSchemaJobsTest < Minitest::Test
        def test_jobs_are_kept_with_their_counts_slots_and_snapshot
          jobs = validate(BatchFixture.batch("jobs" => BatchFixture.jobs))["jobs"]

          assert jobs["panel_actions"]
          assert_equal [10, 1, 2, 0, 1234.5], jobs["counts"].first.values_at("completed", "failed", "retried",
                                                                             "discarded", "duration_ms")
          assert_equal({ "queue" => "default", "slots" => 5, "busy" => 2 }, jobs["slots"].first)
          assert_equal "2026-12-01T14:00:08Z", jobs["snapshot"]["at"]
          assert_equal "host:123", jobs["snapshot"]["running"]["items"].first["process"]
        end

        def test_a_batch_without_jobs_has_none
          assert_nil validate(BatchFixture.batch)["jobs"]
          assert_nil validate(BatchFixture.batch("jobs" => nil))["jobs"]
        end

        def test_a_jobs_value_that_is_not_an_object_is_left_out_and_the_batch_stays
          batch = validate(BatchFixture.batch("jobs" => []))

          assert_nil batch["jobs"]
          assert_equal 1, batch["routes"].size
        end

        def test_a_bad_snapshot_is_left_out_and_the_counts_stay
          jobs = validate(BatchFixture.batch("jobs" => BatchFixture.jobs("snapshot" => "later")))["jobs"]

          assert_nil jobs["snapshot"]
          assert_equal 1, jobs["counts"].size
        end

        def test_a_snapshot_section_that_is_broken_leaves_the_whole_snapshot_out
          snapshot = BatchFixture.job_snapshot("running" => "none")

          assert_nil validate_jobs("snapshot" => snapshot)["snapshot"]
        end

        def test_panel_actions_are_allowed_only_when_true
          refute validate_jobs("panel_actions" => "yes")["panel_actions"]
          batch = BatchFixture.batch("jobs" => BatchFixture.jobs.except("panel_actions"))
          refute validate(batch)["jobs"]["panel_actions"]
        end

        def test_a_bad_count_is_dropped_and_the_others_stay
          good = BatchFixture.job_count
          counts = [good, good.merge("completed" => -1), good.merge("failed" => "2"), good.merge("discarded" => 1.5),
                    good.merge("duration_ms" => Float::NAN), good.merge("duration_ms" => Float::INFINITY),
                    good.merge("duration_ms" => nil), good.merge("retried" => BatchSchema::Jobs::MAX_COUNTER + 1),
                    good.merge("job" => "x" * 257), good.merge("job" => ""), good.merge("queue" => "q" * 65),
                    "not an object"]

          assert_equal [good], validate_jobs("counts" => counts)["counts"]
        end

        def test_counts_are_cut_to_the_cap
          counts = Array.new(BatchSchema::Jobs::MAX_COUNTS + 1) { BatchFixture.job_count }

          assert_equal BatchSchema::Jobs::MAX_COUNTS, validate_jobs("counts" => counts)["counts"].size
        end

        def test_a_slot_whose_busy_exceeds_its_slots_is_dropped
          slots = [BatchFixture.job_slot, BatchFixture.job_slot("busy" => 6), BatchFixture.job_slot("slots" => -1)]

          assert_equal [BatchFixture.job_slot], validate_jobs("slots" => slots)["slots"]
        end

        def test_slots_are_cut_to_the_cap
          slots = Array.new(BatchSchema::Jobs::MAX_SLOTS + 5) { BatchFixture.job_slot }

          assert_equal BatchSchema::Jobs::MAX_SLOTS, validate_jobs("slots" => slots)["slots"].size
        end

        def test_snapshot_items_are_cut_to_the_cap_and_keep_the_total
          items = Array.new(BatchSchema::Jobs::MAX_ITEMS + 10) { BatchFixture.job_running }
          running = validate_snapshot("running" => { "total" => 80, "items" => items })["running"]

          assert_equal [80, BatchSchema::Jobs::MAX_ITEMS], [running["total"], running["items"].size]
        end

        def test_a_bad_snapshot_item_is_dropped
          good = BatchFixture.job_running
          items = [good, good.merge("started_at" => "soon"), good.merge("process" => "h" * 129), good.merge("id" => -2)]

          assert_equal [good], validate_snapshot("running" => { "total" => 1, "items" => items })["running"]["items"]
        end

        def test_scheduled_kind_is_wait_or_retry_only
          scheduled = BatchFixture.job_scheduled("kind" => "later")
          items = validate_snapshot("scheduled" => { "total" => 1, "items" => [scheduled] })["scheduled"]["items"]

          assert_empty items
        end

        def test_optional_fields_accept_null
          snapshot = validate_snapshot("queues" => [{ "queue" => "default", "waiting" => 0, "oldest_seconds" => nil }])

          assert_nil snapshot["queues"].first["oldest_seconds"]
          assert_nil snapshot["schedules"].first["next_at"]
          assert_nil snapshot["failed"]["items"].first["error_code"]
        end

        def test_failed_batch_flag_must_be_a_boolean
          failed = BatchFixture.job_failed("batch" => "yes")

          assert_empty validate_snapshot("failed" => { "total" => 1, "items" => [failed] })["failed"]["items"]
        end

        def test_batch_steps_are_cut_to_the_cap
          steps = Array.new(BatchSchema::Jobs::MAX_STEPS + 1) { BatchFixture.job_batch["steps"].first }
          batch = BatchFixture.job_batch("steps" => steps)
          items = validate_snapshot("batches" => { "total" => 1, "items" => [batch] })["batches"]["items"]

          assert_equal BatchSchema::Jobs::MAX_STEPS, items.first["steps"].size
        end

        def test_a_running_item_with_nested_params_too_deep_is_kept_without_them
          deep = BatchFixture.job_running("params" => { "a" => [{ "b" => [1] }] })

          items = validate_snapshot("running" => { "total" => 1, "items" => [deep] })["running"]["items"]
          assert_equal [{}], items.map { it["params"] }
        end

        def test_an_infinite_duration_is_dropped
          count = BatchFixture.jobs["counts"].first.merge("duration_ms" => JSON.parse("[1e999]").first)

          assert_empty BatchSchema::Jobs.call("counts" => [count])["counts"]
        end

        def test_a_non_hash_queue_entry_is_dropped
          assert_equal [], validate_snapshot("queues" => ["default"])["queues"]
        end

        def test_takes_actions_is_true_only_for_true
          assert validate_jobs("takes_actions" => true)["takes_actions"]
          refute validate_jobs("takes_actions" => "true")["takes_actions"]
          refute validate_jobs("takes_actions" => 1)["takes_actions"]
          refute validate_jobs({})["takes_actions"]
        end

        def test_action_results_keep_the_valid_items_and_drop_the_others
          good = { "id" => 7, "status" => "done" }
          results = [good, { "id" => 0, "status" => "done" }, { "id" => 8, "status" => "unknown" },
                     { "id" => -1, "status" => "failed" }, { "id" => 9.5, "status" => "failed" }, "x",
                     { "id" => 9_007_199_254_740_993, "status" => "done" }, { "id" => 2, "status" => "refused" }]

          assert_equal [good, { "id" => 2, "status" => "refused" }],
                       validate_jobs("action_results" => results)["action_results"]
        end

        def test_action_results_are_cut_to_fifty
          results = Array.new(60) { |index| { "id" => index + 1, "status" => "done" } }

          assert_equal 50, validate_jobs("action_results" => results)["action_results"].size
        end

        def test_action_results_default_to_none
          assert_empty validate_jobs({})["action_results"]
        end

        private

        def validate(batch)
          BatchSchema.validate(batch)
        end

        def validate_jobs(changes = {})
          validate(BatchFixture.batch("jobs" => BatchFixture.jobs(changes)))["jobs"]
        end

        def validate_snapshot(changes = {})
          validate_jobs("snapshot" => BatchFixture.job_snapshot(changes))["snapshot"]
        end
      end
    end
  end
end
