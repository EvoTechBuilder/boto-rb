# frozen_string_literal: true

module Boto
  module Orm
    class Transaction
      # after_commit and after_rollback register on the level the fiber holds; the blocks wait in that level's Hooks.
      module Registration
        # Outside any transaction the block runs at once; directly inside test_transaction it runs at once too.
        def after_commit(pool, &block)
          hold = pool.current_hold
          return yield if hold.nil? || test_level?(hold)

          (hold.hooks ||= Hooks.new).add_commit(block)
        end

        def after_rollback(pool, &block)
          hold = pool.current_hold
          return if hold.nil? || test_level?(hold)

          (hold.hooks ||= Hooks.new).add_rollback(block)
        end

        def test_level?(hold)
          hold.test_depth == hold.depth
        end
      end
    end
  end
end
