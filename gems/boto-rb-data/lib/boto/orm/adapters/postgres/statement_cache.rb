# frozen_string_literal: true

module Boto
  module Orm
    module Adapters
      class Postgres
        # A SQL is prepared only from its second use, so one-off queries never take a server statement.
        class StatementCache
          STATEMENT_LIMIT = 256

          def initialize(connection)
            @connection = connection
            @seen_once = {}
            @prepared = {}
            @counter = 0
          end

          def name_for(sql)
            if (name = @prepared.delete(sql))
              @prepared[sql] = name
            elsif @seen_once.delete(sql)
              prepare(sql)
            else
              remember_seen(sql)
              nil
            end
          end

          def forget(sql)
            name = @prepared.delete(sql)
            deallocate(name) if name
            nil
          end

          private

          def prepare(sql)
            name = "boto_#{@counter += 1}" # the name never comes from the user
            @connection.prepare(name, sql)
            @prepared[sql] = name
            evict_prepared if @prepared.size > STATEMENT_LIMIT
            name
          end

          def remember_seen(sql)
            @seen_once[sql] = true
            @seen_once.shift if @seen_once.size > STATEMENT_LIMIT
          end

          def evict_prepared
            _sql, name = @prepared.shift
            deallocate(name)
          end

          # shortcut: in an aborted transaction DEALLOCATE fails and the statement lives until the connection closes
          def deallocate(name)
            @connection.exec("DEALLOCATE #{name}")
          rescue PG::Error
            nil
          end
        end
      end
    end
  end
end
