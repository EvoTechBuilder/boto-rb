# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # Groups the content of a component tag under it: the nodes from its open tag to its </name>.
      # A tag with blank content stays as text, so the template keeps its closing tag right after it.
      # shortcut: the first </name> closes the tag, so a component nested in itself is not supported; upgrade when a kit needs it.
      class Nesting
        # open is the raw opening tag; children is the content, grouped the same way.
        Nested = Data.define(:open, :line, :name, :children)

        def initialize(registry:, path:)
          @registry = registry
          @path = path
        end

        def call(nodes) = group(nodes.dup)

        private

        def group(queue)
          [].tap do |out|
            until queue.empty?
              node = queue.shift
              match = component_open(node)
              match ? out.concat(group_tag(node, match, queue)) : out << node
            end
          end
        end

        # The first component tag in a text, as a MatchData.
        def component_open(node)
          return unless node.is_a?(Template::Text)

          node.html.to_enum(:scan, Directives::TAG).map { Regexp.last_match }.find { @registry.component_for(it[1]) }
        end

        # The text before the tag, then the tag: a Nested when it has content, else the raw text it came from.
        def group_tag(text, match, queue)
          head = piece(text, 0, match.begin(0))
          queue.unshift(piece(text, match.end(0)))
          line = text.line + text.html[0, match.begin(0)].count("\n")
          name = match[1]
          body = content(name, line, queue)
          tag = if blank?(body)
                  raw(match[0], body, name,
                      line)
                else
                  Nested.new(open: match[0], line:, name:, children: group(body))
                end
          head.html.empty? ? [tag] : [head, tag]
        end

        # The nodes up to </name>; the text after it goes back to the queue.
        def content(name, line, queue)
          close = "</#{name}>"
          body = []
          until queue.empty?
            node = queue.shift
            index = node.is_a?(Template::Text) ? node.html.index(close) : nil
            unless index
              body << node
              next
            end

            body << piece(node, 0, index)
            queue.unshift(piece(node, index + close.size))
            return body
          end
          raise Error, "#{@path}:#{line}: component tag <#{name}> has no closing tag"
        end

        def blank?(body) = body.all? { it.is_a?(Template::Text) && it.html.strip.empty? }

        def raw(open, body, name, line) = Template::Text.new(html: "#{open}#{body.map(&:html).join}</#{name}>", line:)

        # The part of a text from one offset to another, with the line it starts on.
        def piece(text, from, to = nil)
          Template::Text.new(html: text.html[from...to], line: text.line + text.html[0, from].count("\n"))
        end
      end
    end
  end
end
