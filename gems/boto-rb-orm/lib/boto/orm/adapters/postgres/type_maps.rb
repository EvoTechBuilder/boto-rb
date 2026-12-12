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

          def self.results(connection)
            map = PG::BasicTypeMapForResults.new(connection)
            map.add_coder(PG::TextDecoder::TimestampUtc.new(oid: TIMESTAMP_OID, name: "timestamp"))
            map.add_coder(Void.new(oid: VOID_OID, name: "void"))
            map
          end

          def self.queries(connection)
            PG::BasicTypeMapForQueries.new(connection)
          end
        end
      end
    end
  end
end
