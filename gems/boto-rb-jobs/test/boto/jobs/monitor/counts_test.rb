# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    class Monitor
      class CountsTest < Minitest::Test
        Record = Data.define(:job, :queue)
        Outcome = Data.define(:status, :record, :duration)

        def setup
          @counts = Counts.new
          @record = Record.new(job: "Report", queue: "default")
        end

        def outcome(status, duration: 0.5) = Outcome.new(status:, record: @record, duration:)

        def test_each_counted_status_has_its_own_column
          %i[completed failed retried discarded].each { @counts.add(outcome(it)) }

          row = @counts.drain.first

          assert_equal [1, 1, 1, 1], %i[completed failed retried discarded].map { row[it] }
        end

        def test_released_lost_and_already_running_are_not_counted
          %i[released lost already_running].each { @counts.add(outcome(it)) }

          assert_empty @counts.drain
        end

        def test_the_duration_is_the_sum_in_milliseconds
          @counts.add(outcome(:completed, duration: 0.25))
          @counts.add(outcome(:failed, duration: 1.0))

          assert_in_delta 1250.0, @counts.drain.first[:duration_ms]
        end

        def test_a_drain_hands_over_the_period_and_starts_the_next_one_empty
          @counts.add(outcome(:completed))

          assert_equal 1, @counts.drain.first[:completed]
          assert_empty @counts.drain
          assert_predicate @counts, :empty?
        end

        def test_rows_are_kept_by_job_and_queue
          @counts.add(outcome(:completed))
          @counts.add(Outcome.new(status: :completed, record: Record.new(job: "Other", queue: "default"), duration: 0))

          assert_equal %w[Other Report], @counts.drain.map { it[:job] }.sort
        end

        # The fibers add while the telemetry thread drains: no outcome is lost or counted twice.
        def test_threads_adding_and_draining_lose_nothing
          drained = 0
          writers = Array.new(4) { Thread.new { 500.times { @counts.add(outcome(:completed, duration: 0)) } } }
          reader = Thread.new { 20.times { drained += @counts.drain.sum { it[:completed] } } }
          writers.each(&:join)
          reader.join

          assert_equal 2000, drained + @counts.drain.sum { it[:completed] }
        end
      end
    end
  end
end
