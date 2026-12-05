# frozen_string_literal: true

module Boto
  module Web
    # Where a page's or component's template and stylesheet are: the layout's mirror when the project has one,
    # else the file next to the class's .rb.
    class TemplateLocator
      RUBY_EXTENSION = /\.rb\z/
      TEMPLATE_EXTENSION = ".html.erb"
      STYLE_EXTENSION = ".css"

      def initialize(layout = nil)
        @layout = layout
      end

      def template(klass)
        source = source_of(klass)
        @layout&.template_path_for(source) || source.sub(RUBY_EXTENSION, TEMPLATE_EXTENSION)
      end

      def css(klass)
        path = template(klass).delete_suffix(TEMPLATE_EXTENSION) + STYLE_EXTENSION
        File.exist?(path) ? path : nil
      end

      private

      def source_of(klass) = Object.const_source_location(klass.name).first
    end
  end
end
