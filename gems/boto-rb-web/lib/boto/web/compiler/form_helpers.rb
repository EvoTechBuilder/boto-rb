# frozen_string_literal: true

require "prism"

module Boto
  module Web
    module Compiler
      # Rewrites a view's form helpers (<%= form :dish, submit: :save do |f| %>, f.label, f.input...) into plain HTML
      # and directives, before the template is parsed. Each rewritten tag keeps its newlines, so the errors after it
      # still point to the right line.
      class FormHelpers
        # Raised by the readers of a tag; rewrite_tag turns it into a Compiler::Error with the file and the line.
        class Invalid < StandardError; end

        ERB_TAG = /<%(=|#)?(.*?)%>/m
        # "form :dish, submit: :save do |f|" splits into the call and the block variable.
        BLOCK = /\A(.+?)\s+do\s+\|(\w+)\|\z/m
        # A block opened by a statement, which its own end closes (so that end is not the form's).
        OPENER = /\A(if|unless)\s|\bdo\s*\|/
        # shortcut: outside a form, only a call on f is refused; another name for a helper's receiver is left alone.
        DEFAULT_VAR = :f

        Open = Struct.new(:form, :var, :depth, :line)

        def self.rewrite(source, path:, view:, registry: Boto::Web::Registry.new)
          new(source, path:, view:, registry:).rewrite
        end

        def initialize(source, path:, view:, registry:)
          @source = source
          @path = path
          @view = view
          @registry = registry
          @open = nil
        end

        def rewrite
          out = +""
          pos = 0
          @source.scan(ERB_TAG) do
            match = Regexp.last_match
            out << @source[pos...match.begin(0)] << rewrite_tag(match)
            pos = match.end(0)
          end
          raise error(@open.line, "form #{@open.form.name.inspect} is not closed with <% end %>") if @open

          out << @source[pos..]
        end

        private

        def rewrite_tag(match)
          line = line_at(match.begin(0))
          html = convert(match[1], match[2].strip, line)
          html ? pad(html, match[0].count("\n")) : match[0]
        rescue Invalid => e
          raise error(line, e.message)
        end

        def convert(kind, body, line)
          case kind
          when "#" then nil
          when "=" then output(body, line)
          else statement(body)
          end
        end

        def output(body, line)
          block = BLOCK.match(body)
          call = Call.parse(block ? block[1] : body, @view)
          return unless call
          return form_open(call, block, line) if call.name == :form && call.receiver.nil?

          field_helper(call) if call.receiver
        end

        def statement(body)
          return unless @open

          return close_block if body == "end"

          @open.depth += 1 if OPENER.match?(body)
          nil
        end

        # An end that closes a block inside the form stays as it is; the one that finds no block closes the form.
        def close_block
          if @open.depth.positive?
            @open.depth -= 1
            return
          end

          @open = nil
          "</form>"
        end

        def form_open(call, block, line)
          raise Invalid, "form cannot be nested in another form" if @open
          raise Invalid, "form needs a block: <%= form :name, submit: :action do |f| %>" unless block

          form = declared_form(call)
          markup = Markup.new(form, @view, registry: @registry)
          html = markup.form_open(submit_action(call), call.options.except("submit"))
          @open = Open.new(form:, var: block[2].to_sym, depth: 0, line:)
          html
        end

        def declared_form(call)
          name = call.positional.first
          @view.definition.forms.fetch(name) do
            raise Invalid, "form #{name.inspect} is not declared in the view; add form #{name.inspect}, Endpoint"
          end
        end

        def submit_action(call)
          action = call.options.fetch("submit") { raise Invalid, "form needs submit: :action" }
          raise Invalid, "submit: takes the name of an action" unless action.is_a?(Symbol)

          action
        end

        def field_helper(call)
          return Markup.new(@open.form, @view, registry: @registry).helper(call) if @open && call.receiver == @open.var
          raise Invalid, "f.#{call.name} is outside a form block" if !@open && call.receiver == DEFAULT_VAR

          nil
        end

        # The newlines of the original tag go inside the first tag of the HTML, so the lines after it do not move.
        def pad(html, newlines) = newlines.zero? ? html : html.sub(">", ("\n" * newlines) + ">")

        def line_at(offset) = @source[0, offset].count("\n") + 1

        def error(line, message) = Compiler::Error.new("#{@path}:#{line}: #{message}")
      end
    end
  end
end
