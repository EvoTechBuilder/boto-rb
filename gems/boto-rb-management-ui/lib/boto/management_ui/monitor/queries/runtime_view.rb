# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # Runtime rows: one per instance, process and minute. The store already adds up cpu and gc_count within a
        # minute, so CPU is the minute's CPU time over 60 seconds (cores) and GC is the minute's collections.
        # Each instance is read at its latest complete minute, because the current minute is still filling up.
        # Memory of a cgroup container counts once per instance, because every process reports the same container.
        module RuntimeView
          CGROUP = "cgroup"
          SECONDS_PER_MINUTE = 60

          module_function

          def current(rows, current_minute)
            rows.group_by { |row| row["instance"] }
                .flat_map { |_instance, group| reference_rows(group, current_minute) }
          end

          def reference_rows(rows, current_minute)
            complete = rows.select { |row| row["minute"].to_i < current_minute }
            last_minute(complete.empty? ? rows : complete)
          end

          def last_minute(rows)
            latest = rows.map { |row| row["minute"].to_i }.max
            rows.select { |row| row["minute"].to_i == latest }
          end

          def minute_totals(rows)
            rows.group_by { |row| row["minute"].to_i }.values.map { |group| totals(group) }
          end

          def totals(rows)
            instances = rows.group_by { |row| row["instance"] }.values
            {
              "cores" => rows.sum(0.0) { |row| row["cpu"].to_f } / SECONDS_PER_MINUTE,
              "cpu_limit" => total(instances.map { |group| max_of(group, "cpu_limit") }),
              "memory" => instances.sum { |group| memory_of(group) },
              "memory_limit" => total(instances.map { |group| max_of(group, "memory_limit") })
            }
          end

          def instance_view(rows, info, current_minute)
            reference = reference_rows(rows, current_minute)
            totals(reference).merge(
              "instance" => info["instance"], "workers" => reference.map { |row| row["process"] }.uniq.size,
              "gc_per_minute" => gc_per_minute(reference), "pool" => info.dig("runtime", "pool"),
              "in_flight" => info["in_flight"], "started_at" => Queries.iso(info["started_at"]),
              "last_batch_at" => Queries.iso(info["last_seen"])
            )
          end

          def total(values)
            known = values.compact
            known.empty? ? nil : known.sum
          end

          def max_of(group, key)
            group.filter_map { |row| row[key] }.max
          end

          def memory_of(group)
            return max_of(group, "memory").to_i if group.any? { |row| row["memory_source"] == CGROUP }

            group.sum { |row| row["memory"].to_i }
          end

          # The rows are one minute: their gc_count values are that minute's collections, summed over processes.
          def gc_per_minute(rows)
            values = rows.filter_map { |row| row["gc_count"] }
            values.empty? ? nil : values.sum
          end
        end
      end
    end
  end
end
