# frozen_string_literal: true

module Boto
  class Job
    # Class-level declarations of a job. A subclass starts from a copy of its parent's settings.
    module Dsl
      NO_STEPS = [].freeze
      # A step in the job's list: its class, and whether a finished instance of it may start again.
      StepDeclaration = Data.define(:klass, :allow_start_if_complete)

      def queue(name = nil)
        return @queue || Job::DEFAULT_QUEUE if name.nil?
        raise ArgumentError, "queue must be a Symbol" unless name.is_a?(Symbol)

        @queue = name
      end

      def param(name, type, **) = job_params.declare(name, type, **)

      def retry_on(*targets, attempts:, wait: ErrorPolicy::DEFAULT_WAIT)
        @error_policy = error_policy.retry_on(*targets, attempts:, wait:)
      end

      def discard_on(*targets) = @error_policy = error_policy.discard_on(*targets)

      def step(klass, allow_start_if_complete: false)
        @steps = [*steps, StepDeclaration.new(klass:, allow_start_if_complete:)].freeze
      end

      def steps = @steps || NO_STEPS

      def batch? = steps.any?

      def validate!
        raise InvalidJob, "#{self} declares both perform and steps" if batch? && own_perform?
        raise InvalidJob, "#{self} needs a perform or at least one step" if !batch? && !own_perform?

        validate_steps!
        validate_schedule!
      end

      def job_params = @job_params ||= Params.new

      def error_policy = @error_policy ||= ErrorPolicy.new

      def inherited(subclass)
        super
        subclass.copy_settings_from(self)
      end

      protected

      def copy_settings_from(parent)
        @queue = parent.queue
        @job_params = parent.job_params.dup
        @error_policy = parent.error_policy
        @steps = parent.steps
      end

      private

      def own_perform? = instance_method(:perform).owner != Job

      def validate_steps!
        klasses = steps.map(&:klass)
        duplicated = klasses.find { |klass| klasses.count(klass) > 1 }
        raise InvalidJob, "#{self} declares #{duplicated} twice" if duplicated

        steps.each { validate_step!(it.klass) }
      end

      def validate_step!(klass)
        raise InvalidJob, "#{self}: a step must be a Step or a Tasklet" unless step_or_tasklet?(klass)

        klass.validate! if klass <= Job::Step
      end

      def step_or_tasklet?(klass) = klass.is_a?(Class) && (klass <= Job::Step || klass <= Job::Tasklet)
    end
  end
end
