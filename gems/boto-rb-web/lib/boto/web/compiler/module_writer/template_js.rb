# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class ModuleWriter
        # The body of render: the HTML as a template literal. Server blocks stay as empty <boto-block> tags.
        class TemplateJs
          def initialize(result, scope)
            @result = result
            @scope = scope
          end

          def call
            root = @result.blocks[0]
            return block_tag(root) if root

            nodes(@result.tree, @scope, [])
          end

          private

          def nodes(list, scope, loops) = list.map { node(_1, scope, loops) }.join

          def node(item, scope, loops)
            case item
            when Analysis::Markup then markup(item.pieces, scope, loops)
            when Template::Output then wrapped(item) { "${esc(#{Js.value(item.source, scope).js})}" }
            when Template::If then wrapped(item) { "${#{branch_chain(item, 0, scope, loops)}}" }
            when Template::Each then wrapped(item) { each(item, scope, loops) }
            when Template::Content then "<boto-content></boto-content>"
            when Analysis::ChildContent then child_content(item, scope, loops)
            else raise Error, "no browser code for #{item.class}"
            end
          end

          # The parent's content sits inside the child's tag; the child's own redraw keeps it (see morph.js).
          def child_content(item, scope, loops)
            content = "<boto-content>#{nodes(item.children, scope, loops)}</boto-content>"
            TagJs.new(@result, scope, loops).element(item.tag, content)
          end

          def wrapped(item)
            return yield if item.block.nil?

            block_tag(@result.blocks.fetch(item.block))
          end

          def block_tag(block)
            %(<boto-block data-block="#{block.id}" data-deps="#{block.deps.join(" ")}" style="display:contents"></boto-block>)
          end

          def markup(pieces, scope, loops)
            pieces.each_with_index.map do |piece, index|
              next Js.text(after_child(piece, index.zero? ? nil : pieces[index - 1])) if piece.is_a?(String)

              TagJs.new(@result, scope, loops).element(piece)
            end.join
          end

          # The template keeps the child's closing tag; the child's own element already writes it.
          def after_child(text, previous)
            return text unless previous.is_a?(Directives::Tag) && previous.child

            text.delete_prefix("</#{previous.name}>")
          end

          # Each branch is a template literal; the last one without a condition is the else (or "").
          def branch_chain(node, index, scope, loops)
            condition, children = node.branches[index]
            body = "`#{nodes(children, scope, loops)}`"
            return body if condition.nil?

            test = "R.t(#{Js.value(condition, scope).js})"
            test = "!#{test}" if index.zero? && node.negate
            following = index + 1 < node.branches.size ? branch_chain(node, index + 1, scope, loops) : '""'
            "#{test} ? #{body} : #{following}"
          end

          # Walks with the index in every each, as the server's ERB does, so the paths of the children match.
          def each(node, scope, loops)
            collection = Js.value(node.collection, scope)
            index = node.with_index ? node.vars.last.to_s : "__boto_i#{loops.size}"
            params = node.with_index ? node.vars.join(", ") : "#{node.vars.first}, #{index}"
            body = nodes(node.children, local_scope(node, collection.type, scope), [*loops, index])

            "${R.map(#{collection.js}, (#{params}) => `#{body}`).join(\"\")}"
          end

          def local_scope(node, collection_type, scope)
            element = TypeMap.element(collection_type)
            node.vars.zip([element, :integer]).reduce(scope) { |inner, (name, type)| inner.with_local(name, type) }
          end
        end
      end
    end
  end
end
