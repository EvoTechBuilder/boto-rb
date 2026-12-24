# frozen_string_literal: true

module Boto
  module Jobs
    # The job table as a queue. Workers claim due jobs and end them; every time comes from the database clock.
    class Queue
      CLAIMS = { postgres: PostgresClaim, sqlite: SqliteClaim }.freeze

      include Finishing

      def initialize(pool, clock: DatabaseClock.new(pool), tokens: -> { Owner.token })
        @pool = pool
        @clock = clock
        @tokens = tokens
      end

      def enqueue(...) = Enqueue.new(pool, clock).call(...)

      # A job this process holds from the start, for `boto job run`: no other claim can take it.
      def enqueue_running(job:, params:, queue:, again:)
        RunningEnqueue.new(pool, clock).call(job:, params:, queue:, again:, owner: @tokens.call)
      end

      # Whether the failed job went back to the queue; false when it is not failed (or does not exist).
      def retry_failed(id) = Requeue.new(pool, clock).call(id)

      # Whether the failed job was deleted; false when it is not failed, is a batch, or does not exist.
      def delete_failed(id, batch_jobs:) = DeleteFailed.new(pool).call(id, batch_jobs:)

      # The picked jobs, in the order they were picked. A new owner token per call: a second claim never takes them.
      def claim(queue:, limit:, jobs:)
        return [] if limit <= 0 || jobs.empty?

        records = CLAIMS.fetch(pool.dialect.name).new(pool, clock).call(queue:, limit:, jobs:, owner: @tokens.call)
        records.sort_by { [it.priority, it.run_at, it.id] }
      end

      def owned?(record)
        !pool.select_column("SELECT id FROM boto_jobs WHERE id = #{Sql.mark(pool, 1)} " \
                            "AND owner = #{Sql.mark(pool, 2)} AND status = 'running'", [record.id, record.owner]).empty?
      end

      # Refreshes the records still held by their owners; the others are the ones this process has lost.
      def heartbeat(records)
        return [] if records.empty?

        beat = "UPDATE boto_jobs SET heartbeat_at = #{clock.sql} WHERE status = 'running' AND #{owner_clauses(records)}"
        pool.execute(beat, records.flat_map { [it.id, it.owner] })
        held = pool.select("SELECT id, owner FROM boto_jobs WHERE status = 'running' " \
                           "AND id IN (#{Sql.marks(pool, 1, records.size)})", records.map(&:id)).to_h
        records.select { held[it.id] == it.owner }
      end

      private

      attr_reader :pool, :clock

      def owner_clauses(records)
        records.each_index.map do |index|
          "(id = #{Sql.mark(pool, (2 * index) + 1)} AND owner = #{Sql.mark(pool, (2 * index) + 2)})"
        end.join(" OR ")
      end
    end
  end
end
