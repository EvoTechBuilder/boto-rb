# frozen_string_literal: true

module Boto
  module Jobs
    # The reads behind `boto job list` and `status`: each row comes back as a Hash keyed by column name, unformatted.
    class History
      LIST_COLUMNS = %i[id job queue status attempts run_at finished_at].freeze
      DETAIL_COLUMNS = %i[id job queue status attempts deaths run_at started_at finished_at instance_id error_class
                          error_code error_location params].freeze
      INSTANCE_COLUMNS = %i[id job run status created_at finished_at].freeze
      STEP_COLUMNS = %i[name position status read_count filtered_count skipped_count written_count retry_count].freeze

      def initialize(pool)
        @pool = pool
      end

      # The newest first. Each filter adds one condition; the limit takes the last placeholder.
      def job_rows(status:, job:, limit:)
        conditions, binds = filters(status:, job:)
        where = conditions.empty? ? "" : " WHERE #{conditions.join(' AND ')}"
        rows(LIST_COLUMNS, "FROM boto_jobs#{where} ORDER BY id DESC LIMIT #{mark(binds.size + 1)}", [*binds, limit])
      end

      def job_row(id) = first(DETAIL_COLUMNS, "FROM boto_jobs WHERE id = #{mark(1)}", [id])

      def instance_row(id) = first(INSTANCE_COLUMNS, "FROM boto_job_instances WHERE id = #{mark(1)}", [id])

      def step_rows(instance_id, run)
        rows(STEP_COLUMNS, "FROM boto_job_steps WHERE instance_id = #{mark(1)} AND run = #{mark(2)} ORDER BY position",
             [instance_id, run])
      end

      private

      def filters(status:, job:)
        conditions = []
        binds = []
        if status
          conditions << "status = #{mark(binds.size + 1)}"
          binds << status
        end
        if job
          conditions << "job = #{mark(binds.size + 1)}"
          binds << job
        end
        [conditions, binds]
      end

      def first(columns, tail, binds) = rows(columns, tail, binds).first

      def rows(columns, tail, binds)
        names, values = @pool.select_with_columns("SELECT #{columns.join(', ')} #{tail}", binds)
        values.map { |row| names.map(&:to_sym).zip(row).to_h }
      end

      def mark(index) = Queue::Sql.mark(@pool, index)
    end
  end
end
