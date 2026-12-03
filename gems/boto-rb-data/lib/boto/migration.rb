# frozen_string_literal: true

require "sequel"

Sequel.extension :migration

module Boto
  # Migrations in the Boto DSL. A file calls define once, and the migrator loads it like a Sequel.migration.
  module Migration
    DEFAULT_IDS = :integer

    def self.define(&block)
      location = caller_locations(1, 1).first
      definition = Dsl::Definition.new(block: block, location: "#{location.path}:#{location.lineno}")
      Sequel::Migration.descendants << definition
      definition
    end
  end
end
