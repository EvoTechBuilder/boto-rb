# frozen_string_literal: true

module Boto
  module Jobs
    # Refreshes the jobs this process holds. It runs in a thread, not a fiber: a job that computes for minutes without
    # IO would hold the reactor, and no beat would reach the database. The records that did not come back are lost; the
    # thread only tells the loop, which interrupts them.
    class Heartbeat
      LOST = :lost

      def initialize(queue:, records:, wakeups:, interval:, output:)
        @queue = queue
        @records = records
        @wakeups = wakeups
        @interval = interval
        @output = output
        @signals = Thread::Queue.new
      end

      def start
        @thread = Thread.new { beat_until_stopped }
        self
      end

      # Its own wait: the stop signal ends it at once, without waiting out the interval.
      def stop(join:)
        @signals.push(:stop)
        @thread&.join(join)
        nil
      end

      private

      def beat_until_stopped
        beat while @signals.pop(timeout: @interval).nil?
      end

      def beat
        records = @records.call
        return if records.empty?

        lost = records - @queue.heartbeat(records)
        @wakeups.push([LOST, lost]) unless lost.empty?
      rescue StandardError => e
        @output.puts("[boto] jobs: heartbeat failed: #{e.class}")
      end
    end
  end
end
