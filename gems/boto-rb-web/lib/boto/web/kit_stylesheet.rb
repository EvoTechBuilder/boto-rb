# frozen_string_literal: true

module Boto
  module Web
    # The UI kits' CSS in the project's stylesheet. Without Tailwind, each kit's application.css goes first, as plain CSS,
    # so the project's file overrides it. With Tailwind, the kits' CSS and the @source of their folders go right after the
    # project's @import, in one input file. Tailwind runs from out_dir there, so the project's relative paths are made
    # absolute and its source folder is added, or its classes would no longer be found.
    module KitStylesheet
      INPUT_FILE = "input.css"
      IMPORT = /@import\s+["']tailwindcss["'];?/
      RELATIVE_PATH = %r{(@(?:source|import))\s+"(\.{1,2}/[^"]*)"}

      def self.blocks(app_css:, tailwind:, kits:, out_dir:, source_root:)
        return [tailwind_block(app_css, kits, tailwind, out_dir, source_root)] if tailwind

        [*kits.filter_map { plain_block(it) }, *(Stylesheet.compile(app_css, nil) if app_css)]
      end

      def self.plain_block(kit)
        return unless File.file?(kit.app_css)

        Stylesheet.compile(kit.app_css, nil, owner: owner(kit))
      end

      def self.tailwind_block(app_css, kits, tailwind, out_dir, source_root)
        path = File.join(out_dir, INPUT_FILE)
        File.write(path, input(app_css, kits, source_root))
        tailwind.compile(path)
      end

      def self.input(app_css, kits, source_root)
        own = app_css ? anchored(read(app_css), File.dirname(app_css)) : ""
        injected = injected(kits, source_root)
        match = IMPORT.match(own)
        return "#{injected}\n#{own}" unless match

        "#{match.pre_match}#{match[0]}\n#{injected}\n#{match.post_match}"
      end

      def self.injected(kits, source_root)
        css = kits.filter_map { File.file?(it.app_css) ? anchored(read(it.app_css), File.dirname(it.app_css)) : nil }
        sources = [source_root, *kits.map(&:src_root)].compact.map { %(@source "#{it}";) }
        [*css, *sources].join("\n")
      end

      def self.anchored(css, dir)
        css.gsub(RELATIVE_PATH) { "#{::Regexp.last_match(1)} \"#{File.expand_path(::Regexp.last_match(2), dir)}\"" }
      end

      def self.read(path) = File.read(path, encoding: Encoding::UTF_8)

      def self.owner(kit) = "UI kit :#{kit.name} (gem #{kit.gem_name}, #{kit.app_css})"

      private_class_method :plain_block, :tailwind_block, :input, :injected, :anchored, :read, :owner
    end
  end
end
