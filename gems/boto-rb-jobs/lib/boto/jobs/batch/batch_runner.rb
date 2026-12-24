# frozen_string_literal: true

require "json"

module Boto
  module Jobs
    module Batch
      # Runs the steps of a batch job in order, for one instance: a step that completed is skipped, and a step that
      # stopped resumes from its checkpoint. The instance stays running until its last step completes.
      class BatchRunner
        RUNNABLE = %i[run resume].freeze
        STEP_DONE = "completed"
        # The errors that end a step or an instance as failed: the same ones the Executor counts as the job's.
        FAILURES = [ScriptError, StandardError, SystemStackError].freeze

        Context = Data.define(:record, :values, :instance)

        def initialize(pool:, clock:, stop: -> { false }, sleeper: ->(seconds) { sleep(seconds) })
          @pool = pool
          @stop = stop
          @sleeper = sleeper
          @instances = Instances.new(pool, clock:)
          @steps = StepRecords.new(pool, clock:)
        end

        # Returns :completed, :stopped (the instance keeps running), :already_completed or :already_running.
        def call(job, values, record)
          start = start_instance(job, values, record)
          return start.decision unless RUNNABLE.include?(start.decision)

          run_steps(job, Context.new(record:, values:, instance: start.instance))
        end

        private

        def start_instance(job, values, record)
          @instances.start(record, identifying: job.job_params.identifying(values),
                                   params: JSON.generate(job.job_params.dump(values)))
        end

        # The stop is asked before each step, so the last step is never stopped: after it there is nothing left to stop.
        def run_steps(job, context)
          job.steps.each_with_index do |declaration, position|
            return :stopped if @stop.call || run_step(declaration, position, context) == :stopped
          end
          @instances.complete(context.instance, context.record)
          :completed
        rescue OwnershipLost
          raise
        rescue *FAILURES => e
          record_failure { @instances.fail(context.instance, context.record) }
          raise e
        end

        def run_step(declaration, position, context)
          name = declaration.klass.name
          previous = @steps.find(context.instance, name)
          return :finished if skip?(declaration, previous)

          restart = previous&.status == STEP_DONE
          step = @steps.start(context.instance, context.record, name:, position:, restart:)
          perform_step(declaration.klass, step, context)
        rescue OwnershipLost
          raise
        rescue *FAILURES => e
          record_failure { @steps.fail(step, context.record, error: ErrorInfo.from(e)) } if step
          raise e
        end

        def skip?(declaration, previous)
          previous&.status == STEP_DONE && !declaration.allow_start_if_complete
        end

        def perform_step(klass, step, context)
          return perform_tasklet(klass, step, context) unless klass <= Boto::Job::Step

          result = ChunkRunner.new(pool: @pool, steps: @steps, record: context.record, params: context.values,
                                   stop: @stop, sleeper: @sleeper).call(klass, step)
          return :stopped if result.status == :stopped

          @steps.complete(result.step, context.record)
          :finished
        end

        def perform_tasklet(klass, step, context)
          value = klass.new(context.values).call
          raise Boto::Job::Failed, value.failure if failed?(value)

          @steps.complete(step, context.record)
          :finished
        end

        def failed?(value) = value.is_a?(Boto::Operation::Result) && value.failure?

        # The failure of a step or of the instance is written first; the error that goes up is the original one. Only a
        # lost ownership replaces it, because the write it guards would be taken as done.
        def record_failure
          yield
        rescue OwnershipLost
          raise
        rescue *FAILURES
          nil
        end
      end
    end
  end
end
