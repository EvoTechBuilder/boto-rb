# frozen_string_literal: true

require "time"

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        # Runtime rows by service, minute, instance and process. Like the SQL runtime table: summed fields add up
        # within the minute, the others keep the last batch.
        class RuntimeTable
          def initialize
            @rows = {}
          end

          def add(service, minute, batch)
            key = [service, minute, batch["instance"], batch["process"]]
            incoming = row(minute, batch)
            @rows[key] = @rows.key?(key) ? sum(@rows[key], incoming) : incoming
          end

          def rows(service:, from:, to:)
            @rows.filter_map do |(name, minute, _instance, _process), row|
              row if name == service && minute >= from.to_i && minute < to.to_i
            end.sort_by { |row| row["minute"] }
          end

          def prune(cutoff)
            @rows.delete_if { |(_name, minute, _instance, _process), _row| minute < cutoff.to_i }
          end

          private

          def row(minute, batch)
            { "minute" => Time.at(minute).utc, "instance" => batch["instance"], "process" => batch["process"],
              "in_flight" => batch["in_flight"] }.merge(batch["runtime"])
          end

          def sum(previous, incoming)
            previous.merge(incoming) do |column, old, new|
              BatchSchema::SUMMED_RUNTIME.include?(column) ? add_values(old, new) : new
            end
          end

          def add_values(old, new)
            return new if old.nil?
            return old if new.nil?

            old + new
          end
        end
      end
    end
  end
end
