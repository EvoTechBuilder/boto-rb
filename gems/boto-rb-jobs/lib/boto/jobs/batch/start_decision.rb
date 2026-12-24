# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The rules for a job that starts a batch whose instance may already exist. Pure: the database is asked only
      # through the block, and only when the instance belongs to another job that still runs.
      module StartDecision
        module_function

        def call(job_id:, status:, record_id:, again:)
          return same_job(status) if job_id == record_id
          return :already_running if status == Instance::RUNNING && yield
          return again ? :run : :already_completed if status == Instance::COMPLETED

          again ? :run : :resume
        end

        # The job that wrote the instance is back: it resumes, and only a completed instance is left alone.
        def same_job(status)
          status == Instance::COMPLETED ? :already_completed : :resume
        end
      end
    end
  end
end
