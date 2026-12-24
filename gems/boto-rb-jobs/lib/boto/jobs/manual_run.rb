# frozen_string_literal: true

require "stringio"

module Boto
  module Jobs
    # Runs one job now, in this process, for `boto job run`. The record comes already held; a heartbeat keeps it. An
    # interrupt ends the run: a batch stops at the end of its chunk, another job is stopped at once and goes back to
    # the queue. A record lost to another process stops the run and writes nothing.
    class ManualRun
      POLL = 0.2
      JOIN_LIMIT = 5
      ALREADY_COMPLETED = :already_completed
      Result = Data.define(:status, :record, :error, :signal)

      # Keeps the batch's own decision: the Executor reports an already completed batch as completed.
      class Batches
        attr_reader :decision

        def initialize(runner)
          @runner = runner
        end

        def call(job, values, record) = @decision = @runner.call(job, values, record)
      end

      def initialize(pool:, queue:, registry:, interrupt: -> {}, heartbeat_every: Runner::HEARTBEAT,
                     output: StringIO.new, monitor: Monitor.new)
        @queue = queue
        @registry = registry
        @interrupt = interrupt
        @heartbeat_every = heartbeat_every
        @output = output
        @monitor = monitor
        @wakeups = Thread::Queue.new
        @batches = Batches.new(Batch::BatchRunner.new(pool:, clock: DatabaseClock.new(pool), stop: -> { signal }))
        @executor = Executor.new(queue:, registry:, output:, batches: @batches, monitor:)
      end

      def call(record)
        @record = record
        @batch = @registry.fetch(record.job)&.batch?
        @monitor.activate
        heartbeat = start_heartbeat
        Sync { |task| supervise(task) }
      ensure
        heartbeat&.stop(join: JOIN_LIMIT)
      end

      private

      def supervise(task)
        job = task.async { @executor.call(@record) }
        watch(job)
        finish(job.wait)
      end

      def start_heartbeat
        Heartbeat.new(queue: @queue, records: -> { [@record] }, wakeups: @wakeups, interval: @heartbeat_every,
                      output: @output).start
      end

      def watch(job)
        until job.finished?
          stop_if_lost(job)
          stop_if_interrupted(job)
          sleep(POLL) unless job.finished?
        end
      end

      def stop_if_lost(job)
        return unless lost?

        @lost = true
        job.stop
      end

      # A batch is not stopped here: its runner ends the chunk and releases the job itself.
      def stop_if_interrupted(job)
        return if @batch || job.finished? || signal.nil?

        @stopped = true
        job.stop
      end

      def finish(outcome)
        return result(:lost, nil) if @lost
        return released if @stopped

        result(status_of(outcome), outcome.error)
      end

      def released
        @queue.release(@record)
        result(:released, nil)
      end

      def status_of(outcome)
        return ALREADY_COMPLETED if @batches.decision == ALREADY_COMPLETED

        outcome.status
      end

      def result(status, error) = Result.new(status:, record: @record, error:, signal: @signal)

      def signal = @signal ||= @interrupt.call

      # Drains the heartbeat's messages: any lost record means another process owns the job now.
      def lost?
        messages = []
        messages << @wakeups.pop until @wakeups.empty?
        messages.any? { it.first == Heartbeat::LOST }
      end
    end
  end
end
