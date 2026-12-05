# frozen_string_literal: true

require "digest"

module Boto
  module Web
    # The .css next to a component's .rb: each selector gets [data-<scope_id>], so its rules reach only that component.
    module ScopedCss
      NESTED_AT_RULE = /\A@(media|supports|layer)\b/
      COMMENTS = %r{\A(?:\s*/\*.*?\*/)*\s*}m
      SELECTOR = /\A(\s*)(.*?)(\s*)\z/m
      COMBINATORS = [" ", ">", "+", "~"].freeze

      def self.scope_id(klass) = "s#{Digest::SHA256.hexdigest(klass.name)[0, 8]}"

      def self.attribute(klass) = css_path(klass) ? "data-#{scope_id(klass)}" : nil

      def self.css_path(klass)
        path = Compiler::Template.path_for(klass).delete_suffix(".html.erb") + ".css"
        File.exist?(path) ? path : nil
      end

      def self.component_css(klass)
        path = css_path(klass)
        path && File.read(path, encoding: Encoding::UTF_8)
      end

      def self.rewrite(css, scope_id) = rewrite_rules(css, "data-#{scope_id}")

      def self.rewrite_rules(css, attr)
        out = +""
        pos = 0
        while (stop = css.index(/[;{]/, pos))
          if css[stop] == ";"
            out << css[pos..stop]
            pos = stop + 1
          else
            close = closing_brace(css, stop)
            out << rewrite_block(css[pos...stop], css[(stop + 1)...close], attr)
            pos = close + 1
          end
        end
        out << css[pos..].to_s
      end

      # Statements without a block (@import, @reference) and at-rules other than the nested ones stay as they are.
      def self.rewrite_block(prelude, body, attr)
        head = prelude.strip
        return "#{prelude}{#{rewrite_rules(body, attr)}}" if NESTED_AT_RULE.match?(head)
        return "#{prelude}{#{body}}" if head.start_with?("@")

        "#{scope_prelude(prelude, attr)}{#{body}}"
      end

      def self.scope_prelude(prelude, attr)
        comments = prelude[COMMENTS]
        selectors = split_selectors(prelude[comments.size..])
        comments + selectors.map { scope_selector(_1, attr) }.join(",")
      end

      def self.split_selectors(prelude)
        cuts = top_level(prelude).filter_map { |char, index| index if char == "," }
        bounds = [-1, *cuts, prelude.length]
        bounds.each_cons(2).map { |from, to| prelude[(from + 1)...to] }
      end

      def self.scope_selector(selector, attr)
        lead, body, tail = selector.match(SELECTOR).captures
        return selector if body.empty?

        cut = insertion_point(body)
        "#{lead}#{body[0...cut]}[#{attr}]#{body[cut..]}#{tail}"
      end

      # Before the first pseudo of the last compound: a:hover becomes a[data-x]:hover, .a::before becomes .a[data-x]::before.
      def self.insertion_point(selector)
        colon = nil
        top_level(selector).each do |char, index|
          colon = nil if COMBINATORS.include?(char)
          colon ||= index if char == ":"
        end
        colon || selector.length
      end

      # The characters outside escapes and outside () and [], with their index.
      def self.top_level(text)
        depth = 0
        escaped = false
        text.each_char.with_index.filter_map do |char, index|
          next escaped = false if escaped
          next escaped = true if char == "\\"

          depth += 1 if "([".include?(char)
          depth -= 1 if ")]".include?(char)
          [char, index] if depth.zero? && !")]".include?(char)
        end
      end

      def self.closing_brace(css, open)
        depth = 0
        css[open..].each_char.with_index do |char, offset|
          depth += 1 if char == "{"
          depth -= 1 if char == "}"
          return open + offset if depth.zero?
        end
        raise ArgumentError, "unbalanced braces in component css"
      end

      private_class_method :rewrite_rules, :rewrite_block, :scope_prelude, :split_selectors, :scope_selector,
                           :insertion_point, :top_level, :closing_brace
    end
  end
end
