# frozen_string_literal: true

# An in-memory SQLite pool opened through the Orm, as the boot opens a project's database. Each statement runs once,
# in order, so a test declares its tables and rows in SQL.
module MemoryPool
  module_function

  def open(*statements, time_zone: nil, error_output: $stderr)
    pool = Boto::Orm.connect("sqlite::memory:", time_zone: time_zone, error_output: error_output)
    statements.each { pool.execute(it) }
    pool
  end
end
