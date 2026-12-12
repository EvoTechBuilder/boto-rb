# frozen_string_literal: true

module Boto
  # Migrations in the Boto DSL. A file calls define once and returns its definition; the migrator reads it from there.
  module Migration
    DEFAULT_IDS = :integer

    def self.define(&block)
      location = caller_locations(1, 1).first
      Dsl::Definition.new(block: block, location: "#{location.path}:#{location.lineno}")
    end
  end
end
