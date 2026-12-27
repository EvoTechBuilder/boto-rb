# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class FormHelpers
        # A Ruby call inside a tag, read with Prism. Its name and receiver are known at once; its arguments are read
        # only when a form helper asks, so an unrelated <%= %> is never refused.
        class Call
          ATTRIBUTE_NAME = /\A[a-zA-Z][\w:-]*\z/

          attr_reader :name, :receiver

          # nil when the source is not a single call (a statement, an assignment, several expressions).
          def self.parse(source, view)
            program = Prism.parse(source)
            statements = program.value.statements.body
            return unless program.errors.empty? && statements.size == 1 && statements.first.is_a?(Prism::CallNode)

            new(statements.first, view)
          end

          def initialize(node, view, without: nil)
            @node = node
            @view = view
            @without = without
            @name = node.name
            @receiver = receiver_name(node.receiver)
          end

          # The same call with one keyword argument left out, such as the as: of a component.
          def without(key) = self.class.new(@node, @view, without: key)

          def positional
            @positional ||= arguments.reject { keywords?(it) }.map { Value.read(it, @view) }
          end

          # The keyword arguments, with String keys that are HTML attribute names (or the form's submit:).
          def options
            @options ||= read_options
          end

          private

          def read_options
            keywords = arguments.find { keywords?(it) }
            return {} unless keywords

            Value.read(keywords, @view).tap do |hash|
              hash.delete(@without)
              hash.each_key { |key| raise Invalid, "#{key} is not an option name" unless ATTRIBUTE_NAME.match?(key) }
            end
          end

          def arguments = @node.arguments&.arguments || []

          def keywords?(node) = node.is_a?(Prism::KeywordHashNode)

          def receiver_name(node)
            case node
            when Prism::LocalVariableReadNode then node.name
            when Prism::CallNode then node.name if Value.plain?(node)
            end
          end
        end
      end
    end
  end
end
