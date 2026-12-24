# frozen_string_literal: true

require "json"

module Boto
  class Job
    # perform_later enqueues a job in the project's queue; set picks the options of one enqueue. The queue sits in the
    # project's database, so an enqueue inside a repository transaction is part of it.
    module Enqueuing
      DEFAULT_PRIORITY = 0
      NO_WAIT = 0
      NO_PLUGIN_MESSAGE = "jobs: add plugin.use :jobs to the project's config/plugins.rb"
      BOTH_WAITS_MESSAGE = "give wait or wait_until, not both"
      UNDECLARED_QUEUE_MESSAGE = "queue must be one of the queues: declared by the :jobs plugin"
      AGAIN_BOOLEAN_MESSAGE = "again must be true or false"
      AGAIN_BATCH_MESSAGE = "again only applies to a job with steps"

      # The options of one enqueue, from set. Immutable: each set makes a new one.
      Pending = Data.define(:job, :queue, :priority, :wait, :run_at, :again) do
        def perform_later(**params) = job.enqueue_now(params, queue:, priority:, wait:, run_at:, again:)
      end

      def perform_later(**params)
        enqueue_now(params, queue:, priority: DEFAULT_PRIORITY, wait: NO_WAIT, run_at: nil)
      end

      def set(wait: nil, wait_until: nil, queue: nil, priority: nil, again: false)
        raise ArgumentError, BOTH_WAITS_MESSAGE unless wait.nil? || wait_until.nil?

        Pending.new(job: self, queue: queue_for(queue), priority: priority_for(priority),
                    wait: wait_for(wait), run_at: run_at_for(wait_until), again: again_for(again))
      end

      # Internal: perform_later, Pending and the scheduler end here. The params are coerced before anything is written.
      def enqueue_now(params, queue:, priority:, wait:, run_at:, scheduled_for: nil, again: false)
        values = job_params.coerce(params, job: name)
        queue_plugin.queue.enqueue(job: name, params: JSON.generate(job_params.dump(values)), queue: queue.to_s,
                                   priority:, wait:, run_at:, scheduled_for:, again:)
      end

      private

      def queue_for(name)
        return queue if name.nil?
        raise ArgumentError, UNDECLARED_QUEUE_MESSAGE unless queue_plugin.queues.key?(name)

        name
      end

      def priority_for(priority)
        return DEFAULT_PRIORITY if priority.nil?
        raise ArgumentError, "priority must be an Integer" unless priority.is_a?(Integer)

        priority
      end

      # A job with steps may run again: each run after the first is a new run of its instance (see BatchRunner).
      def again_for(again)
        raise ArgumentError, AGAIN_BOOLEAN_MESSAGE unless [true, false].include?(again)
        raise ArgumentError, AGAIN_BATCH_MESSAGE if again && !batch?

        again
      end

      def wait_for(wait)
        return NO_WAIT if wait.nil?
        raise ArgumentError, "wait must be a finite number >= 0" unless wait.is_a?(Numeric) && wait.finite? && wait >= 0

        wait
      end

      # Whole seconds, rounded up: the job never runs before the time it was given.
      def run_at_for(wait_until)
        return if wait_until.nil?
        raise ArgumentError, "wait_until must respond to to_time" unless wait_until.respond_to?(:to_time)

        wait_until.to_time.ceil.to_i
      end

      def queue_plugin
        plugin = project_app.plugin(:jobs)
        raise Boto::Jobs::Error, NO_PLUGIN_MESSAGE unless plugin

        plugin
      end
    end
  end
end
