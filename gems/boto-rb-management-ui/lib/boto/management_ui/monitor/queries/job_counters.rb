# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # Job counters summed over rows, and what the panel derives from them. processed is every execution
        # (completed, failed, retried and discarded); a ratio with no execution is nil, never NaN.
        module JobCounters
          COUNTERS = %w[completed failed retried discarded].freeze
          DURATION = "duration_ms"

          module_function

          def empty
            COUNTERS.to_h { |counter| [counter, 0] }.merge(DURATION => 0.0)
          end

          def total(rows)
            rows.each_with_object(empty) { |row, total| add(total, row) }
          end

          def add(total, row)
            (COUNTERS + [DURATION]).each { |counter| total[counter] += row[counter] }
            total
          end

          def processed(total) = COUNTERS.sum { |counter| total[counter] }

          # The totals as the panel shows them: the counters, processed, failure_rate and average_duration_ms.
          def summary(total)
            count = processed(total)
            total.except(DURATION).merge("processed" => count, "failure_rate" => ratio(total["failed"], count),
                                         "average_duration_ms" => ratio(total[DURATION], count))
          end

          def ratio(part, count)
            count.zero? ? nil : part / count.to_f
          end
        end
      end
    end
  end
end
