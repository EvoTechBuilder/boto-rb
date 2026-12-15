# frozen_string_literal: true

require "json"
require "prism"

module Boto
  module Web
    module Compiler
      class ModuleWriter
        # The handlers export: an assignment runs in the browser, an action sends its keyword arguments to the server.
        class HandlersJs
          def initialize(result, component)
            @result = result
            @component = component
          end

          def call
            entries = @result.handlers.map { |id, handler| "  #{id}: #{entry(handler)}," }
            "{\n#{entries.join("\n")}\n}"
          end

          private

          def entry(handler)
            handler.kind == :assign ? assign(handler) : action(handler)
          end

          def assign(handler)
            result = Expression.compile(handler.source, handler.scope, assignment: true)
            raise Error, "event handlers run in the browser: #{handler.source}" if result.equal?(Expression::SERVER)

            "{ assign: ($, event, L) => { #{destructure(handler)}#{result.js}; } }"
          end

          def action(handler)
            call = Prism.parse(handler.source).value.statements.body.first
            "{ action: #{JSON.generate(call.name.to_s)}, #{takes_event(call)}" \
              "args: ($, event, L) => { #{destructure(handler)}return #{arguments(call, handler)}; } }"
          end

          # An action that declares its event gets the DOM event in its envelope (see View::Event).
          def takes_event(call) = @component.definition.action_event?(call.name) ? "event: true, " : ""

          # `**event` sends the DOM event's data (or the emit of a child) as it is; other keywords are compiled.
          def arguments(call, handler)
            keywords = call.arguments&.arguments&.first
            return "({})" if keywords.nil?
            return "event" if event_splat?(keywords)
            unless keywords.is_a?(Prism::KeywordHashNode)
              raise Error, "action arguments are keywords: #{handler.source}"
            end

            result = Expression.compile_node(keywords, handler.scope)
            if result.equal?(Expression::SERVER)
              raise Error, "event handler arguments run in the browser: #{handler.source}"
            end

            "(#{result.js})"
          end

          def event_splat?(node)
            return false unless node.is_a?(Prism::KeywordHashNode) && node.elements.size == 1

            splat = node.elements.first
            splat.is_a?(Prism::AssocSplatNode) && name_of(splat.value) == :event
          end

          def name_of(node)
            return node.name if node.is_a?(Prism::LocalVariableReadNode) || node.is_a?(Prism::CallNode)

            nil
          end

          def destructure(handler)
            return "" if handler.locals.empty?

            "const { #{handler.locals.join(', ')} } = L; "
          end
        end
      end
    end
  end
end
