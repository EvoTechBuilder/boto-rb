# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      class Postgres
        # Built once per connection. The timestamp coder replaces the default, which reads a `timestamp` as local time.
        module TypeMaps
          TIMESTAMP_OID = 1114

          def self.results(connection)
            map = PG::BasicTypeMapForResults.new(connection)
            map.add_coder(PG::TextDecoder::TimestampUtc.new(oid: TIMESTAMP_OID, name: "timestamp"))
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
