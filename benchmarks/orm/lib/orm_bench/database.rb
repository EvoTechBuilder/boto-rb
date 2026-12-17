# frozen_string_literal: true

require "pg"

module OrmBench
  # Schema and seed through the pg gem alone, so no ORM pays for (or shapes) the data it reads.
  # bench_users is read-only during a run; bench_writes takes create, update and delete.
  class Database
    DEFAULT_URL = "postgres://postgres:bench@127.0.0.1:55433/boto_orm_bench?gssencmode=disable"
    TABLES = %w[bench_users bench_writes].freeze
    # Rows the update operation cycles through; created again for each ORM process.
    UPDATE_ROWS = 10_000
    SEED_TIME = "2026-01-01 00:00:00"

    COLUMNS = <<~SQL
      id bigserial PRIMARY KEY,
      name text NOT NULL,
      email text NOT NULL UNIQUE,
      score integer NOT NULL,
      g20 integer NOT NULL,
      g100 integer NOT NULL,
      g1000 integer NOT NULL,
      created_at timestamp NOT NULL,
      updated_at timestamp NOT NULL
    SQL

    # Deterministic rows: row i belongs to group (i - 1) / size, so each group has exactly 20, 100 or 1000 rows.
    def self.row_select(prefix)
      <<~SQL
        SELECT '#{prefix} ' || i, '#{prefix}' || i || '@example.com', (i::bigint * 7919) % 1000,
               (i - 1) / 20, (i - 1) / 100, (i - 1) / 1000, timestamp '#{SEED_TIME}', timestamp '#{SEED_TIME}'
      SQL
    end

    INSERT_COLUMNS = "(name, email, score, g20, g100, g1000, created_at, updated_at)"

    def initialize(url)
      @url = url
      @connection = PG.connect(url)
      @connection.exec("SET client_min_messages TO warning")
    end

    attr_reader :url

    def create_schema
      TABLES.each do |table|
        @connection.exec("DROP TABLE IF EXISTS #{table}")
        @connection.exec("CREATE TABLE #{table} (#{COLUMNS})")
      end
      %w[g20 g100 g1000].each { @connection.exec("CREATE INDEX bench_users_#{it} ON bench_users (#{it})") }
    end

    def seed_users(count)
      @connection.exec("TRUNCATE bench_users RESTART IDENTITY")
      @connection.exec("INSERT INTO bench_users #{INSERT_COLUMNS} #{self.class.row_select('user')} " \
                       "FROM generate_series(1, #{Integer(count)}) AS i")
      @connection.exec("VACUUM ANALYZE bench_users")
    end

    def reset_writes
      @connection.exec("TRUNCATE bench_writes RESTART IDENTITY")
      seed_writes(UPDATE_ROWS, "seed")
    end

    # Fresh rows for a delete pass, returned by id. The prefix keeps their emails apart from any other batch.
    def seed_writes(count, prefix)
      result = @connection.exec("INSERT INTO bench_writes #{INSERT_COLUMNS} #{self.class.row_select(prefix)} " \
                                "FROM generate_series(1, #{Integer(count)}) AS i RETURNING id")
      result.column_values(0).map(&:to_i)
    end

    def user_count = @connection.exec("SELECT count(*) FROM bench_users").getvalue(0, 0).to_i

    def server_info
      settings = %w[server_version max_connections shared_buffers fsync synchronous_commit]
      settings.to_h { [it, @connection.exec("SHOW #{it}").getvalue(0, 0)] }
    end

    def drop_schema = TABLES.each { @connection.exec("DROP TABLE IF EXISTS #{it}") }

    # The batch checks read the rows back with pg: each ORM returns a different thing from insert_many or update_many.
    def scores_by_email(emails) = scores_where("email", emails)

    def scores_by_id(ids) = scores_where("id", ids).transform_keys(&:to_i)

    def close = @connection.close

    private

    def scores_where(column, values)
      list = values.map { @connection.escape_literal(it.to_s) }.join(", ")
      rows = @connection.exec("SELECT #{column}, score FROM bench_writes WHERE #{column} IN (#{list})").values
      rows.to_h { |key, score| [key, score.to_i] }
    end
  end
end
