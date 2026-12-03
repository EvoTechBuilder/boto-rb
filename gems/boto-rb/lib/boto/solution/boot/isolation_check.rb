# frozen_string_literal: true

require "set"

module Boto
  class Boot
    # Checks that a project only uses the projects it references. Each project is checked once per boot.
    class IsolationCheck
      def initialize(solution:, root:, env:, warnings:)
        @solution = solution
        @root = root
        @env = env
        @warnings = warnings
        @checked = Set.new
      end

      def checked = @checked.dup.freeze

      # names: the projects a load needs, in load order; the ones already checked are skipped.
      def verify(names)
        pending = names.reject { @checked.include?(_1) }
        return if pending.empty?
        return warn_skipped if skip_isolation?

        violations = Isolation.check(@solution, root: @root, projects: pending)
        raise IsolationError.new(violations) unless violations.empty?

        @checked.merge(pending)
      end

      private

      def skip_isolation?
        @env[SKIP_ENV] == SKIP_VALUE
      end

      def warn_skipped = @warnings.once(:isolation_skipped, SKIP_WARNING)
    end
  end
end
