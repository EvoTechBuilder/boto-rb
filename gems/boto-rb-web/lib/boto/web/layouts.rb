# frozen_string_literal: true

module Boto
  module Web
    # The layouts of a project (src/views/_layouts/<name>.html.erb), compiled at boot. A view names its layout
    # (`layout :admin`; :application by default; false for none). :application falls back to the gem's minimal one.
    class Layouts
      class Error < StandardError
      end

      EXTENSION = ".html.erb"
      DEFAULT = Boto::View::DEFAULT_LAYOUT
      NO_TAGS = [].freeze
      # The page's HTML goes where the layout yields; boto_head brings the stylesheets and the boot script.
      MINIMAL = <<~HTML
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <title><%= title %></title>
        <%== boto_head %>
        </head>
        <body><%== yield %></body>
        </html>
      HTML

      class << self
        # dir is the _layouts folder; nil or a missing folder means the project has no layouts of its own.
        # registry tells the component tags of the layouts apart from the other tags.
        def load(dir:, helpers: [], registry: Registry.new)
          files = dir && File.directory?(dir) ? Dir.glob("*#{EXTENSION}", base: dir) : []
          templates = files.to_h { |file| [file.delete_suffix(EXTENSION).to_sym, read(File.join(dir, file), registry)] }
          new(templates, helpers, registry)
        end

        private

        def read(path, registry) = Template.compile(File.read(path, encoding: Encoding::UTF_8), registry:)
      end

      # The context class is built here, once, with the project's helpers. helpers and registry are positional so
      # that a braceless `new(name: template)` still reads as the templates.
      def initialize(templates, helpers = [], registry = Registry.new)
        templates = { DEFAULT => Template.compile(MINIMAL, registry:), **templates }.freeze
        @methods = templates.keys.each_with_index.to_h { |name, index| [name, :"__layout_#{index}__"] }.freeze
        @tag_names = templates.transform_values(&:tag_names).freeze
        codes = templates.to_h { |name, template| [@methods.fetch(name), template.code] }
        @context_class = CodeClass.build(Context, helpers:, codes:, file: "boto layouts")
        freeze
      end

      # A context for one page: the title, boto_head and asset_path of the request, on the class built at boot.
      # The invoker and the renderer serve the layout's cookies, csrf token and components; a test may leave them out.
      def context(title:, head:, asset_path:, invoker: nil, renderer: nil)
        @context_class.new(title:, head:, asset_path:, invoker:, renderer:)
      end

      # The selectors of the components a layout renders, in the order of the page; none for a missing layout.
      def tag_names(name) = @tag_names.fetch(name, NO_TAGS)

      # Refused at boot: a view whose layout the project does not have.
      def check!(views)
        views.each do |view|
          name = view.layout
          next if name == false || @methods.key?(name)

          raise Error, "#{view.name || view.inspect} uses layout #{name.inspect}, " \
                       "but _layouts/#{name}#{EXTENSION} does not exist"
        end
      end

      # The page's HTML inside its layout; the page alone for a view with layout false.
      def render(name, context, html)
        return html unless name

        context.public_send(@methods.fetch(name)) { html }
      end
    end
  end
end
