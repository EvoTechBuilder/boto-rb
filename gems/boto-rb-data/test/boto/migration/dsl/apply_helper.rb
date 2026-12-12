# frozen_string_literal: true

# Runs a migration block without registering it anywhere, so tests leave no state behind.
module ApplyHelper
  def apply_migration(pool, direction: :up, ids: :integer, &block)
    Boto::Migration::Dsl::Definition.new(block: block, location: "migration.rb:1", ids: ids).apply(pool, direction)
  end
end
