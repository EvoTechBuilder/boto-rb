# frozen_string_literal: true

module Boto
  module Web
    # The layouts of a project (src/views/_layouts/<name>.html.erb), compiled at boot. A view names its layout
    # (`layout :admin`; :application by default; false for none). :application falls back to the gem's minimal one.
    class Layouts
      Error = Class.new(StandardError)

      EXTENSION = ".html.erb"
      DEFAULT = Boto::View::DEFAULT_LAYOUT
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
        def load(dir:)
          files = dir && File.directory?(dir) ? Dir.glob("*#{EXTENSION}", base: dir) : []
          new(files.to_h { |file| [file.delete_suffix(EXTENSION).to_sym, read(File.join(dir, file))] })
        end

        private

        def read(path) = Template.compile(File.read(path, encoding: Encoding::UTF_8))
      end

      def initialize(templates)
        @templates = { DEFAULT => Template.compile(MINIMAL), **templates }.freeze
        freeze
      end

      # Refused at boot: a view whose layout the project does not have.
      def check!(views)
        views.each do |view|
          name = view.layout
          next if name == false || @templates.key?(name)

          raise Error, "#{view.name || view.inspect} uses layout #{name.inspect}, " \
                       "but _layouts/#{name}#{EXTENSION} does not exist"
        end
      end

      # The page's HTML inside its layout; the page alone for a view with layout false.
      def render(name, context, html)
        return html unless name

        context.render(@templates.fetch(name).code) { html }
      end
    end
  end
end
