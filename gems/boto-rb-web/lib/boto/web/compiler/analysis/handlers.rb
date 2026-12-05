# frozen_string_literal: true

require "prism"

module Boto
  module Web
    module Compiler
      class Analysis
        # Classifies the value of an event: an action of the component (with or without arguments),
        # or an assignment to one of its states. Anything else is an error.
        class Handlers
          def initialize(component, path:)
            @component = component
            @path = path
          end

          def classify(source, scope, local_names, line:)
            kind = kind_of(single_statement(source), source, scope)
            raise Error, "#{@path}:#{line}: #{source.inspect} must be an action or an assignment to a state" unless kind

            Analysis::Handler.new(kind:, source:, locals: Deps.locals_used(source, local_names), scope:)
          end

          private

          def single_statement(source)
            body = Prism.parse(source).value.statements.body
            body.first if body.size == 1
          end

          def kind_of(node, source, scope)
            if node.is_a?(Prism::CallNode) && node.receiver.nil? && @component.action?(node.name)
              :action
            elsif node.is_a?(Prism::LocalVariableWriteNode) && assignable?(source, scope)
              :assign
            end
          end

          # Expression compiles a write only to a state of the component.
          def assignable?(source, scope)
            !Expression.compile(source, scope, assignment: true).equal?(Expression::SERVER)
          end
        end
      end
    end
  end
end
