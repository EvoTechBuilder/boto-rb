# frozen_string_literal: true

module Boto
  class Job
    # Test helpers for the jobs of a project. A test class includes it: before each test the job tables of the booted
    # projects are created and emptied, outside any transaction, so no test sees another test's jobs and a rollback
    # never takes the tables away. Nothing here needs Minitest; the hook is the method Minitest calls before setup.
    module Testing
      # A job that keeps enqueueing itself stops here, with this error, instead of running forever.
      MAX_RUNS = 1000
      RUN_LIMIT_MESSAGE = "run_jobs ran more than %<limit>d jobs: a job that enqueues itself forever?"

      class RunLimit < Boto::Jobs::Error; end
      class ScheduleError < Boto::Jobs::Error; end

      def before_setup
        super if defined?(super)
        Reset.call
      end

      # The queued jobs in the order they run, waiting ones included. Given a job class, only its jobs.
      def enqueued_jobs(job = nil) = Queued.call(job)

      # Runs the ready jobs, and the ones they enqueue, until none is ready. Returns how many ran. A failed job raises
      # its original error; a retry or a discard follows the job's rules.
      def run_jobs(job = nil) = Drain.new(job).call

      # Enqueues the run of the job's schedule at the time given, with the params its block builds for that time.
      # Returns the job's id, or nil when that slot was already taken.
      def travel_schedule(job, to:) = ScheduleTravel.new(job, to:).call
    end
  end
end
