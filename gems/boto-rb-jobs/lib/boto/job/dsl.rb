# frozen_string_literal: true

module Boto
  class Job
    # Class-level declarations of a job. A subclass starts from a copy of its parent's settings.
    module Dsl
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
      end
    end
  end
end
