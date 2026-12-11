# frozen_string_literal: true

module Boto
  module Web
    # Boot warning (development and test only): `input` is the old name of `prop` and works until 3.0. One line per
    # class, for its first declaration, so the author sees where to rename it.
    class DeprecatedInputs
      CHECKED_ENVIRONMENTS = %w[development test].freeze
      MESSAGE = "%<file>s:%<line>s: input is deprecated, use prop :%<name>s (removed in 3.0)\n"

      def self.checked?(env_name) = CHECKED_ENVIRONMENTS.include?(env_name)

      # components: the component and view classes of the project; warn: receives each message.
      def initialize(components, warn: Warning.method(:warn))
        @components = components
        @warn = warn
      end

      def call
        @components.each do |component|
          declaration = component.definition.deprecated_inputs.first
          @warn.call(message(declaration)) if declaration
        end
      end

      private

      def message(declaration)
        format(MESSAGE, file: declaration.path, line: declaration.line, name: declaration.name)
      end
    end
  end
end
