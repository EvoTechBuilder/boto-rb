# frozen_string_literal: true

# A SQLite file pool, as the boot opens a project's database. A file, not :memory:, because each connection to
# :memory: is a database of its own, and the migrator tests open the same file from more than one pool.
module FilePool
  module_function

  def open(path)
    Boto::Orm.connect(Boto::Database::SqliteUrl.from_path(path))
  end
end
