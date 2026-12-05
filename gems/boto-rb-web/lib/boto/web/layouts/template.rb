# frozen_string_literal: true

require "erb"

module Boto
  module Web
    class Layouts
      # A layout's ERB as Ruby code. <%= %> writes its value escaped, as the component renderer does; <%== %> writes it
      # raw, for the values that are HTML already (yield, boto_head).
      class Template
        OUTPUT = /<%=(?<raw>=?)(?<expr>.*?)%>/m

        attr_reader :code

        def self.compile(source) = new(ERB.new(escape_outputs(source)).src)

        def self.escape_outputs(source)
          source.gsub(OUTPUT) do
            match = Regexp.last_match
            match[:raw].empty? ? "<%= Boto::Web::Html.escape((#{match[:expr]})) %>" : "<%= #{match[:expr]} %>"
          end
        end

        def initialize(code)
          @code = code.freeze
          freeze
        end
      end
    end
  end
end
