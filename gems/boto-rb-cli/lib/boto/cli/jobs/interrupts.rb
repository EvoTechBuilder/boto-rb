# frozen_string_literal: true

module Boto
  module CLI
    module Jobs
      # Remembers the first INT or TERM while a block runs, and gives the handlers back afterwards. The job runner asks
      # #requested between its steps; it never acts inside the trap.
      class Interrupts
        SIGNALS = { "INT" => :int, "TERM" => :term }.freeze

        # The signal's name as a symbol (:int or :term), or nil while none came.
        attr_reader :requested

        def initialize = @requested = nil

        def around
          previous = SIGNALS.to_h { |name, sym| [name, trap(name) { @requested ||= sym }] }
          yield
        ensure
          previous&.each { |name, handler| trap(name, handler) }
        end
      end
    end
  end
end
