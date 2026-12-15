# frozen_string_literal: true

require "fileutils"

module Boto
  module Web
    # The CSS of a project in one file: the kits' and the project's application.css, then the .css of each view and
    # component, scoped.
    module Stylesheet
      class Error < StandardError
      end

      FILE = "app.css"
      # Only Tailwind can read these: @apply, or the @import that loads it.
      TAILWIND_ONLY = /@apply\b|@import\s+["']tailwindcss["']/

      # Writes the file in out_dir and returns its path. app_css: the project's file, or nil for none (the file is
      # then only the kits', the views' CSS, or empty). tailwind: is a Boto::Web::Tailwind, or nil to skip it.
      # kits: the UI kits of the project; source_root: the project's source folder, scanned by Tailwind with the kits.
      def self.build(app_css:, registry:, out_dir:, tailwind: nil, kits: [], source_root: nil)
        FileUtils.mkdir_p(out_dir)
        blocks = [*app_blocks(app_css, tailwind, kits, out_dir, source_root), *scoped_blocks(registry, tailwind)]
        path = File.join(out_dir, FILE)
        File.write(path, blocks.join("\n"))
        path
      end

      # Without kits, the project's file alone: the output of a project that has no kit does not change.
      def self.app_blocks(app_css, tailwind, kits, out_dir, source_root)
        return KitStylesheet.blocks(app_css:, tailwind:, kits:, out_dir:, source_root:) if kits.any?

        [*(compile(app_css, tailwind) if app_css)]
      end

      def self.scoped_blocks(registry, tailwind)
        (registry.components + registry.views).sort_by(&:name).filter_map { scoped(it, tailwind, registry.locator) }
      end

      # The .css next to the class's template, with each selector scoped to the class.
      def self.scoped(klass, tailwind, locator)
        path = locator.css(klass)
        return nil unless path

        ScopedCss.rewrite(compile(path, tailwind), ScopedCss.scope_id(klass))
      end

      # owner: who is named in the error when the file needs Tailwind and the project has none.
      def self.compile(path, tailwind, owner: path)
        return tailwind.compile(path) if tailwind

        css = File.read(path, encoding: Encoding::UTF_8)
        raise Error, missing_tailwind(owner) if TAILWIND_ONLY.match?(css)

        css
      end

      def self.missing_tailwind(owner)
        "#{owner} needs Tailwind: add gem \"tailwindcss-ruby\" to the project's Gemfile and run `boto bundle`"
      end

      private_class_method :app_blocks, :scoped_blocks, :scoped, :missing_tailwind
    end
  end
end
