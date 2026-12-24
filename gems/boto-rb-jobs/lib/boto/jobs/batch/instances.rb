# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The identity and the resume point of a batch: one instance per job and params, and the run that writes its
      # steps.
      # Every write is guarded by the job's ownership (Ownership.guard).
      class Instances
        ALREADY = %i[already_completed already_running].freeze

        def initialize(pool, clock:)
          @pool = pool
          @rows = InstanceRows.new(pool, clock)
        end

        def start(record, identifying:, params:)
          Ownership.guard(@pool, record) do
            digest = Digest.call(identifying)
            inserted = @rows.create?(record, digest, params)
            row = @rows.locked(record.job, digest)
            decision = inserted ? :run : decide(record, row)
            Start.new(decision:, instance: take(decision, row, record, params, inserted))
          end
        end

        def complete(instance, record) = finish(instance, record, Instance::COMPLETED)

        def fail(instance, record) = finish(instance, record, Instance::FAILED)

        private

        def decide(record, row)
          StartDecision.call(job_id: row.job_id, status: row.status, record_id: record.id, again: record.again) do
            @rows.owner_alive?(row.job_id)
          end
        end

        # Moves the instance to the job's run and points the job at it. An instance held by another job is left alone.
        def take(decision, row, record, params, inserted)
          return row if ALREADY.include?(decision)

          instance = row.with(run: next_run(decision, row, inserted), job_id: record.id, status: Instance::RUNNING)
          @rows.write_run(instance, params)
          @rows.link(record, instance.id)
          instance
        end

        # A new run only when an earlier one ended; a row created just now is already run 1.
        def next_run(decision, row, inserted)
          decision == :run && !inserted ? row.run + 1 : row.run
        end

        def finish(instance, record, status)
          Ownership.guard(@pool, record) do
            updated = @rows.finish?(instance, record, status)
            raise OwnershipLost, "instance #{instance.id} is no longer run by job #{record.id}" unless updated
          end
          instance.with(status:)
        end
      end
    end
  end
end
