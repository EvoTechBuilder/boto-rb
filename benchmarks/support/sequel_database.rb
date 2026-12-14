# frozen_string_literal: true

require "sequel"
require_relative "database"

# The same users table on Sequel, for the Roda and Sinatra db scenarios: Sequel is what their users run.
module BenchSequelDatabase
  def self.connect
    db = Sequel.sqlite
    db.create_table(:users) do
      primary_key :id
      String :name, null: false
    end
    db[:users].multi_insert(BenchDatabase.seed_rows)
    db
  end
end
