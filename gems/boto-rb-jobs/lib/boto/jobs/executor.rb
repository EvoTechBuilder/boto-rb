# frozen_string_literal: true

require "json"

module Boto
  module Jobs
    # Runs one job the queue handed out and decides how it ends. A write refused by the owner check means another
    # process took the job over: the outcome is :lost and nothing else is written. Errors from the writes go up.
    class Executor
      MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      PERFORMED = [nil, nil].freeze
      DECISION = Boto::Job::ErrorPolicy::Decision
      RELEASE = DECISION.new(action: :release, wait: 0)
      ALREADY_RUNNING = DECISION.new(action: :already_running, wait: 0)
      LOST = DECISION.new(action: :lost, wait: 0)
      STATUS = {
        nil => :completed, retry: :retried, discard: :discarded, fail: :failed, release: :released,
        already_running: :already_running
      }.freeze
      # What each end of a batch writes: nil completes the job, as a job without steps does.
      BATCH_ENDS = {
        completed: nil, already_completed: nil, already_running: ALREADY_RUNNING, stopped: RELEASE
      }.freeze

      # on_error gets the original error of each run that failed, before the policy turns it into a status.
      # monitor counts each outcome for the panel; nil counts nothing.
      def initialize(queue:, registry:, output: $stderr, clock: MONOTONIC_CLOCK, batches: nil, on_error: nil,
                     monitor: nil)
        @queue = queue
        @registry = registry
        @clock = clock
        @batches = batches
        @on_error = on_error
        @monitor = monitor
        @report = Report.new(output)
      end

      def call(record)
        started = @clock.call
        error, decision = attempt(record)
        @on_error&.call(error) if error
        duration = @clock.call - started
        info = error && ErrorInfo.from(error)
        outcome = Outcome.new(status: settle(record, info, decision), record:, duration:, error: info)
        @report.call(outcome, wait: decision&.wait) unless outcome.status == :completed
        @monitor&.count(outcome)
        outcome
      end

      private

      def job_for(record) = @registry.fetch(record.job) || raise(UnknownJob, record.job)

      # A job that no longer exists, or params that no longer fit it, fail at once: the retry and discard rules are
      # for the job's own errors. The `else` keeps perform outside this rescue.
      def attempt(record)
        job = job_for(record)
        values = job.job_params.load(JSON.parse(record.params), job: record.job)
      rescue UnknownJob, Boto::Job::InvalidParams, JSON::ParserError => e
        [e, Boto::Job::ErrorPolicy::FAIL]
      else
        perform(job, values, record)
      end

      # An endless recursion is a job's error too, but SystemStackError is not a StandardError.
      def perform(job, values, record)
        return perform_batch(job, values, record) if job.batch?

        job.run(values)
        PERFORMED
      rescue OwnershipLost
        [nil, LOST]
      rescue ScriptError, StandardError, SystemStackError => e
        [e, job.error_policy.decide(e, attempt: record.attempts)]
      end

      def perform_batch(job, values, record)
        raise Boto::Jobs::Error, "#{job.name} runs by steps, and this executor has no batch runner" unless @batches

        [nil, BATCH_ENDS.fetch(@batches.call(job, values, record))]
      end

      def settle(record, info, decision)
        return :lost unless write(record, info, decision)

        STATUS.fetch(decision&.action)
      end

      def write(record, info, decision)
        case decision&.action
        when nil, :already_running then @queue.complete(record)
        when :release then @queue.release(record)
        when :retry then @queue.retry_later(record, wait: decision.wait, error: info)
        when :discard then @queue.discard(record, error: info)
        when :fail then @queue.fail(record, error: info)
        when :lost then false
        end
      end
    end
  end
end
