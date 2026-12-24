# frozen_string_literal: true

require_relative "batch_fixture"

module Boto
  module ManagementUi
    module Monitor
      # What the jobs queries answer the same on every store. Included next to QueriesExamples, which gives the
      # ingest and the queries helpers. The scenario: pedidos sends jobs with the default counts, slots and photo.
      module JobsQueriesExamples
        NOW = StoreExamples::NOW
        SEND = "Pedidos::Jobs::SendReceipt"
        CLEANUP = "Pedidos::Jobs::Cleanup"
        HOUR_POINTS = 60

        def test_the_card_of_a_service_says_whether_it_has_jobs
          ingest
          refute queries.services(period: "1h")["services"].first["jobs"]

          ingest("jobs" => BatchFixture.jobs)
          assert queries.services(period: "1h")["services"].first["jobs"]
        end

        def test_a_service_without_jobs_has_no_jobs_answer
          ingest

          assert_nil job_summary
          assert_nil queries.jobs(service: "catalogo", period: "1h")
          assert_nil queries.jobs(service: "unknown", period: "1h")
        end

        def test_points_cover_every_minute_of_the_period_and_fill_the_gaps
          ingest("jobs" => BatchFixture.jobs)

          points = job_summary["points"]
          assert_equal HOUR_POINTS, points.size
          assert_equal "2026-12-01T13:01:00Z", points.first["at"]
          assert_equal({ "at" => "2026-12-01T14:00:00Z", "processed" => 13, "failed" => 1 }, points.last)
          assert_equal HOUR_POINTS - 1, points.count { |point| point["processed"].zero? }
        end

        def test_totals_sum_the_counters_and_derive_the_rates
          ingest("jobs" => BatchFixture.jobs)

          totals = job_summary["totals"]
          assert_equal [13, 10, 1, 2, 0], totals.values_at("processed", "completed", "failed", "retried", "discarded")
          assert_in_delta 1 / 13.0, totals["failure_rate"]
          assert_in_delta 1234.5 / 13, totals["average_duration_ms"]
        end

        def test_jobs_of_two_batches_and_processes_are_summed
          ingest("jobs" => BatchFixture.jobs)
          ingest("process" => 4212, "instance" => "pedidos-2", "jobs" => BatchFixture.jobs)

          assert_equal 26, job_summary["totals"]["processed"]
          assert_equal 26, job_summary["points"].last["processed"]
        end

        def test_jobs_are_listed_by_processed_and_the_filter_narrows_points_and_totals
          cleanup = BatchFixture.job_count("job" => CLEANUP, "completed" => 3, "failed" => 0, "retried" => 0,
                                           "discarded" => 0, "duration_ms" => 30.0)
          ingest("jobs" => BatchFixture.jobs("counts" => [BatchFixture.job_count, cleanup]))

          assert_equal [SEND, CLEANUP], job_summary["jobs"].map { |row| row["job"] }
          assert_equal 13, job_summary["jobs"].first["processed"]
          filtered = job_summary(job: CLEANUP)
          assert_equal 3, filtered["totals"]["processed"]
          assert_equal 3, filtered["points"].last["processed"]
          assert_equal 2, filtered["jobs"].size
        end

        def test_an_unknown_job_filter_answers_zeros
          ingest("jobs" => BatchFixture.jobs)

          summary = job_summary(job: "Pedidos::Jobs::Nope")
          assert_equal 0, summary["totals"]["processed"]
          assert_equal HOUR_POINTS, summary["points"].size
          assert_equal [0], summary["points"].map { |point| point["processed"] }.uniq
        end

        def test_a_hostile_job_filter_matches_nothing_and_breaks_nothing
          ingest("jobs" => BatchFixture.jobs)

          assert_equal 0, job_summary(job: "x'; DROP TABLE boto_monitor_job_counts; --<script>")["totals"]["processed"]
          assert_equal 13, job_summary["totals"]["processed"]
        end

        def test_a_job_without_execution_has_no_average_and_no_failure_rate
          empty = BatchFixture.job_count("completed" => 0, "failed" => 0, "retried" => 0, "discarded" => 0,
                                         "duration_ms" => 0.0)
          ingest("jobs" => BatchFixture.jobs("counts" => [empty]))

          totals = job_summary["totals"]
          assert_equal 0, totals["processed"]
          assert_nil totals["failure_rate"]
          assert_nil totals["average_duration_ms"]
          assert_nil job_summary["jobs"].first["average_duration_ms"]
        end

        def test_the_queues_join_the_photo_with_the_slots_of_the_live_processes
          ingest("jobs" => BatchFixture.jobs)

          assert_equal [{ "queue" => "default", "waiting" => 12, "oldest_seconds" => 40, "slots" => 5, "busy" => 2 }],
                       job_summary["queues"]
        end

        def test_a_queue_only_in_the_photo_has_no_slots_and_one_only_in_the_slots_has_no_waiting
          ingest("jobs" => BatchFixture.jobs("slots" => [], "snapshot" => job_snapshot("queues" => [waiting("mail")])))
          push = BatchFixture.job_slot("queue" => "push")
          ingest("process" => 4213, "jobs" => BatchFixture.jobs("counts" => [], "slots" => [push]))

          queues = job_summary["queues"]
          assert_equal %w[mail push], queues.map { |queue| queue["queue"] }
          assert_equal({ "queue" => "mail", "waiting" => 12, "oldest_seconds" => 40, "slots" => 0, "busy" => 0 },
                       queues.first)
          assert_equal({ "queue" => "push", "waiting" => nil, "oldest_seconds" => nil, "slots" => 5, "busy" => 2 },
                       queues.last)
        end

        def test_a_dead_process_has_no_slots
          ingest("jobs" => BatchFixture.jobs)
          dead = BatchFixture.jobs("counts" => [], "slots" => [BatchFixture.job_slot("slots" => 9)])
          ingest_at({ "process" => 4213, "jobs" => dead }, NOW - 500)

          assert_equal 5, job_summary["queues"].first["slots"]
        end

        def test_an_old_photo_is_stale_and_says_when_it_was_taken
          ingest("jobs" => BatchFixture.jobs("snapshot" => job_snapshot("at" => "2026-12-01T13:50:00Z")))

          summary = job_summary
          assert summary["stale"]
          assert_equal "2026-12-01T13:50:00Z", summary["snapshot_at"]
        end

        def test_a_recent_photo_is_not_stale
          ingest("jobs" => BatchFixture.jobs)

          summary = job_summary
          refute summary["stale"]
          assert_equal "2026-12-01T14:00:08Z", summary["snapshot_at"]
        end

        def test_without_a_photo_the_sections_are_empty_and_stale
          ingest("jobs" => BatchFixture.jobs("snapshot" => nil))

          summary = job_summary
          assert summary["stale"]
          assert_nil summary["snapshot_at"]
          assert_equal({ "total" => 0, "items" => [] }, summary["running"])
          assert_equal({ "total" => 0, "items" => [] }, summary["batches"])
          assert_equal({ "total" => 0, "items" => [] }, summary["schedules"])
        end

        def test_the_photo_sections_come_as_total_and_items
          ingest("jobs" => BatchFixture.jobs)

          summary = job_summary
          assert_equal 1, summary["running"]["total"]
          assert_equal BatchFixture.job_running["params"], summary["running"]["items"].first["params"]
          assert_equal "Pedidos::Jobs::Cleanup", summary["schedules"]["items"].first["job"]
          assert_equal 1, summary["schedules"]["total"]
          assert_equal 1, summary["failed"]["total"]
          assert_equal 1, summary["batches"]["total"]
        end

        def test_a_failed_job_shows_the_request_made_after_its_failure
          ingest("jobs" => BatchFixture.jobs)
          @store.request_job_action("pedidos", 3, "retry", "ana", now: NOW)

          assert_equal({ "action" => "retry", "status" => "pending" }, job_summary["failed"]["items"].first["action"])
        end

        def test_a_failed_job_without_a_request_has_no_action
          ingest("jobs" => BatchFixture.jobs)

          assert_nil job_summary["failed"]["items"].first["action"]
        end

        def test_a_request_older_than_the_failure_is_not_shown
          ingest("jobs" => BatchFixture.jobs)
          @store.request_job_action("pedidos", 3, "retry", "ana", now: NOW - 600)

          assert_nil job_summary["failed"]["items"].first["action"]
        end

        def test_panel_actions_come_from_the_last_batch_with_jobs
          ingest("jobs" => BatchFixture.jobs("panel_actions" => false))

          refute job_summary["panel_actions"]
        end

        private

        def job_summary(**) = queries.jobs(service: "pedidos", period: "1h", **)

        def job_snapshot(changes = {}) = BatchFixture.job_snapshot(changes)

        def waiting(queue) = { "queue" => queue, "waiting" => 12, "oldest_seconds" => 40 }
      end
    end
  end
end
