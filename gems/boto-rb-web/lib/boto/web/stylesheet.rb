# frozen_string_literal: true

require "fileutils"

module Boto
  module Web
    # The CSS of a project in one file: application.css first, then the .css of each view and component, scoped.
    module Stylesheet
      Error = Class.new(StandardError)

      FILE = "app.css"
      # Only Tailwind can read these: @apply, or the @import that loads it.
      TAILWIND_ONLY = /@apply\b|@import\s+["']tailwindcss["']/

      # Writes the file in out_dir and returns its path. app_css: the project's file, or nil for none (the file is
      # then only the views' CSS, or empty). tailwind: is a Boto::Web::Tailwind, or nil to skip it.
      def self.build(app_css:, registry:, out_dir:, tailwind: nil)
        blocks = [*(compile(app_css, tailwind) if app_css), *scoped_blocks(registry, tailwind)]
        FileUtils.mkdir_p(out_dir)
        path = File.join(out_dir, FILE)
        File.write(path, blocks.join("\n"))
        path
      end

      def self.scoped_blocks(registry, tailwind)
        (registry.components + registry.views).sort_by(&:name).filter_map { scoped(_1, tailwind, registry.locator) }
      end

      # The .css next to the class's template, with each selector scoped to the class.
      def self.scoped(klass, tailwind, locator)
        path = locator.css(klass)
        return nil unless path

        ScopedCss.rewrite(compile(path, tailwind), ScopedCss.scope_id(klass))
      end

      def self.compile(path, tailwind)
        return tailwind.compile(path) if tailwind

        css = File.read(path, encoding: Encoding::UTF_8)
        raise Error, missing_tailwind(path) if TAILWIND_ONLY.match?(css)

        css
      end

      def self.missing_tailwind(path)
        "#{path} needs Tailwind: add gem \"tailwindcss-ruby\" to the project's Gemfile and run `boto bundle`"
      end

      private_class_method :scoped_blocks, :scoped, :compile, :missing_tailwind
    end
  end
end
