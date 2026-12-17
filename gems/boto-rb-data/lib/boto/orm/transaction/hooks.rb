# frozen_string_literal: true

module Boto
  module Orm
    class Transaction
      # The after_commit and after_rollback blocks of one transaction level, in the order they were registered.
      # A level gets one only when its first block is registered, so a transaction without hooks allocates nothing.
      class Hooks
        attr_reader :commits, :rollbacks

        def initialize
          @commits = []
          @rollbacks = []
        end

        def add_commit(block)
          @commits << block
        end

        def add_rollback(block)
          @rollbacks << block
        end

        # A released savepoint hands its blocks to the level around it, after the ones already there.
        def absorb(child)
          @commits.concat(child.commits)
          @rollbacks.concat(child.rollbacks)
          self
        end

        # Every block runs even when one fails; the first error is raised after the last one.
        def run_commits
          failure = nil
          @commits.each do |block|
            block.call
          rescue StandardError => e
            failure ||= e
          end
          raise failure if failure
        end

        # The caller must see the error that rolled the transaction back, so a failing block only goes to the output,
        # with its backtrace, as the app logs an internal error.
        def run_rollbacks(output)
          @rollbacks.each do |block|
            block.call
          rescue StandardError => e
            output.puts(["boto: after_rollback failed: #{e.class}: #{e.message}", *e.backtrace])
          end
        end
      end
    end
  end
end
