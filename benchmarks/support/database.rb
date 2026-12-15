# frozen_string_literal: true

require "boto/database"

# The users table of the Boto db scenarios, on Boto::Orm (boto-rb-data, proposal 0071). Roda and Sinatra use support/sequel_database.
module BenchDatabase
  USER_COUNT = 1000
  MEMORY_URL = "sqlite::memory:"
  DROP_SQL = "DROP TABLE IF EXISTS users"

  def self.connect(url = MEMORY_URL, size: Boto::Orm::DEFAULT_SIZE)
    pool = Boto::Orm.connect(url, size:)
    pool.execute(DROP_SQL)
    pool.ddl.create_table(:users) do
      primary_key(:id)
      column(:name, "text", null: false)
    end
    insert = "INSERT INTO users (id, name) VALUES (#{pool.dialect.placeholder(1)}, #{pool.dialect.placeholder(2)})"
    pool.transaction { seed_rows.each { pool.insert(insert, [it[:id], it[:name]]) } }
    pool
  end

  def self.seed_rows
    Array.new(USER_COUNT) { |index| { id: index + 1, name: "user #{index + 1}" } }
  end
end
