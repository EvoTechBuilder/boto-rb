# frozen_string_literal: true

require_relative "batch_fixture"
require_relative "store_examples"

module Boto
  module ManagementUi
    module Monitor
      # What every store must do the same way for the panel's retry and delete requests. A test class includes it and
      # sets @store and @clock in setup, as StoreExamples does.
      module JobActionsExamples
        SERVICE = "pedidos"
        JOB_ID = 42
        LATER = StoreExamples::NOW + JobActions::EXPIRES_AFTER + 1

        def test_a_request_is_open_with_its_user_and_time
          row = ask

          assert_equal ["retry", "pending", "ana", StoreExamples::NOW], row.values_at("action", "status", "user",
                                                                                      "created_at")
        end

        def test_a_second_request_for_the_same_job_gets_the_open_one
          first = ask(action: "retry")
          second = ask(action: "delete", user: "bia")

          assert_equal [first["id"], "retry"], [second["id"], second["action"]]
          assert_equal 1, @store.open_job_actions(SERVICE, now: StoreExamples::NOW)
        end

        def test_the_open_request_keeps_its_status_after_a_take
          first = ask
          @store.take_job_actions(SERVICE, now: StoreExamples::NOW)

          assert_equal [first["id"], "sent"], [ask(user: "bia")["id"], ask(user: "bia")["status"]]
        end

        def test_requests_of_other_jobs_are_apart
          refute_equal ask(job_id: 1)["id"], ask(job_id: 2)["id"]
        end

        def test_an_expired_open_request_does_not_block_a_new_one
          old = ask(now: StoreExamples::NOW)
          fresh = ask(now: LATER)

          refute_equal old["id"], fresh["id"]
          assert_equal "pending", fresh["status"]
        end

        def test_take_hands_out_the_pending_requests_oldest_first_once
          first = ask(job_id: 1)
          second = ask(job_id: 2, action: "delete")
          taken = @store.take_job_actions(SERVICE, now: StoreExamples::NOW)

          assert_equal [first["id"], second["id"]], taken.map { it["id"] }
          assert_equal %w[sent sent], taken.map { it["status"] }
          assert_empty @store.take_job_actions(SERVICE, now: StoreExamples::NOW)
        end

        def test_take_hands_out_at_most_twenty_requests
          21.times { |index| ask(job_id: index + 1) }

          assert_equal 20, @store.take_job_actions(SERVICE, now: StoreExamples::NOW).size
          assert_equal 1, @store.take_job_actions(SERVICE, now: StoreExamples::NOW).size
        end

        def test_take_leaves_out_an_expired_pending_request
          ask(job_id: 1, now: StoreExamples::NOW)
          fresh = ask(job_id: 2, now: LATER)
          taken = @store.take_job_actions(SERVICE, now: LATER)

          assert_equal [fresh["id"]], taken.map { it["id"] }
        end

        def test_take_is_for_the_service_of_the_request_only
          ask

          assert_empty @store.take_job_actions("outro", now: StoreExamples::NOW)
          assert_equal 1, @store.take_job_actions(SERVICE, now: StoreExamples::NOW).size
        end

        def test_results_close_the_sent_requests_of_the_service
          first = ask(job_id: 1)
          second = ask(job_id: 2)
          @store.take_job_actions(SERVICE, now: StoreExamples::NOW)
          ingest_results(SERVICE, [{ "id" => first["id"], "status" => "done" },
                                   { "id" => second["id"], "status" => "refused" }])

          assert_equal %w[done refused], [@store.latest_job_actions(SERVICE, [1], now: LATER)[1]["status"],
                                          @store.latest_job_actions(SERVICE, [2], now: LATER)[2]["status"]]
          assert_equal 0, @store.open_job_actions(SERVICE, now: StoreExamples::NOW)
        end

        def test_a_result_of_another_service_or_of_a_request_not_sent_is_left_out
          sent = ask(job_id: 2)
          @store.take_job_actions(SERVICE, now: StoreExamples::NOW)
          pending = ask(job_id: 1)
          ingest_results("outro", [{ "id" => sent["id"], "status" => "done" }])
          ingest_results(SERVICE, [{ "id" => pending["id"], "status" => "done" }])

          assert_equal "pending", @store.latest_job_actions(SERVICE, [1], now: StoreExamples::NOW)[1]["status"]
          assert_equal "sent", @store.latest_job_actions(SERVICE, [2], now: StoreExamples::NOW)[2]["status"]
        end

        def test_a_sent_request_past_its_time_still_takes_its_result
          ask
          @store.take_job_actions(SERVICE, now: StoreExamples::NOW)
          ingest_results(SERVICE, [{ "id" => @store.latest_job_actions(SERVICE, [JOB_ID], now: LATER)[JOB_ID]["id"],
                                     "status" => "failed" }], now: LATER)

          assert_equal "failed", @store.latest_job_actions(SERVICE, [JOB_ID], now: LATER)[JOB_ID]["status"]
        end

        def test_latest_is_the_newest_request_of_each_job_with_its_status
          ask(action: "retry", now: StoreExamples::NOW)
          @store.take_job_actions(SERVICE, now: StoreExamples::NOW)
          ingest_results(SERVICE, [{ "id" => @store.latest_job_actions(SERVICE, [JOB_ID], now: LATER)[JOB_ID]["id"],
                                     "status" => "done" }])
          ask(action: "delete", now: StoreExamples::NOW + 10)
          ask(job_id: 7, now: StoreExamples::NOW)
          latest = @store.latest_job_actions(SERVICE, [JOB_ID, 7, 8], now: LATER)

          assert_equal %w[delete pending], [latest[JOB_ID]["action"], latest[JOB_ID]["status"]]
          assert_equal "expired", latest[7]["status"]
          refute_includes latest.keys, 8
        end

        def test_latest_of_no_jobs_is_empty
          assert_empty @store.latest_job_actions(SERVICE, [], now: StoreExamples::NOW)
        end

        def test_open_count_counts_only_the_live_requests
          ask(job_id: 1, now: StoreExamples::NOW)
          ask(job_id: 2, now: LATER)

          assert_equal 1, @store.open_job_actions(SERVICE, now: LATER)
        end

        private

        def ask(job_id: JOB_ID, action: "retry", user: "ana", now: StoreExamples::NOW)
          @store.request_job_action(SERVICE, job_id, action, user, now:)
        end

        def ingest_results(service, results, now: StoreExamples::NOW)
          jobs = BatchFixture.jobs("takes_actions" => true, "action_results" => results)
          batch = BatchFixture.batch("service" => service, "jobs" => jobs)
          @store.ingest(BatchSchema.validate(batch), received_at: now)
        end
      end
    end
  end
end
