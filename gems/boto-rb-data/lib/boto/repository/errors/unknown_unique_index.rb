# frozen_string_literal: true

module Boto
  class Repository
    # Raised by upsert when unique_by names no primary key and no unique index of the table. Lists the ones it has.
    class UnknownUniqueIndex < StandardError
      def initialize(table, columns, known)
        known_text = known.empty? ? "none" : known.map { "(#{it.join(', ')})" }.join(", ")
        super("#{table}: no primary key or unique index on (#{columns.join(', ')}); unique keys: #{known_text}")
      end
    end
  end
end
