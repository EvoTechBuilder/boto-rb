# frozen_string_literal: true

# Runs a migration block without registering it with Sequel, so tests leave no global state behind.
module ApplyHelper
  def apply_migration(db, direction: :up, ids: :integer, &block)
    Boto::Migration::Dsl::Definition.new(block: block, location: "migration.rb:1", ids: ids).apply(db, direction)
  end
end
