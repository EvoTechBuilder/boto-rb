# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The steps of an instance's run. Every write is guarded by the job's ownership (Ownership.guard).
      class StepRecords
        COUNTERS = %i[read_count filtered_count skipped_count written_count retry_count].freeze
        STATE = [*COUNTERS, :checkpoint].freeze
        FRESH_STATE = COUNTERS.to_h { [it, 0] }.merge(checkpoint: nil).freeze

        def initialize(pool, clock:)
          @pool = pool
          @clock = clock
        end

        def find(instance, name)
          read("SELECT #{StepRecord::SQL_COLUMNS} FROM boto_job_steps WHERE instance_id = #{mark(1)} " \
               "AND run = #{mark(2)} AND name = #{mark(3)}", [instance.id, instance.run, name])
        end

        # A step that exists resumes with its counters and checkpoint; restart: true starts it from nothing.
        def start(instance, record, name:, position:, restart: false)
          Ownership.guard(@pool, record) do
            step = find(instance, name)
            step ? resume(step, restart) : create(instance, name, position)
          end
        end

        # The counters are absolute: the caller passes their totals, not the increments.
        def save(step, record, checkpoint:, **counters)
          Ownership.guard(@pool, record) do
            write_state(step.id, step.to_h.slice(*COUNTERS).merge(checked(counters)).merge(checkpoint:))
            read_id(step.id)
          end
        end

        def complete(step, record)
          Ownership.guard(@pool, record) do
            @pool.execute("UPDATE boto_job_steps SET status = 'completed', finished_at = #{@clock.sql} " \
                          "WHERE id = #{mark(1)}", [step.id])
            read_id(step.id)
          end
        end

        def fail(step, record, error:)
          Ownership.guard(@pool, record) do
            @pool.execute(
              "UPDATE boto_job_steps SET status = 'failed', finished_at = #{@clock.sql}, error_class = #{mark(1)}, " \
              "error_code = #{mark(2)}, error_location = #{mark(3)} WHERE id = #{mark(4)}", [*error.binds, step.id]
            )
            read_id(step.id)
          end
        end

        private

        def resume(step, restart)
          @pool.execute(
            "UPDATE boto_job_steps SET status = 'running', started_at = #{@clock.sql}, finished_at = NULL, " \
            "error_class = NULL, error_code = NULL, error_location = NULL WHERE id = #{mark(1)}", [step.id]
          )
          write_state(step.id, restart ? FRESH_STATE : step.to_h.slice(*STATE))
          read_id(step.id)
        end

        def create(instance, name, position)
          @pool.execute(
            "INSERT INTO boto_job_steps (instance_id, run, name, position, status, started_at) " \
            "VALUES (#{mark(1)}, #{mark(2)}, #{mark(3)}, #{mark(4)}, 'running', #{@clock.sql})",
            [instance.id, instance.run, name, position]
          )
          find(instance, name)
        end

        def write_state(id, state)
          @pool.execute(
            "UPDATE boto_job_steps SET read_count = #{mark(1)}, filtered_count = #{mark(2)}, " \
            "skipped_count = #{mark(3)}, written_count = #{mark(4)}, retry_count = #{mark(5)}, " \
            "checkpoint = #{mark(6)} WHERE id = #{mark(7)}",
            [*COUNTERS.map { state.fetch(it) }, StepRecord.encode(state[:checkpoint]), id]
          )
        end

        def checked(counters)
          unknown = counters.keys - COUNTERS
          raise ArgumentError, "unknown counter: #{unknown.join(', ')}" unless unknown.empty?

          counters
        end

        def read_id(id)
          read("SELECT #{StepRecord::SQL_COLUMNS} FROM boto_job_steps WHERE id = #{mark(1)}", [id])
        end

        def read(sql, binds)
          columns, rows = @pool.select_with_columns(sql, binds)
          rows.first&.then { StepRecord.from_row(columns, it) }
        end

        def mark(index) = Queue::Sql.mark(@pool, index)
      end
    end
  end
end
