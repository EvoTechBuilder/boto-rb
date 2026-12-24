# frozen_string_literal: true

module Boto
  module Jobs
    module Batch
      # The statements on boto_job_instances (and the job's instance_id). Each takes its binds in placeholder order.
      class InstanceRows
        COLUMNS = Instance::COLUMNS.join(", ")
        ALIVE = %w[queued running].freeze

        def initialize(pool, clock)
          @pool = pool
          @clock = clock
        end

        # Whether the row was created: a conflict on (job, params_digest) leaves the existing row alone.
        def create?(record, digest, params)
          @pool.execute(
            "INSERT INTO boto_job_instances (job, params_digest, params, run, status, job_id, created_at) " \
            "VALUES (#{mark(1)}, #{mark(2)}, #{mark(3)}, 1, 'running', #{mark(4)}, #{@clock.sql}) " \
            "ON CONFLICT (job, params_digest) DO NOTHING", [record.job, digest, params, record.id]
          ) == 1
        end

        def locked(job, digest)
          columns, rows = @pool.select_with_columns(
            "SELECT #{COLUMNS} FROM boto_job_instances WHERE job = #{mark(1)} AND params_digest = #{mark(2)}" \
            "#{Lock.suffix(@pool)}", [job, digest]
          )
          Instance.from_row(columns, rows.first)
        end

        def owner_alive?(job_id)
          status = @pool.select_column("SELECT status FROM boto_jobs WHERE id = #{mark(1)}", [job_id]).first
          ALIVE.include?(status)
        end

        def write_run(instance, params)
          @pool.execute(
            "UPDATE boto_job_instances SET run = #{mark(1)}, job_id = #{mark(2)}, status = 'running', " \
            "finished_at = NULL, params = #{mark(3)} WHERE id = #{mark(4)}",
            [instance.run, instance.job_id, params, instance.id]
          )
        end

        # Whether the instance was ended: the run and the job must still be the ones that started it.
        def finish?(instance, record, status)
          @pool.execute(
            "UPDATE boto_job_instances SET status = #{mark(1)}, finished_at = #{@clock.sql} " \
            "WHERE id = #{mark(2)} AND run = #{mark(3)} AND job_id = #{mark(4)}",
            [status, instance.id, instance.run, record.id]
          ) == 1
        end

        def link(record, instance_id)
          @pool.execute("UPDATE boto_jobs SET instance_id = #{mark(1)} WHERE id = #{mark(2)}", [instance_id, record.id])
        end

        private

        def mark(index) = Queue::Sql.mark(@pool, index)
      end
    end
  end
end
