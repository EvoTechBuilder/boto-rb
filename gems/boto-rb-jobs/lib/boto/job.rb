# frozen_string_literal: true

module Boto
  # A background job: typed params, a queue, error rules and an optional schedule. Its class methods enqueue it
  # (Enqueuing) and the queue runs it.
  class Job
    include ProjectApp
    # Storage is optional: its helpers reach jobs here when the gem loads first, else the :jobs plugin adds them.
    include Boto::Storage::Helpers if defined?(Boto::Storage::Helpers)

    extend Dsl
    extend ScheduleDsl
    extend Enqueuing

    DEFAULT_QUEUE = :default

    # Raised when the params given to a job do not match its declaration. Never a 422.
    # The message names the job, param and reason, never the received value.
    class InvalidParams < Jobs::Error
      def initialize(job, errors)
        details = errors.map { |error| "#{error[:param]} #{error[:message]}" }
        super("#{job}: #{details.join('; ')}")
      end
    end

    class << self
      # Runs the job now, in this process. A failed Result from perform raises Failed.
      def perform_now(**params)
        raise Jobs::Error, "#{name} runs by steps: use boto job run or the queue" if batch?

        run(job_params.coerce(params, job: name))
      end

      # Internal: performs the job with values already coerced. The queue's executor calls it too.
      def run(values)
        value = new.perform(**values)
        return value unless value.is_a?(Operation::Result) && value.failure?

        raise Failed, value.failure
      end
    end

    def perform(**)
      raise NotImplementedError, "#{self.class.name} must implement perform"
    end
  end
end
