# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Expression
        # String methods that have a runtime helper (R.strip, R.startWith...).
        module Strings
          NULLARY = { strip: "R.strip", upcase: "R.upcase", downcase: "R.downcase" }.freeze
          AFFIX = { start_with?: "R.startWith", end_with?: "R.endWith" }.freeze

          private

          def string_nullary(base, name)
            helper = NULLARY[name]
            return SERVER unless helper

            result("#{helper}(#{base.js})", :string, base.deps)
          end

          def string_affix(base, name, arg)
            helper = AFFIX[name]
            return SERVER unless helper && arg.type == :string

            result("#{helper}(#{base.js}, #{arg.js})", :boolean, deps_of(base, arg))
          end
        end
      end
    end
  end
end
