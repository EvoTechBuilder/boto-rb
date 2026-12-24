# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Turns database rows into the hashes the Store interface returns, the same shape MemoryStore gives.
        module Rows
          RUNTIME_COLUMNS = %w[cpu memory memory_limit cpu_limit memory_source gc_count dropped].freeze
          TRACE_COLUMNS = %i[trace_id parent_id verb route path status duration reason].freeze
          N_PLUS_ONE_COLUMNS = %i[fingerprint verb route sql count max_repeats trace_id].freeze

          module_function

          def iso(time)
            time.getutc.iso8601
          end

          def series(row)
            labels = BatchSchema::SERIES_LABELS.fetch(row[:kind]).to_h { |label| [label, row[label.to_sym]] }
            { "minute" => row[:minute], "kind" => row[:kind] }.merge(
              labels, "count" => row[:count], "sum" => row[:sum], "buckets" => JSON.parse(row[:buckets])
            )
          end

          # Only browser errors have "browsers", as in MemoryStore.
          def error(row)
            entry = {
              "fingerprint" => row[:fingerprint], "class" => row[:class_name], "message" => row[:message],
              "location" => row[:location], "verb" => row[:verb], "route" => row[:route], "count" => row[:count],
              "first_at" => iso(row[:first_at]), "last_at" => iso(row[:last_at]),
              "backtrace" => JSON.parse(row[:backtrace]), "trace_id" => row[:trace_id], "source" => row[:source]
            }
            row[:browsers] ? entry.merge("browsers" => JSON.parse(row[:browsers])) : entry
          end

          def n_plus_one(row)
            row.slice(*N_PLUS_ONE_COLUMNS).transform_keys(&:to_s).merge(
              "first_at" => iso(row[:first_at]), "last_at" => iso(row[:last_at])
            )
          end

          def trace(row)
            row.slice(*TRACE_COLUMNS).transform_keys(&:to_s).merge(
              "started_at" => iso(row[:started_at]), "spans" => JSON.parse(row[:spans])
            )
          end

          def instance(row, runtime)
            { "instance" => row[:instance], "started_at" => row[:started_at], "last_seen" => row[:last_seen_at],
              "process" => row[:process],
              "in_flight" => row[:in_flight], "streams_open" => row[:streams_open], "runtime" => runtime }
          end

          # The rows of a minute and route are summed here: the same key can have one row per gateway worker.
          def streams(rows)
            rows.group_by { |row| [row[:minute], row[:route]] }.map do |(minute, route), group|
              { "minute" => minute, "route" => route }.merge(StreamPoint.total(group.map { |row| stream_point(row) }))
            end
          end

          def stream_point(row)
            BatchSchema::STREAM_COUNTERS.to_h { |key| [key, row[key.to_sym]] }.merge(
              "rejected" => JSON.parse(row[:rejected]), "closed" => JSON.parse(row[:closed]),
              "duration" => { "count" => row[:duration_count], "sum" => row[:duration_sum],
                              "buckets" => JSON.parse(row[:duration_buckets]) }
            )
          end

          def stream_columns(point)
            BatchSchema::STREAM_COUNTERS.to_h { |key| [key.to_sym, point[key]] }.merge(
              rejected: JSON.generate(point["rejected"]), closed: JSON.generate(point["closed"]),
              duration_count: point["duration"]["count"], duration_sum: point["duration"]["sum"],
              duration_buckets: JSON.generate(point["duration"]["buckets"])
            )
          end

          def runtime_series(row)
            { "minute" => row[:minute], "instance" => row[:instance], "process" => row[:process],
              "in_flight" => row[:in_flight] }.merge(runtime(row))
          end

          def runtime(row)
            pool = pool_of(row)
            RUNTIME_COLUMNS.to_h { |column| [column, row[column.to_sym]] }.merge("pool" => pool)
          end

          def job_action(row)
            { "id" => row[:id], "job_id" => row[:job_id], "action" => row[:action], "user" => row[:requested_by],
              "status" => row[:status], "created_at" => row[:created_at] }
          end

          def pool_of(row)
            return nil if row[:pool_size].nil? && row[:pool_in_use].nil?

            { "size" => row[:pool_size], "in_use" => row[:pool_in_use] }
          end
        end
      end
    end
  end
end
