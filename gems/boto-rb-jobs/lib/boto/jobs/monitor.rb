# frozen_string_literal: true

module Boto
  module Jobs
    # What the jobs of one process tell the panel, in the `jobs` key of a telemetry batch. It counts only once the
    # telemetry watches it (watch), and the picture is taken in a fiber of the runner (keep_fresh), so the telemetry
    # thread only reads what is ready. Without a telemetry nothing is counted and nothing is read.
    class Monitor
      NO_SLOTS = -> { [] }
      SNAPSHOT_FAILED = "[boto] jobs: snapshot failed: %<error>s"

      def initialize(snapshot: nil, panel_actions: false, output: $stderr, counts: Counts.new)
        @snapshot = snapshot
        @panel_actions = panel_actions
        @output = output
        @counts = counts
        @mutex = Mutex.new
        @photo = nil
        @fresh = false
        @active = false
        @slots = NO_SLOTS
      end

      # The telemetry's interval and the filter of the param names. Until it is called, nothing is counted or read.
      def watch(interval:, mask:)
        @interval = interval
        @mask = mask
      end

      # Called by the process that runs jobs: the runner (with its slots) or the manual run (without them).
      def activate(slots: NO_SLOTS)
        @slots = slots
        @active = true
      end

      def count(outcome)
        return unless watching?

        @counts.add(outcome)
      end

      def pending? = !@counts.empty?

      # Runs in a fiber of the runner until it is stopped: a picture now, then one per interval.
      def keep_fresh
        return unless watching? && @snapshot

        loop do
          refresh
          sleep @interval
        end
      end

      # The `jobs` key of the batch, or nil when this process runs no jobs. A picture goes out once: a repeat is nil.
      def drain
        return nil unless @active

        { panel_actions: @panel_actions, counts: @counts.drain, slots: @slots.call, snapshot: take_fresh }
      end

      private

      def watching? = !@interval.nil?

      # A failed read leaves no picture for this interval; the next one tries again.
      def refresh
        photo = read_photo
        @mutex.synchronize do
          @photo = photo
          @fresh = !photo.nil?
        end
      end

      def read_photo
        @snapshot.call(mask: @mask)
      rescue StandardError => e
        @output.puts(format(SNAPSHOT_FAILED, error: e.class))
        nil
      end

      def take_fresh
        @mutex.synchronize do
          photo = @fresh ? @photo : nil
          @fresh = false
          photo
        end
      end
    end
  end
end
