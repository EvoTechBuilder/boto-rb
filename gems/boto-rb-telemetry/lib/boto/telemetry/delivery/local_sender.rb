# frozen_string_literal: true

module Boto
  module Telemetry
    module Delivery
      # Hands the batches to a local transport on a timer: the gateway of the same process in development, or a
      # test sink. Like Sender, it runs one background thread (started after the fork) and stop sends the last batch.
      class LocalSender
        STOP_TIMEOUT = 5
        FAILED_MESSAGE = "boto telemetry: a batch was not delivered (%<error>s: %<message>s)"

        attr_reader :interval, :thread

        def initialize(interval:, transport:, err: $stderr)
          @interval = interval
          @transport = transport
          @err = err
          @last_failure = nil
          @wakeup = Thread::Queue.new
          @lock = Thread::Mutex.new
          @stopping = false
          @thread = nil
        end

        def start(on_actions: nil, &build_batch)
          @build_batch = build_batch
          @on_actions = on_actions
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
          actions = @lock.synchronize { send_batch }
          Reply.hand_over(actions, on_actions: @on_actions, err: @err)
        rescue StandardError => e
          # The loop must keep running; the next batch carries the data, so a failed one is not retried.
          report(e)
        end

        private

        # The transport answers with the reply already parsed (a Hash), or nil.
        def send_batch
          batch = @build_batch.call
          return unless batch

          Reply.from_hash(@transport.call(batch))
        end

        # A batch the receiver refuses (an invalid one, say) would otherwise vanish; each distinct failure is told once.
        def report(error)
          failure = [error.class, error.message]
          return if failure == @last_failure

          @last_failure = failure
          @err.puts format(FAILED_MESSAGE, error: error.class, message: error.message)
        end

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
end
