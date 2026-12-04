# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class SqlStore
        # Adds the stream routes of a batch to the per-minute sums, as SeriesWriter does for the series.
        class StreamsWriter
          def initialize(database)
            @database = database
          end

          def write(service, minute, streams)
            streams["routes"].each { |entry| add(service, minute, entry) }
          end

          private

          # Only the row read is updated (see SeriesWriter): two gateway workers on Postgres can insert the same key.
          def add(service, minute, entry)
            key = { service: service, minute: minute, route: entry["route"] }
            previous = @database[:boto_monitor_streams].where(key).for_update.first
            point = StreamPoint.add(previous ? Rows.stream_point(previous) : StreamPoint.empty, entry)
            if previous
              @database[:boto_monitor_streams].where(id: previous[:id]).update(Rows.stream_columns(point))
            else
              @database[:boto_monitor_streams].insert(key.merge(Rows.stream_columns(point)))
            end
          end
        end
      end
    end
  end
end
