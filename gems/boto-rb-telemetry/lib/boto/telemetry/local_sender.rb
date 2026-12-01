# frozen_string_literal: true

module Boto
  module Telemetry
    # Hands the batches to a local transport on a timer: the gateway of the same process in development, or a
    # test sink. Like Sender, it runs one background thread (started after the fork) and stop sends the last batch.
    class LocalSender
      STOP_TIMEOUT = 5

      attr_reader :thread

      def initialize(interval:, transport:)
        @interval = interval
        @transport = transport
        @wakeup = Thread::Queue.new
        @lock = Thread::Mutex.new
        @stopping = false
        @thread = nil
      end

      def start(&build_batch)
        @build_batch = build_batch
        @thread = Thread.new { run }
        self
      end

      # Sends the last batch and waits (up to STOP_TIMEOUT) for the thread to end.
      def stop
        return if @thread.nil? || @stopping

        @stopping = true
        @wakeup << :stop
        @thread.join(STOP_TIMEOUT)
      end

      # Builds and hands over one batch now, on the caller's thread.
      def flush
        @lock.synchronize do
          batch = @build_batch.call
          @transport.call(batch) if batch
        end
      rescue StandardError
        # The loop must keep running; the next batch carries the data, so a failed one is not retried.
        nil
      end

      private

      def run
        until @stopping
          @wakeup.pop(timeout: @interval)
          flush unless @stopping
        end
        flush
      end
    end
  end
end
