# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The job counters of a period as the panel shows them: the points (same buckets as the charts), the totals
        # and the job classes. A job filter narrows the points and the totals only; the classes stay all.
        class JobsSummary
          MAX_CLASSES = 50

          def initialize(rows, job:, from:, to:, step:)
            @rows = rows
            @job = job
            @from = from
            @to = to
            @step = step
          end

          def call
            scoped = @job.nil? ? @rows : @rows.select { |row| row["job"] == @job }
            { "points" => points(scoped), "totals" => JobCounters.summary(JobCounters.total(scoped)),
              "jobs" => classes }
          end

          private

          def points(rows)
            charts = Charts.new(step: @step, from: @from, to: @to)
            grouped = rows.group_by { |row| charts.bucket_of(row["minute"]) }
            charts.bucket_starts.map { |start| point(start, JobCounters.total(grouped.fetch(start, []))) }
          end

          def point(start, total)
            { "at" => Queries.iso(Time.at(start)), "processed" => JobCounters.processed(total),
              "failed" => total["failed"] }
          end

          def classes
            @rows.group_by { |row| row["job"] }
                 .map { |job, found| class_row(job, JobCounters.summary(JobCounters.total(found))) }
                 .sort_by { |entry| [-entry["processed"], entry["job"]] }
                 .first(MAX_CLASSES)
          end

          def class_row(job, summary)
            { "job" => job }.merge(summary.slice("processed", "failed", "retried", "average_duration_ms"))
          end
        end
      end
    end
  end
end
