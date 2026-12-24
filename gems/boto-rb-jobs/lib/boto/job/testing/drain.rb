# frozen_string_literal: true

require "stringio"

module Boto
  class Job
    module Testing
      # Runs the ready jobs through the Executor the queue uses, pass after pass, until a pass finds none. The failures
      # of a pass are raised once it ends, as the original errors; the other jobs of the pass still run.
      class Drain
        def initialize(job)
          @job = job
          @errors = []
          @failures = []
        end

        def call
          runs = 0
          loop do
            ran = Projects.all.sum { run_project(it) }
            raise @failures.first unless @failures.empty?
            return runs if ran.zero?

            runs += ran
            raise RunLimit, format(RUN_LIMIT_MESSAGE, limit: MAX_RUNS) if runs > MAX_RUNS
          end
        end

        private

        def run_project(project)
          names = job_names(project)
          return 0 if names.empty?

          executor = executor_for(project)
          project.plugin.queues.keys.sum { run_queue(project, executor, it, names) }
        end

        def run_queue(project, executor, queue, names)
          records = project.plugin.queue.claim(queue: queue.to_s, limit: MAX_RUNS, jobs: names)
          records.sum { run(executor, it) }
        end

        def run(executor, record)
          outcome = executor.call(record)
          @failures << @errors.last if outcome.status == :failed
          1
        end

        def job_names(project)
          return [@job.name] if @job

          project.plugin.registry.jobs.map(&:name)
        end

        # Each run gets the original error of a failure through on_error: the outcome keeps only its ErrorInfo.
        def executor_for(project)
          pool = project.pool
          Boto::Jobs::Executor.new(
            queue: project.plugin.queue, registry: project.plugin.registry, output: StringIO.new,
            batches: Boto::Jobs::Batch::BatchRunner.new(pool:, clock: Boto::Jobs::DatabaseClock.new(pool)),
            on_error: ->(error) { @errors << error }
          )
        end
      end
    end
  end
end
