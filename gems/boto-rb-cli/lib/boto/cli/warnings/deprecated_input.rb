# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: `input` is deprecated in components and views in favor of `prop` (removed in 3.0).
      # Only warns; the check still passes.
      class DeprecatedInput
        INPUT_CALL = :input
        MESSAGE = "%<project>s: %<file>s:%<line>d: input is deprecated, use prop :%<name>s (removed in 3.0)"

        def initialize(project:, source:)
          @project = project
          @source = source
        end

        def warnings = @source.view_ruby_files.flat_map { deprecated_inputs(_1) }

        private

        def deprecated_inputs(relative)
          ViewSource.calls(@source.parse(relative)).filter_map do |call|
            next unless call.receiver.nil? && call.name == INPUT_CALL

            format(MESSAGE, project: @project, file: relative, name: input_name(call), line: call.location.start_line)
          end
        end

        # The first argument of `input`: its name when it is a symbol, otherwise the text written there.
        def input_name(call)
          first = call.arguments&.arguments&.first
          first.is_a?(Prism::SymbolNode) ? first.unescaped : first&.slice
        end
      end
    end
  end
end
