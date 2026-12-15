# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # A SQL fragment written by the developer; each `?` takes the next bind, in order.
        # shortcut: a `?` inside a string literal of the fragment counts as a placeholder, so keep literals out of raw fragments
        class Raw < Expression
          PLACEHOLDER_MARK = "?"

          def initialize(fragment, binds)
            raise ArgumentError, "fragment must be a String, got #{fragment.inspect}" unless fragment.is_a?(String)

            pieces = fragment.split(PLACEHOLDER_MARK, -1)
            unless pieces.size == binds.size + 1
              raise ArgumentError,
                    "fragment has #{pieces.size - 1} placeholders for #{binds.size} binds"
            end

            @pieces = pieces.map(&:freeze).freeze
            @binds = binds.freeze
            freeze
          end

          def write_to(compiler)
            compiler << OPEN_PAREN << @pieces[0]
            @binds.each_with_index do |value, index|
              compiler << compiler.bind(value) << @pieces[index + 1]
            end
            compiler << CLOSE_PAREN
          end
        end
      end
    end
  end
end
