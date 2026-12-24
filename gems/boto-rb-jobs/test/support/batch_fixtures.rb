# frozen_string_literal: true

require "json"

# Batch helpers for the batch tests: a job claimed from the queue, and an instance started for it. Include it after
# QueueFixtures, so its setup runs after the pool and the queue are open.
module BatchFixtures
  IDENTIFYING = { "day" => "2026-12-24", "store" => 7 }.freeze

  def batch_record(job: "Report")
    enqueue(job:)
    claim(jobs: [job], limit: 1).first
  end

  def start_instance(record = batch_record, identifying: IDENTIFYING)
    instances.start(record, identifying:, params: JSON.generate(identifying))
  end

  def instances = @instances ||= Boto::Jobs::Batch::Instances.new(@pool, clock: @clock)

  def steps = @steps ||= Boto::Jobs::Batch::StepRecords.new(@pool, clock: @clock)

  def count_rows(table)
    @pool.select_column("SELECT COUNT(*) FROM #{table}").first
  end
end
