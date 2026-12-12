# frozen_string_literal: true

module Boto
  module Database
    # Applies the project's timestamped migrations (db/migrations) to its database, one transaction per file.
    class Migrator
      MIGRATION_GLOB = "*.rb"
      UP = :up
      DOWN = :down
      STEPS_MESSAGE = "steps must be a positive Integer"

      # ids is the project's id type (:integer, :uuid_v7 or :uuid_v4), used by create_table for the primary key.
      def initialize(pool, dir, ids: Migration::DEFAULT_IDS, ledger: Migration::Ledger.new(pool))
        @pool = pool
        @dir = dir
        @ids = ids
        @ledger = ledger
      end

      # Returns the file names applied by this call, in apply order.
      def migrate
        return [] if file_names.empty?

        pending = file_names - @ledger.applied
        plan.check_migrate!(pending)
        pending.select { apply(_1) }
      end

      # Returns the file names undone by this call, newest first.
      def rollback(steps: 1)
        validate_steps(steps)
        undone = @ledger.applied.last(steps)
        return [] if undone.empty?

        plan.check_rollback!(undone)
        undone.reverse.select { undo(_1) }
      end

      def status
        applied = @ledger.applied
        file_names.map { [_1, applied.include?(_1) ? UP : DOWN] }
      end

      private

      # The applied check runs under the lock, so a file another migrator applied meanwhile is skipped, not run twice.
      def apply(name)
        @pool.transaction do
          @ledger.prepare
          pending_here?(name) && run(name, UP)
        end
      end

      # Newest first, checked under the lock: a file another migrator already undid is skipped.
      def undo(name)
        @pool.transaction do
          @ledger.prepare
          @ledger.applied.last == name && run(name, DOWN)
        end
      end

      def pending_here?(name) = !@ledger.applied.include?(name)

      def run(name, direction)
        definition(name).apply(@pool, direction)
        direction == UP ? @ledger.record(name) : @ledger.forget(name)
        true
      end

      def definition(name)
        Migration::Loader.definition(File.join(@dir, name), ids: @ids)
      end

      def plan
        Migration::Plan.new(@pool, @dir, ids: @ids)
      end

      def file_names
        Dir.glob(MIGRATION_GLOB, base: @dir).sort
      end

      def validate_steps(steps)
        return if steps.is_a?(Integer) && steps.positive?

        raise ArgumentError, STEPS_MESSAGE
      end
    end
  end
end
