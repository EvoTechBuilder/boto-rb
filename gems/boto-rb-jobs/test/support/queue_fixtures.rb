# frozen_string_literal: true

# Queue helpers for the queue tests: a queue on a FixedClock that starts at START, and the row of a job read back
# as a Hash. Include it after JobDatabases::JobDatabaseTests, so its setup runs after the pool is open.
module QueueFixtures
  START = 1_000

  def setup
    super
    @clock = FixedClock.new(START)
    @queue = Boto::Jobs::Queue.new(@pool, clock: @clock)
  end

  def enqueue(job: "Report", queue: "default", **)
    @queue.enqueue(job: job, params: "{}", queue: queue, **)
  end

  def claim(jobs: %w[Report], queue: "default", limit: 10)
    @queue.claim(queue:, limit:, jobs:)
  end

  def row(id)
    columns, rows = @pool.select_with_columns(
      "SELECT * FROM boto_jobs WHERE id = #{@pool.dialect.placeholder(1)}", [id]
    )
    columns.map(&:to_s).zip(rows.first).to_h
  end
end
