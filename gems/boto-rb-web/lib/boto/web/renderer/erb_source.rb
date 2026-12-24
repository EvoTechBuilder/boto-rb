# frozen_string_literal: true

module Boto
  module Web
    class Renderer
      # The ERB of a component, or of one of its blocks, built from the analyzed tree. The output is the HTML
      # the browser gets: directives become attributes, and each server block gets its <boto-block> wrapper.
      class ErbSource
        BOOLEAN_PROPERTIES = %w[disabled checked selected hidden readonly required open].freeze

        # Attribute text known at compile time.
        Literal = Data.define(:text) do
          # Inside <%= %> the literal must not contain the ERB closing tag, so %> is written as an escape.
          def code = "#{text.inspect.gsub('%>') { '\u0025>' }}.freeze"
        end

        # The ERB of a block's node, without the wrapper of that block itself.
        def self.block(result, block)
          skip = block.node.respond_to?(:block) ? block.node.block : nil
          new(result, skip:).nodes(Array(block.node))
        end

        def initialize(result, skip: nil)
          @result = result
          @skip = skip
          @loops = []
        end

        def component
          html = nodes(@result.tree)
          root = @result.blocks[0]
          root ? block_tag(root, html) : html
        end

        def nodes(list) = list.map { node(it) }.join

        private

        def node(item)
          case item
          when Compiler::Analysis::Markup then markup(item.pieces)
          when Compiler::Template::Output then wrapped(item) { "<%= Boto::Web::Html.escape((#{item.source})) %>" }
          when Compiler::Template::If then wrapped(item) { if_erb(item) }
          when Compiler::Template::Each then wrapped(item) { each_erb(item) }
          when Compiler::Template::Content then "<boto-content><%= content %></boto-content>"
          when Compiler::Analysis::ChildContent then child_content(item)
          end
        end

        # The content is rendered into a buffer of its own, in the same scope (its each variables are in reach),
        # and the child is written where its open tag was, with that buffer as its content.
        def child_content(item)
          outer = "__boto_outer_#{item.id}"
          captured = "__boto_content_#{item.id}"
          "<% #{outer} = _erbout; _erbout = +'' %>#{nodes(item.children)}" \
            "<% #{captured} = _erbout; _erbout = #{outer} %>#{child(item.tag, captured)}"
        end

        def wrapped(node)
          return yield if node.block.nil? || node.block == @skip

          block_tag(@result.blocks.fetch(node.block), yield)
        end

        def block_tag(block, body)
          %(<boto-block data-block="#{block.id}" data-deps="#{block.deps.join(' ')}" style="display:contents">#{body}</boto-block>)
        end

        def markup(pieces)
          pieces.each_with_index.map do |piece, index|
            if piece.is_a?(String)
              after_child(piece, index.zero? ? nil : pieces[index - 1])
            else
              tag(piece)
            end
          end.join
        end

        # The template keeps the child's closing tag; the child's render already writes it.
        def after_child(text, previous)
          return text unless previous.is_a?(Compiler::Directives::Tag) && previous.child

          text.delete_prefix("</#{previous.name}>")
        end

        def tag(tag)
          return child(tag) if tag.child

          "<#{tag.name}#{attrs_erb(tag_parts(tag))}>"
        end

        # A literal part goes in as template text and each helper call as its own <%= %>: no array or joined string
        # per tag at render time.
        def attrs_erb(parts)
          parts.map { it.is_a?(Literal) ? it.text.gsub("<%", "<%%") : "<%= #{it} %>" }.join
        end

        # The attributes of a child's root, as one Ruby expression: a frozen literal when nothing in it is dynamic.
        def attrs_code(parts)
          return Literal.new(parts.map(&:text).join).code if parts.all?(Literal)

          "Boto::Web::Html.attrs(#{parts.map { it.is_a?(Literal) ? it.code : it }.join(', ')})"
        end

        # content is the name of the ERB variable with the content's HTML; without it the child has no content.
        def child(tag, content = nil)
          inputs = directives(tag).select { it.kind == :property }.map { "#{it.name.to_sym.inspect} => (#{it.source})" }
          extra = content ? ", #{content}" : ""
          "<%= child(#{tag.name.inspect}, { #{[*inputs, *model_input(tag)].join(', ')} }, " \
            "#{attrs_code([*event_parts(tag), *locals_part(tag), *track_part(tag), *model_attrs(tag)])}, " \
            "#{slot_code(tag)}#{extra}) %>"
        end

        # The key of a component in an each, so its own state follows its item and not its position.
        def track_part(tag) = directives(tag).select { it.kind == :track }.map { track_attr(it) }

        def track_attr(dir) = "Boto::Web::Html.attr(\"data-key\", (#{dir.source}))"

        # The bound model goes in with the props, under the child's model name: the child builds it as its state.
        def model_input(tag)
          binding = model_binding(tag)
          return [] unless binding

          ["#{tag.child.definition.model_name.inspect} => (#{binding.source})"]
        end

        # The child's root names the parent's state it is bound to; the browser writes between the two.
        def model_attrs(tag)
          binding = model_binding(tag)
          return [] unless binding

          [literal(%( data-model="#{binding.source}" data-model-name="#{tag.child.definition.model_name}"))]
        end

        def model_binding(tag) = directives(tag).find { it.kind == :model }

        # The data-path index: the static slot, then the index of each each around the tag.
        def slot_code(tag)
          parts = [tag.slot.to_s, *@loops.map { "\#{#{it}}" }]
          '"' + parts.join(".") + '"'
        end

        def tag_parts(tag)
          statics = tag.attributes.grep(Compiler::Directives::Static)
          [*scope_parts, *static_parts(statics), *event_parts(tag), *locals_part(tag), *class_part(statics, tag),
           *style_part(statics, tag), *value_parts(tag, statics)]
        end

        # The scope attribute goes first, as a bare attribute, in the same place as the browser's TagJs.
        def scope_parts = @result.scope ? [literal(" #{@result.scope}")] : []

        def static_parts(statics)
          statics.reject { %w[class style].include?(it.name) }.map do |static|
            literal(static.value == true ? " #{static.name}" : %( #{static.name}="#{static.value}"))
          end
        end

        def event_parts(tag)
          events = directives(tag).select { it.kind == :event }
          return [] if events.empty?

          entries = events.map { "#{[it.name, *it.modifiers].join('.')}:#{it.handler}" }
          [literal(%( data-on="#{entries.join(' ')}"))]
        end

        def locals_part(tag)
          names = directives(tag).select do
            it.kind == :event
          end.flat_map { @result.handlers.fetch(it.handler).locals }.uniq
          return [] if names.empty?

          entries = names.map { "#{it.to_s.inspect} => #{it}" }
          ["Boto::Web::Html.locals_attr({ #{entries.join(', ')} })"]
        end

        def class_part(statics, tag)
          bindings = directives(tag).select { %i[class class_map].include?(it.kind) }
          static = static_text(statics, "class")
          return [] if static.nil? && bindings.empty?

          ["Boto::Web::Html.class_attr(#{static.inspect}, [#{pairs(bindings).join(', ')}])"]
        end

        def style_part(statics, tag)
          bindings = directives(tag).select { it.kind == :style }
          static = static_text(statics, "style")
          return [] if static.nil? && bindings.empty?

          ["Boto::Web::Html.style_attr(#{static.inspect}, [#{pairs(bindings).join(', ')}])"]
        end

        def static_text(statics, name)
          value = statics.find { it.name == name }&.value
          value.is_a?(String) ? value : nil
        end

        def pairs(bindings)
          bindings.map do |binding|
            binding.kind == :class_map ? "*(#{binding.source}).to_a" : "[#{binding.name.inspect}, (#{binding.source})]"
          end
        end

        def value_parts(tag, statics)
          directives(tag).flat_map do |dir|
            case dir.kind
            when :property then [property_part(dir)]
            when :attribute then ["Boto::Web::Html.attr(#{dir.name.inspect}, (#{dir.source}))"]
            when :track then [track_attr(dir)]
            when :model then model_parts(dir, statics)
            else []
            end
          end
        end

        def property_part(dir)
          helper = BOOLEAN_PROPERTIES.include?(dir.name) ? "bool_attr" : "attr"
          "Boto::Web::Html.#{helper}(#{dir.name.inspect}, (#{dir.source}))"
        end

        def model_parts(dir, statics)
          checkbox = statics.any? { it.name == "type" && it.value == "checkbox" }
          value = checkbox ? "Boto::Web::Html.bool_attr(\"checked\", (#{dir.source}))" : "Boto::Web::Html.attr(\"value\", (#{dir.source}))"
          [literal(%( data-model="#{dir.source}")), value]
        end

        def directives(tag) = tag.attributes.grep(Compiler::Directives::Directive)

        def literal(text) = Literal.new(text)

        def if_erb(node)
          body = node.branches.each_with_index.map do |(condition, children), index|
            "<% #{if_head(node, condition, index)} %>#{nodes(children)}"
          end
          "#{body.join}<% end %>"
        end

        def if_head(node, condition, index)
          return "else" unless condition

          keyword = if index.zero?
                      node.negate ? "unless" : "if"
                    else
                      "elsif"
                    end
          "#{keyword} (#{condition})"
        end

        # Every each walks with its index, so the children inside know their iteration.
        def each_erb(node)
          index = node.with_index ? node.vars.last.to_s : "__boto_i#{@loops.size}"
          params = node.with_index ? node.vars.join(", ") : "#{node.vars.first}, #{index}"
          @loops.push(index)
          body = nodes(node.children)
          @loops.pop
          "<% (#{node.collection}).each_with_index do |#{params}| %>#{body}<% end %>"
        end
      end
    end
  end
end
