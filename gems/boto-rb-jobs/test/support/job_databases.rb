# frozen_string_literal: true

# Job tables on SQLite in memory and, with BOTO_TEST_POSTGRES_URL set, on PostgreSQL. A test file includes
# JobDatabaseTests in one class per database, each defining database_url; the PostgreSQL class skips alone without it.
# JobDatabases.open starts from dropped job tables and applies the schema, so each test starts from nothing.
module JobDatabases
  TABLES = %i[boto_jobs boto_job_schedules boto_job_instances boto_job_steps boto_job_schema_migrations].freeze
  INDEX_SQL = {
    postgres: "SELECT indexname, indexdef FROM pg_indexes WHERE tablename = $1",
    sqlite: "SELECT name, sql FROM sqlite_master WHERE type = 'index' AND tbl_name = ?"
  }.freeze

  module_function

  def open(url, **)
    pool = Boto::Orm.connect(url, **)
    reset(pool)
    Boto::Jobs::Schema.apply(pool)
    pool
  end

  def reset(pool)
    existing = pool.schema.tables
    TABLES.each { |table| pool.ddl.drop_table(table) if existing.include?(table) }
  end

  def insert(pool, table, row)
    marks = (1..row.size).map { pool.dialect.placeholder(it) }
    pool.execute("INSERT INTO #{table} (#{row.keys.join(', ')}) VALUES (#{marks.join(', ')})", row.values)
  end

  # Index name => its definition, as the database reports it.
  def index_definitions(pool, table)
    pool.select(INDEX_SQL.fetch(pool.dialect.name), [table.to_s]).to_h
  end

  module JobDatabaseTests
    def setup
      @pool = JobDatabases.open(database_url)
    end

    def teardown
      @pool&.disconnect
    end
  end
end
