# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # A migration file's block. It runs at apply time, once the project's ids are known.
      class Definition
        attr_reader :block, :location, :ids

        def initialize(block:, location:, ids: DEFAULT_IDS)
          @block = block
          @location = location
          @ids = ids
        end

        def bind(ids)
          self.class.new(block: block, location: location, ids: ids)
        end

        # Sequel asks this when it wraps the migration in a transaction; nil keeps the adapter's default.
        def use_transactions = nil

        def apply(db, direction)
          script = Script.new(ids: ids)
          script.instance_exec(&block)
          script.run(db, direction)
        rescue ArgumentError, IrreversibleError => e
          raise e.class, "#{location}: #{e.message}"
        end
      end
    end
  end
end
