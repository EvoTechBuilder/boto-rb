# frozen_string_literal: true

module Boto
  class Botofile
    # A project's `do ... end` block runs here, not on the DSL, so its calls cannot reach the solution.
    class ProjectOptions < BasicObject
      def initialize(settings)
        @settings = settings
      end

      def ids(value)
        @settings.declare(:ids, value, current_line)
      end

      def database(value)
        @settings.declare(:database, value, current_line)
      end

      def generators(tests:)
        @settings.declare_generators({ tests: tests }, current_line)
      end

      def paths(**options)
        @settings.declare_paths(options, current_line)
      end

      def method_missing(name, *)
        @settings.invalid!(%(unknown project option "#{name}"), current_line)
      end

      private

      # Frame 2 is the line inside the block that called the option.
      def current_line
        ::Kernel.caller_locations(2, 1).first.lineno
      end
    end
  end
end
