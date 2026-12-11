# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # Reads a .html.erb into nodes: HTML text, <%= %>, if/elsif/else/unless and each blocks.
      # Any other <% %> is an error, with the file and the line.
      class Template
        Text = Data.define(:html, :line)
        Output = Data.define(:source, :line, :block)
        If = Data.define(:branches, :negate, :block, :line)
        Each = Data.define(:collection, :vars, :with_index, :children, :line, :block)
        # Where a component's content goes: <%= content %>, which is not a read of the component.
        Content = Data.define(:line)

        CONTENT = "content"
        ERB_TAG = /<%(=|#)?(.*?)%>/m
        # An open tag right before an ERB tag: the ERB would land inside the tag.
        # shortcut: a '>' inside a quoted attribute value hides the open tag, so ERB there is not caught; upgrade when a template hits it.
        OPEN_TAG = /<[a-zA-Z][^<>]*\z/
        IF = /\A(if|unless) (.+)\z/
        ELSIF = /\Aelsif (.+)\z/
        EACH = /\A(.+)\.(each|each_with_index) do \|(\w+)(?:, (\w+))?\|\z/

        # kind is :root, :if or :each. An :if keeps its branches; an :each keeps its vars and children.
        Frame = Struct.new(:kind, :line, :branches, :negate, :collection, :vars, :with_index, :children)

        def self.parse(source, path:) = new(source, path:).parse

        def initialize(source, path:)
          @source = source
          @path = path
          @stack = [Frame.new(:root, 0, nil, false, nil, nil, false, [])]
        end

        def parse
          pos = 0
          @source.to_enum(:scan, ERB_TAG).map { Regexp.last_match }.each do |match|
            before = @source[pos...match.begin(0)]
            if OPEN_TAG.match?(before)
              raise error(line_at(match.begin(0)), "ERB inside an HTML tag (use [attr.x] or [class.x])")
            end

            text(before, pos)
            erb(match)
            pos = match.end(0)
          end
          text(@source[pos..], pos)
          raise error(@stack.last.line, "block opened without end") if @stack.size > 1

          @stack.first.children
        end

        private

        def text(chunk, offset)
          add(Text.new(html: chunk, line: line_at(offset))) unless chunk.empty?
        end

        def erb(match)
          line = line_at(match.begin(0))
          body = match[2].strip
          case match[1]
          when "#" then nil
          when "=" then add(body == CONTENT ? Content.new(line:) : Output.new(source: body, line:, block: nil))
          else statement(body, line)
          end
        end

        def statement(body, line)
          case body
          when "end" then close(line)
          when "else" then branch(nil, "else", line)
          else keyword(body, line)
          end
        end

        def keyword(body, line)
          if (found = ELSIF.match(body)) then branch(found[1], "elsif", line)
          elsif (found = IF.match(body)) then open_if(found[1] == "unless", found[2], line)
          elsif (found = EACH.match(body)) then open_each(found, line)
          else raise error(line, "<% #{body} %> is not supported (only if, elsif, else, unless, each and end)")
          end
        end

        def open_if(negate, condition, line)
          @stack.push(Frame.new(:if, line, [[condition, []]], negate, nil, nil, false, nil))
        end

        def open_each(found, line)
          vars = [found[3], found[4]].compact.map(&:to_sym)
          with_index = found[2] == "each_with_index"
          raise error(line, "each_with_index takes two params, each takes one") unless with_index == (vars.size == 2)

          @stack.push(Frame.new(:each, line, nil, false, found[1], vars, with_index, []))
        end

        def branch(condition, keyword, line)
          frame = @stack.last
          raise error(line, "#{keyword} outside an if") unless frame.kind == :if
          raise error(line, "#{keyword} after else") if frame.branches.last[0].nil?
          raise error(line, "elsif in an unless") if frame.negate && condition && keyword == "elsif"

          frame.branches << [condition, []]
        end

        def close(line)
          raise error(line, "end without a block") if @stack.size == 1

          frame = @stack.pop
          add(frame.kind == :if ? build_if(frame) : build_each(frame))
        end

        def build_if(frame)
          If.new(branches: frame.branches, negate: frame.negate, block: nil, line: frame.line)
        end

        def build_each(frame)
          Each.new(collection: frame.collection, vars: frame.vars, with_index: frame.with_index,
                   children: frame.children, line: frame.line, block: nil)
        end

        def add(node)
          frame = @stack.last
          children = frame.kind == :if ? frame.branches.last[1] : frame.children
          children << node
        end

        def line_at(offset) = @source[0, offset].count("\n") + 1

        def error(line, message) = Error.new("#{@path}:#{line}: #{message}")
      end
    end
  end
end
