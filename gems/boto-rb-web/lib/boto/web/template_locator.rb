# frozen_string_literal: true

module Boto
  module Web
    # Where a page's or component's template and stylesheet are: the layout's mirror when the project has one,
    # the kit's templates folder for a kit component, else the file next to the class's .rb.
    class TemplateLocator
      RUBY_EXTENSION = /\.rb\z/
      TEMPLATE_EXTENSION = ".html.erb"
      STYLE_EXTENSION = ".css"

      def initialize(layout = nil, kits: [])
        @layout = layout
        @kits = kits
      end

      def template(klass)
        source = source_of(klass)
        kit = @kits.find { _1.owns?(klass) }
        return kit_template(kit, source) if kit

        @layout&.template_path_for(source) || source.sub(RUBY_EXTENSION, TEMPLATE_EXTENSION)
      end

      def css(klass)
        path = template(klass).delete_suffix(TEMPLATE_EXTENSION) + STYLE_EXTENSION
        File.exist?(path) ? path : nil
      end

      private

      # A kit's template takes the name of its component's file, in the kit's _components folder.
      def kit_template(kit, source)
        File.join(kit.templates_root, File.basename(source).sub(RUBY_EXTENSION, TEMPLATE_EXTENSION))
      end

      def source_of(klass) = Object.const_source_location(klass.name).first
    end
  end
end
