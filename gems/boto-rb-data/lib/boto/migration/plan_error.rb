# frozen_string_literal: true

module Boto
  module Migration
    # Raised before any SQL runs when pending migrations have problems. problems lists all of them as "file:line: message".
    class PlanError < StandardError
      attr_reader :problems

      def initialize(problems)
        @problems = problems
        super(problems.join("\n"))
      end
    end
  end
end
