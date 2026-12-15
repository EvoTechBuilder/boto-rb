# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # Splits a text into HTML pieces and opening tags, and reads each tag's attributes into
      # static ones and directives. Attribute values keep their source text.
      module Directives
        Static = Data.define(:name, :value)
        # kind: :event, :property, :attribute, :class, :class_map, :style, :model or :track.
        # handler is set by the analysis for events (the id of the handler).
        Directive = Data.define(:kind, :name, :modifiers, :source, :handler)
        # child is the component class when the tag is a component's selector, else nil.
        # slot is the tag's index among the tags of its selector, in document order (set by the analysis).
        Tag = Data.define(:name, :attributes, :line, :child, :slot)

        TAG = %r{<([a-zA-Z][\w-]*)((?:\s+[^\s"'<>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'<>=`]+))?)*)\s*/?>}
        ATTR = %r{([^\s"'<>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>=`]+)))?}
        EVENT = /\A\((\w+)((?:\.\w+)*)\)\z/
        MODEL = /\A\[\(model\)\]\z/
        BINDING = /\A\[(class|style|attr)\.([\w-]+)\]\z/
        PROPERTY = /\A\[([\w-]+)\]\z/
        BINDING_KINDS = { "class" => :class, "style" => :style, "attr" => :attribute }.freeze
        PROPERTY_KINDS = { "class" => :class_map, "track" => :track }.freeze
        STATIC_NAMES = { "hook" => "data-hook", "animate.enter" => "data-enter",
                         "animate.leave" => "data-leave" }.freeze

        module_function

        def split(html, path:, line:)
          pieces = []
          pos = 0
          html.scan(TAG) do
            match = Regexp.last_match
            start = match.begin(0)
            pieces << html[pos...start] << tag(match, path:, line: line + html[0, start].count("\n"))
            pos = match.end(0)
          end
          pieces << html[pos..]
          pieces.reject { it.is_a?(String) && it.empty? }
        end

        def tag(match, path:, line:)
          attributes = []
          match[2].scan(ATTR) { attributes << attribute(Regexp.last_match, path:, line:) }
          Tag.new(name: match[1], attributes:, line:, child: nil, slot: nil)
        end

        def attribute(match, path:, line:)
          name = match[1]
          value = match[2] || match[3] || match[4]
          if (found = EVENT.match(name)) then event(found, value, path:, line:)
          elsif MODEL.match?(name) then dynamic(:model, nil, value, path:, line:)
          elsif (found = BINDING.match(name)) then dynamic(BINDING_KINDS.fetch(found[1]), found[2], value, path:, line:)
          elsif (found = PROPERTY.match(name)) then property(found[1], value, path:, line:)
          else static(name, value)
          end
        end

        def static(name, value)
          Static.new(name: STATIC_NAMES.fetch(name, name), value: value ? value.gsub('"', "&quot;") : true)
        end

        def event(found, value, path:, line:)
          raise error(path, line, "(#{found[1]}) needs a command") if value.nil? || value.strip.empty?
          raise error(path, line, "(#{found[1]}) takes one command, without ';'") if value.include?(";")

          Directive.new(kind: :event, name: found[1], modifiers: found[2].split(".").reject(&:empty?),
                        source: value, handler: nil)
        end

        def property(name, value, path:, line:)
          kind = PROPERTY_KINDS.fetch(name, :property)
          dynamic(kind, kind == :property ? name : nil, value, path:, line:)
        end

        def dynamic(kind, name, value, path:, line:)
          raise error(path, line, "#{kind} needs an expression") if value.nil? || value.strip.empty?

          Directive.new(kind:, name:, modifiers: [], source: value, handler: nil)
        end

        def error(path, line, message) = Error.new("#{path}:#{line}: #{message}")
      end
    end
  end
end
