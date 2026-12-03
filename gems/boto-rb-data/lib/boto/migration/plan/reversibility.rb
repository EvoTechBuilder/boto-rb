# frozen_string_literal: true

module Boto
  module Migration
    class Plan
      # What a recorded migration can undo, with Script's rule: a down { } block undoes everything; without one,
      # each irreversible step and any up { } block make the rollback impossible.
      class Reversibility
        ROLLBACK_MESSAGE = "rollback needs a down { } block (irreversible: %s)"
        MIXED_MESSAGE = "up { } replaces the operations of the file; use one or the other"

        def initialize
          @steps = 0
          @irreversible = []
          @up_line = nil
          @down = false
        end

        def step(description, line, reversible: true)
          @steps += 1
          @irreversible << Problem.new(line: line, message: description) unless reversible
        end

        def up(line)
          @up_line = line
        end

        def down
          @down = true
        end

        def mixed_problems
          return [] unless @up_line && @steps.positive?

          [Problem.new(line: @up_line, message: MIXED_MESSAGE)]
        end

        def rollback_problems
          return [] if @down || (@irreversible.empty? && @up_line.nil?)

          reasons = @irreversible.map(&:message)
          reasons << "up { }" if @up_line
          line = @irreversible.first&.line || @up_line
          [Problem.new(line: line, message: format(ROLLBACK_MESSAGE, reasons.join(", ")))]
        end
      end
    end
  end
end
