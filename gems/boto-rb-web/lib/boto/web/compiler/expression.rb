# frozen_string_literal: true

require "json"
require "prism"

module Boto
  module Web
    module Compiler
      # A Ruby expression as JavaScript for the browser. Anything outside the subset is SERVER, never an error.
      class Expression
        include Literals
        include Logic
        include Calls
        include Strings
        include Operators
        include Collections

        # js: the JavaScript; deps: state, input and computed names it reads; type: the internal type.
        Result = Data.define(:js, :deps, :type)
        SERVER = Object.new.freeze
        # A Ruby block param with one of these names would be a JavaScript syntax error.
        JS_RESERVED = %w[
          await break case catch class const continue debugger default delete do else enum export extends
          false finally for function if import in instanceof new null return static super switch this throw
          true try typeof var void while with yield let implements interface package private protected public
        ].freeze

        def self.compile(source, scope, assignment: false)
          program = Prism.parse(source)
          statements = program.value.statements.body
          return SERVER if program.errors.any? || statements.size != 1

          compile_node(statements.first, scope, assignment:)
        end

        def self.compile_node(node, scope, assignment: false) = new(scope, assignment:).visit(node)

        def initialize(scope, assignment: false)
          @scope = scope
          @assignment = assignment
        end

        def visit(node)
          case node
          when Prism::StatementsNode then single_statement(node)
          when Prism::ParenthesesNode then visit(node.body)
          when Prism::IntegerNode, Prism::FloatNode then number(node)
          when Prism::StringNode, Prism::SymbolNode then text(node)
          when Prism::InterpolatedStringNode then interpolated(node)
          when Prism::NilNode then result("null", :nil)
          when Prism::TrueNode then result("true", :boolean)
          when Prism::FalseNode then result("false", :boolean)
          when Prism::ArrayNode then array_literal(node.elements)
          when Prism::HashNode, Prism::KeywordHashNode then object_literal(node.elements)
          when Prism::LocalVariableReadNode then read_name(node.name)
          when Prism::ItLocalVariableReadNode then read_name(:it)
          when Prism::LocalVariableWriteNode then assignment(node)
          when Prism::CallNode then call(node)
          when Prism::AndNode then logical(node, "R.and")
          when Prism::OrNode then logical(node, "R.or")
          when Prism::IfNode then ternary(node)
          else SERVER
          end
        end

        private

        def read_name(name)
          entry = @scope.lookup(name)
          return SERVER unless entry
          return result(name.to_s, entry[:type]) if entry[:kind] == :local
          return SERVER if entry[:kind] == :computed && !TypeMap.operable?(entry[:type])

          result("$.#{name}", entry[:type], [name])
        end

        def single_statement(node)
          node.body.size == 1 ? visit(node.body.first) : SERVER
        end

        # The results of the nodes, in order; nil when one of them is SERVER.
        def visit_all(nodes)
          results = nodes.map { |node| visit(node) }
          results.any? { |item| item.equal?(SERVER) } ? nil : results
        end

        def result(js, type, deps = []) = Result.new(js:, deps:, type:)

        def deps_of(*results) = results.flat_map(&:deps).uniq
      end
    end
  end
end
