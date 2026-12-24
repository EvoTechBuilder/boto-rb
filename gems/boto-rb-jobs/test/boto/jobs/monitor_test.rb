# frozen_string_literal: true

require "test_helper"
require "stringio"

module Boto
  module Jobs
    class MonitorTest < Minitest::Test
      Record = Data.define(:job, :queue)
      Outcome = Data.define(:status, :record, :duration)

      class NoMask
        def filtered?(_name) = false
      end

      # A snapshot that answers each call with the next photo (the last one repeats); an Exception photo is raised.
      class FakeSnapshot
        attr_reader :calls

        def initialize(*photos)
          @photos = photos
          @calls = 0
        end

        def call(**)
          @calls += 1
          photo = @photos.size > 1 ? @photos.shift : @photos.first
          raise photo if photo.is_a?(Exception)

          photo
        end
      end

      def setup
        @output = StringIO.new
        @record = Record.new(job: "Report", queue: "default")
      end

      def outcome(status) = Outcome.new(status:, record: @record, duration: 0.1)

      def watched(snapshot: nil, panel_actions: true)
        Monitor.new(snapshot:, panel_actions:, output: @output).tap { it.watch(interval: 0.01, mask: NoMask.new) }
      end

      def test_without_telemetry_nothing_is_counted_or_read
        snapshot = FakeSnapshot.new({ at: "x" })
        monitor = Monitor.new(snapshot:)
        monitor.activate
        monitor.count(outcome(:completed))
        monitor.keep_fresh

        assert_equal 0, snapshot.calls
        assert_empty monitor.drain[:counts]
      end

      def test_a_process_that_runs_no_jobs_sends_no_key
        assert_nil watched.drain
      end

      def test_the_key_has_the_counts_the_slots_and_the_panel_flag
        monitor = watched
        monitor.activate(slots: -> { [{ queue: "default", slots: 5, busy: 2 }] })
        monitor.count(outcome(:completed))

        jobs = monitor.drain

        assert_equal [{ queue: "default", slots: 5, busy: 2 }], jobs[:slots]
        assert jobs[:panel_actions]
        assert_equal 1, jobs[:counts].first[:completed]
      end

      def test_the_manual_run_has_no_slots
        monitor = watched
        monitor.activate

        assert_equal [], monitor.drain[:slots]
      end

      def test_pending_counts_until_the_drain
        monitor = watched
        monitor.activate
        monitor.count(outcome(:failed))

        assert_predicate monitor, :pending?
        monitor.drain

        refute_predicate monitor, :pending?
      end

      def test_a_picture_goes_out_once
        monitor = watched(snapshot: FakeSnapshot.new({ at: "one" }))
        monitor.activate
        read_once(monitor)

        assert_equal({ at: "one" }, monitor.drain[:snapshot])
        assert_nil monitor.drain[:snapshot]
      end

      def test_a_failed_read_is_logged_by_its_class_and_sends_no_picture
        monitor = watched(snapshot: FakeSnapshot.new(RuntimeError.new("boom")))
        monitor.activate
        read_once(monitor)

        assert_includes @output.string, "snapshot failed: RuntimeError"
        assert_nil monitor.drain[:snapshot]
      end

      private

      # The keep-fresh loop is endless by design. One sleep lets it run its first read, which does not wait, and then
      # it stops at its own sleep.
      def read_once(monitor)
        Sync do |task|
          loop_task = task.async { monitor.keep_fresh }
          sleep 0.001
          loop_task.stop
        end
      end
    end
  end
end
