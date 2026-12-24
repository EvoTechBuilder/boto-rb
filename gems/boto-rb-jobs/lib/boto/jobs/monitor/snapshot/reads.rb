# frozen_string_literal: true

module Boto
  module Jobs
    class Monitor
      class Snapshot
        # The reads of the picture, all over placeholders. Rows come back as Hashes keyed by column name.
        module Reads
          ISO_DIGITS = 3

          module_function

          def rows(pool, columns, tail, binds)
            names, values = pool.select_with_columns("SELECT #{columns.join(', ')} #{tail}", binds)
            values.map { |row| names.map(&:to_sym).zip(row).to_h }
          end

          def count(pool, tail, binds) = pool.select_column("SELECT COUNT(*) #{tail}", binds).first

          # The panel's time format: ISO 8601 in UTC with milliseconds. Nil stays nil.
          def iso(seconds) = seconds && Time.at(seconds.to_i).utc.iso8601(ISO_DIGITS)
        end
      end
    end
  end
end
