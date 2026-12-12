# frozen_string_literal: true

module Boto
  module Orm
    class Query
      class Expression
        # `column IN (?, ?, ...)`, one bind per value.
        class Membership < Expression
          IN_OPEN_SQL = " IN ("

          def initialize(column_name, values)
            @column_name = column_name
            @values = values.freeze
            freeze
          end

          def write_to(compiler)
            compiler << compiler.quote(@column_name) << IN_OPEN_SQL
            compiler.write_list(@values, Compiler::COMMA) { |value| compiler << compiler.bind(value) }
            compiler << CLOSE_PAREN
          end
        end
      end
    end
  end
end
