# frozen_string_literal: true

require "erb"

module Boto
  module Web
    class Layouts
      # A layout's ERB as Ruby code. <%= %> writes its value escaped, as the component renderer does; <%== %> writes it
      # raw, for the values that are HTML already (yield, boto_head). The tags of registered components are rewritten
      # first (see ComponentTags), and the selectors they render are kept with the code.
      class Template
        OUTPUT = /<%=(?<raw>=?)(?<expr>.*?)%>/m

        attr_reader :code, :tag_names

        def self.compile(source, registry: Registry.new)
          rewritten, tag_names = ComponentTags.new(registry).rewrite(source)
          new(ERB.new(escape_outputs(rewritten)).src, tag_names)
        end

        def self.escape_outputs(source)
          source.gsub(OUTPUT) do
            match = Regexp.last_match
            match[:raw].empty? ? "<%= Boto::Web::Html.escape((#{match[:expr]})) %>" : "<%= #{match[:expr]} %>"
          end
        end

        def initialize(code, tag_names = [])
          @code = code.freeze
          @tag_names = tag_names.freeze
          freeze
        end
      end
    end
  end
end
