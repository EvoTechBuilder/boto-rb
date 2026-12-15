# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # The DSL a migration file runs in. It records steps before running any, so a bad option fails
      # before the first statement.
      class Script
        def initialize(ids:)
          @ids = ids
          @steps = []
          @up = nil
          @down = nil
        end

        def create_table(name, id: nil, timestamps: true, &)
          @steps << CreateTable.new(name, ids: @ids, id: id, timestamps: timestamps, &).step
        end

        def alter_table(name, &)
          table = AlterTable.new(name)
          yield(table)
          @steps.concat(table.steps)
        end

        def drop_table(name)
          table = Identifier.check!(name)
          @steps << Plan::Step.new(description: "drop_table #{table}", up: ->(pool) { pool.ddl.drop_table(table) },
                                   down: nil)
        end

        def execute(sql)
          @steps << Plan::Step.new(description: "execute", up: ->(pool) { pool.execute(sql) }, down: nil)
        end

        def up(&block)
          @up = block
        end

        def down(&block)
          @down = block
        end

        def run(pool, direction)
          raise ArgumentError, "up { } replaces the operations of the file; use one or the other" if @up && @steps.any?

          direction == :up ? migrate_up(pool) : migrate_down(pool)
        end

        private

        def migrate_up(pool)
          return RawContext.new(pool).instance_exec(&@up) if @up

          @steps.each { it.up.call(pool) }
        end

        def migrate_down(pool)
          return RawContext.new(pool).instance_exec(&@down) if @down

          reasons = irreversible_reasons
          if reasons.any?
            raise IrreversibleError, "rollback needs a down { } block " \
                                     "(irreversible: #{reasons.join(', ')})"
          end

          @steps.reverse_each { it.down.call(pool) }
        end

        def irreversible_reasons
          reasons = @steps.reject(&:reversible?).map(&:description)
          @up ? reasons << "up { }" : reasons
        end
      end
    end
  end
end
