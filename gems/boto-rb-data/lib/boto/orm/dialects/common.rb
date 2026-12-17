# frozen_string_literal: true

module Boto
  module Orm
    module Dialects
      # What SQLite and PostgreSQL share: identifier quoting, LIKE escaping, savepoints and the isolation lookup.
      module Common
        QUOTE = '"'
        # shortcut: the cache is per dialect instance and stops at this size, so an unbounded set of names does not grow it; raise it if a hot path needs more names
        QUOTE_CACHE_LIMIT = 4096
        ISOLATION_LEVELS = %i[read_committed repeatable_read serializable].freeze
        LIKE_SPECIAL_PATTERN = /[\\%_]/
        LIKE_ESCAPES = { "\\" => "\\\\", "%" => "\\%", "_" => "\\_" }.freeze
        ESCAPE_CLAUSE = "ESCAPE '\\'"

        BEGIN_SQL = "BEGIN"

        # Plain Hash: the instance is built at boot and used by one thread per process (fibers do not run in parallel).
        def initialize
          @quote_cache = {}
        end

        def quote(identifier)
          key = identifier.is_a?(Symbol) ? identifier.name : identifier.to_s
          @quote_cache.fetch(key) { remember_quote(key) }
        end

        def escape_like(text)
          text.to_s.gsub(LIKE_SPECIAL_PATTERN, LIKE_ESCAPES)
        end

        def begin_sql
          BEGIN_SQL
        end

        # What the database refuses to store wrong, so a read can skip the model check for it (Mapping::ReadChecks).
        def enforces
          self.class::ENFORCES
        end

        # The most binds one statement takes; a bulk write cuts its rows to fit it (Repository::Batches).
        def max_binds
          self.class::MAX_BINDS
        end

        def savepoint_sql(name)
          "SAVEPOINT #{quote(name)}"
        end

        def release_savepoint_sql(name)
          "RELEASE SAVEPOINT #{quote(name)}"
        end

        def rollback_to_savepoint_sql(name)
          "ROLLBACK TO SAVEPOINT #{quote(name)}"
        end

        def isolation_sql(level)
          fetch_isolation(self.class::ISOLATION_SQL, level)
        end

        # Only SQLite has a version limit on joins (see Sqlite#check_join!); the other dialects take all five kinds.
        def check_join!(_kind)
          nil
        end

        def placeholder(index)
          unless index.is_a?(Integer) && index.positive?
            raise ArgumentError,
                  "placeholder index starts at 1, got #{index.inspect}"
          end

          bind_placeholder(index)
        end

        private

        def identifier_quote = QUOTE

        def remember_quote(name)
          mark = identifier_quote
          quoted = "#{mark}#{name.gsub(mark, mark * 2)}#{mark}".freeze
          @quote_cache[name] = quoted if @quote_cache.size < QUOTE_CACHE_LIMIT
          quoted
        end

        def like_sql(keyword, column_sql, placeholder_sql)
          "#{column_sql} #{keyword} #{placeholder_sql} #{ESCAPE_CLAUSE}"
        end

        def fetch_isolation(table, level)
          table.fetch(level) do
            raise ArgumentError, "unknown isolation level #{level.inspect}, use one of: #{ISOLATION_LEVELS.join(', ')}"
          end
        end
      end
    end
  end
end
