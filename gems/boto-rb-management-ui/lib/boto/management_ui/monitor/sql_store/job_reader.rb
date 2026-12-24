# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # The reads of the jobs. The sums are made by the database; the snapshot comes back from its JSON text.
        class JobReader
          COUNTS = :boto_monitor_job_counts
          SLOTS = :boto_monitor_job_slots
          SERVICES = :boto_monitor_jobs
          COUNTERS = %i[completed failed retried discarded].freeze
          DURATION = :duration_ms
          # SQLite stores a boolean as 0 or 1; Postgres gives true or false.
          TRUE_VALUES = [true, 1].freeze

          def initialize(database, reader)
            @database = database
            @reader = reader
            @dialect = database.dialect
          end

          def counts(service, from, to)
            minute = quote(:minute)
            keys = [minute, quote(:job), quote(:queue)].join(", ")
            sql = "SELECT #{keys}, #{sums(COUNTERS + [DURATION])} FROM #{quote(COUNTS)} " \
                  "WHERE #{quote(:service)} = #{placeholder(1)} AND #{minute} >= #{placeholder(2)} " \
                  "AND #{minute} < #{placeholder(3)} GROUP BY #{keys} ORDER BY #{keys}"
            @reader.rows(sql, [service, from, to]).map { |row| count_row(row) }
          end

          def slots(service, since)
            queue = quote(:queue)
            sql = "SELECT #{queue}, #{sums(%i[slots busy])} FROM #{quote(SLOTS)} " \
                  "WHERE #{quote(:service)} = #{placeholder(1)} AND #{quote(:last_seen_at)} >= #{placeholder(2)} " \
                  "GROUP BY #{queue} ORDER BY #{queue}"
            @reader.rows(sql, [service, since]).map do |row|
              { "queue" => row[:queue], "slots" => row[:slots], "busy" => row[:busy] }
            end
          end

          def snapshot(service)
            row = service_row(service, "snapshot_at, snapshot")
            return nil unless row && row[:snapshot]

            JSON.parse(row[:snapshot]).merge("at" => row[:snapshot_at])
          end

          def panel_actions?(service)
            row = service_row(service, "panel_actions")
            row ? TRUE_VALUES.include?(row[:panel_actions]) : false
          end

          def jobs?(service)
            @reader.rows("SELECT #{quote(:service)} FROM #{quote(SERVICES)} WHERE #{quote(:service)} = " \
                         "#{placeholder(1)} LIMIT 1", [service]).any?
          end

          private

          def count_row(row)
            { "minute" => row[:minute], "job" => row[:job], "queue" => row[:queue] }
              .merge((COUNTERS + [DURATION]).to_h { |counter| [counter.to_s, row[counter]] })
          end

          # Integer counters come back as BIGINT, so Postgres does not hand them out as BigDecimal.
          def sums(columns)
            columns.map do |column|
              total = column == DURATION ? "SUM(#{quote(column)})" : "CAST(SUM(#{quote(column)}) AS BIGINT)"
              "#{total} AS #{quote(column)}"
            end.join(", ")
          end

          def service_row(service, columns)
            @reader.rows("SELECT #{columns} FROM #{quote(SERVICES)} WHERE #{quote(:service)} = #{placeholder(1)}",
                         [service]).first
          end

          def quote(name) = @dialect.quote(name)

          def placeholder(index) = @dialect.placeholder(index)
        end
      end
    end
  end
end
