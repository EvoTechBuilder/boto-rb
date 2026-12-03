# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Turns a SQL statement into its shape, without the values, so spans group by query.
      module Sql
        MAX_LENGTH = 2000
        ELLIPSIS = "..."
        STRING = /'(?:[^']|'')*'/
        QUOTED_NAME = /"(?:[^"]|"")*"|`[^`]*`/
        # The lookbehind keeps digits inside identifiers (t1) out of the match.
        NUMBER = /(?<![\w.])-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?(?![\w.])/
        LITERAL = /#{STRING}|#{QUOTED_NAME}|#{NUMBER}/
        IN_LIST = /(\bIN\s*)\(\s*\?(?:\s*,\s*\?)*\s*\)/i
        WHITESPACE = /\s+/

        module_function

        def normalize(sql)
          shaped = replace_literals(sql.to_s)
          shaped = shaped.gsub(IN_LIST, '\1(?)').gsub(WHITESPACE, " ").strip
          truncate(shaped)
        end

        def replace_literals(sql)
          sql.gsub(LITERAL) { |token| quoted_name?(token) ? token : "?" }
        end

        def quoted_name?(token)
          token.start_with?('"', "`")
        end

        def truncate(text)
          return text if text.length <= MAX_LENGTH

          text[0, MAX_LENGTH] + ELLIPSIS
        end
      end
    end
  end
end
