# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    module Batch
      class StartDecisionTest < Minitest::Test
        RECORD_ID = 2

        def test_same_job_resumes_a_running_or_failed_instance
          assert_equal :resume, decide(job_id: RECORD_ID, status: "running")
          assert_equal :resume, decide(job_id: RECORD_ID, status: "failed")
        end

        def test_same_job_resumes_even_with_again
          assert_equal :resume, decide(job_id: RECORD_ID, status: "failed", again: true)
        end

        def test_same_job_completed_is_already_completed_even_with_again
          assert_equal :already_completed, decide(job_id: RECORD_ID, status: "completed")
          assert_equal :already_completed, decide(job_id: RECORD_ID, status: "completed", again: true)
        end

        def test_other_job_completed_is_already_completed_unless_again
          assert_equal :already_completed, decide(job_id: 1, status: "completed")
          assert_equal :run, decide(job_id: 1, status: "completed", again: true)
        end

        def test_other_job_failed_resumes_unless_again
          assert_equal :resume, decide(job_id: 1, status: "failed")
          assert_equal :run, decide(job_id: 1, status: "failed", again: true)
        end

        def test_other_job_running_with_a_live_owner_is_already_running
          assert_equal :already_running, decide(job_id: 1, status: "running", alive: true)
          assert_equal :already_running, decide(job_id: 1, status: "running", alive: true, again: true)
        end

        def test_other_job_running_without_a_live_owner_counts_as_failed
          assert_equal :resume, decide(job_id: 1, status: "running", alive: false)
          assert_equal :run, decide(job_id: 1, status: "running", alive: false, again: true)
        end

        def test_the_owner_is_asked_only_for_a_running_instance_of_another_job
          asked = []
          StartDecision.call(job_id: RECORD_ID, status: "running", record_id: RECORD_ID, again: false) do
            asked << :same_job
            true
          end
          StartDecision.call(job_id: 1, status: "completed", record_id: RECORD_ID, again: false) do
            asked << :completed
            true
          end

          assert_empty asked
        end

        private

        def decide(job_id:, status:, alive: false, again: false)
          StartDecision.call(job_id:, status:, record_id: RECORD_ID, again:) { alive }
        end
      end
    end
  end
end
