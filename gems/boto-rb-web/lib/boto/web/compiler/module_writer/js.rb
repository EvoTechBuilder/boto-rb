# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class ModuleWriter
        # What the writers share: the text of a template literal, and an expression that must run in the browser.
        module Js
          module_function

          # Backslashes, backticks and ${ in static HTML would change the template literal, so they are escaped.
          def text(html) = html.gsub(/[\\`]|\$\{/) { "\\#{_1}" }

          def value(source, scope)
            result = Expression.compile(source, scope)
            raise Error, "#{source} runs on the server, so it has no browser code" if result.equal?(Expression::SERVER)

            result
          end
        end
      end
    end
  end
end
