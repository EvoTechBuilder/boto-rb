# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      class Postgres
        # Built once per connection. The timestamp coder replaces the default, which reads a `timestamp` as local time.
        module TypeMaps
          TIMESTAMP_OID = 1114
          VOID_OID = 2278

          # A void function (pg_sleep, a procedure's result) has no Ruby value: the coder keeps the warning out.
          class Void < PG::SimpleDecoder
            def decode(_string, _tuple = nil, _field = nil)
              nil
            end
          end

          # Reads the timestamp clock as the write zone's; without one, as UTC.
          class ZonedTimestamp < PG::SimpleDecoder
            def initialize(zone:, **coder)
              super(**coder)
              @zone = zone
            end

            def decode(string, _tuple = nil, _field = nil)
              Decoder::Temporal.parse_time(string, @zone)
            end
          end

          # Writes a Time as the clock of the write zone (UTC without one) and no offset: a `timestamp` column would
          # otherwise keep the clock of whatever offset the Time carried.
          class ZonedTime < PG::SimpleEncoder
            def initialize(zone:, **coder)
              super(**coder)
              @zone = zone
            end

            def encode(value)
              Decoder.encode(value, @zone)
            end
          end

          def self.results(connection, time_zone = nil)
            map = PG::BasicTypeMapForResults.new(connection)
            map.add_coder(timestamp_coder(time_zone))
            map.add_coder(Void.new(oid: VOID_OID, name: "void"))
            map
          end

          def self.timestamp_coder(time_zone)
            return PG::TextDecoder::TimestampUtc.new(oid: TIMESTAMP_OID, name: "timestamp") if time_zone.nil?

            ZonedTimestamp.new(oid: TIMESTAMP_OID, name: "timestamp", zone: time_zone)
          end

          def self.queries(connection, time_zone = nil)
            map = PG::BasicTypeMapForQueries.new(connection)
            map[Time] = ZonedTime.new(zone: time_zone)
            map
          end
        end
      end
    end
  end
end
