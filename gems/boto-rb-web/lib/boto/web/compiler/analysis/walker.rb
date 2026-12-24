# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class Analysis
        # One pass over the tree, in document order: numbers the handlers, compiles every read,
        # and marks the server blocks. A block owner collects the deps of everything inside it.
        class Walker
          # seq is the pre-order position (0 is the root); marked is true when a server expression is inside.
          Frame = Struct.new(:seq, :kind, :deps, :marked, :node)

          IGNORED_KINDS = %i[class class_map style attribute].freeze

          attr_reader :handlers, :server_reads, :ignored_attributes

          # Every state, input and computed the template reads, handlers included.
          def deps = @root.deps

          def initialize(component, registry:, path:, helpers: [])
            @component = component
            @registry = registry
            @path = path
            @scope = TypeScope.new(component, helpers:)
            @handlers = {}
            @server_reads = []
            @ignored_attributes = []
            @handlers_check = Handlers.new(component, path:)
            @frames = []
            @closed = []
            @root = Frame.new(0, :root, [], false, nil)
            @seq = 0
            @slots = Hash.new(0)
            @contents = 0
          end

          def call(tree)
            @root.node = visit_all(tree, {})
          end

          # The root and each marked If/Each, numbered b1, b2... in document order.
          def blocks
            marked = [@root, *@closed].select(&:marked).sort_by(&:seq)
            marked.each_with_index.to_h do |frame, index|
              [frame.seq, Analysis::Block.new(id: "b#{index + 1}", deps: frame.deps, node: frame.node)]
            end
          end

          private

          def visit_all(nodes, locals)
            Nesting.new(registry: @registry, path: @path).call(nodes).map { visit(it, locals) }
          end

          def visit(node, locals)
            case node
            when Template::Text then markup(node, locals)
            when Template::Output then output(node, locals)
            when Template::Content then content_node(node)
            when Template::If then if_node(node, locals)
            when Template::Each then each_node(node, locals)
            when Nesting::Nested then child_content(node, locals)
            end
          end

          # The content goes where a component's template says, so only a component has one.
          def content_node(node)
            raise Error, "#{@path}:#{node.line}: <%= content %> only works in a component" if @component < Boto::View

            node
          end

          # The tag is annotated first, so its slot is claimed before the content's tags, in document order.
          def child_content(nested, locals)
            tag = annotated(Directives.split(nested.open, path: @path, line: nested.line).first, locals)
            unless ContentCheck.accepted?(@registry.template_path(tag.child))
              raise Error, "#{@path}:#{nested.line}: <#{nested.name}> has no <%= content %>"
            end

            @contents += 1
            Analysis::ChildContent.new(id: "c#{@contents}", tag:, children: visit_all(nested.children, locals))
          end

          # An output outside an each is a block of its own: its frame is the innermost owner.
          def output(node, locals)
            scoped(:output) do
              read(node.source, locals, node.line)
              node
            end
          end

          def markup(text, locals)
            pieces = Directives.split(text.html, path: @path, line: text.line)
            Analysis::Markup.new(pieces: pieces.each_with_index.map do |piece, index|
              annotate(piece, pieces[index + 1], locals)
            end)
          end

          def annotate(piece, following, locals)
            piece.is_a?(Directives::Tag) ? tag(piece, following, locals) : piece
          end

          # A tag whose selector the registry knows is a child component; any other tag stays plain HTML.
          def tag(tag, following, locals)
            check_child_closed!(tag, following) if @registry.component_for(tag.name)
            annotated(tag, locals)
          end

          def annotated(tag, locals)
            child = @registry.component_for(tag.name)
            tag = child_tag(tag, child) if child
            attributes = tag.attributes.map { attribute(it, tag, locals) }
            tag.with(attributes:, child:, slot: child && claim_slot(tag.name))
          end

          # Only the events, the props, the model and the key reach a component; the rest is kept for `boto check`.
          def child_tag(tag, child)
            bound = LiteralProps.bind(tag, child, path: @path)
            ignored = bound.attributes.select { it.is_a?(Directives::Static) || IGNORED_KINDS.include?(it.kind) }
            ignored.each do |attr|
              @ignored_attributes << Analysis::IgnoredAttribute.new(line: tag.line, tag: tag.name,
                                                                    name: attr.name || attr.kind.to_s)
            end
            bound
          end

          # The index of a component tag among the tags of its selector, in document order.
          def claim_slot(name)
            @slots[name].tap { @slots[name] += 1 }
          end

          # A component's tag is replaced by the component's render, so the template keeps it empty.
          def check_child_closed!(tag, following)
            return if following.is_a?(String) && following.start_with?("</#{tag.name}>")

            raise Error, "#{@path}:#{tag.line}: component tag <#{tag.name}> must close right after the open tag"
          end

          def attribute(attr, tag, locals)
            return attr if attr.is_a?(Directives::Static)
            return attr.with(handler: register(attr, tag, locals)) if attr.kind == :event

            read(attr.source, locals, tag.line)
            check_model!(attr, tag, locals) if attr.kind == :model
            attr
          end

          def register(event, tag, locals)
            scope = scope_for(locals).with_local(:event, :any)
            # A handler's reads never change the HTML around it, so they reach the root only, not the blocks.
            @root.deps |= Deps.of(event.source, scope)
            handler = @handlers_check.classify(event.source, scope, locals.keys, line: tag.line)
            id = "h#{@handlers.size + 1}"
            @handlers[id] = handler
            id
          end

          def check_model!(attr, tag, locals)
            child = @registry.component_for(tag.name)
            raise Error, "#{@path}:#{tag.line}: <#{tag.name}> has no model" if child && child.definition.model_name.nil?

            kind = scope_for(locals).lookup(attr.source.to_sym)&.fetch(:kind)
            return if kind == :state

            raise Error, "#{@path}:#{tag.line}: [(model)] needs a state, got #{attr.source}"
          end

          def if_node(node, locals)
            scoped(:if) do
              branches = node.branches.map do |condition, children|
                read(condition, locals, node.line) if condition
                [condition, visit_all(children, locals)]
              end
              node.with(branches:)
            end
          end

          def each_node(node, locals)
            scoped(:each) do
              type = type_of(read(node.collection, locals, node.line))
              inner = locals.merge(node.vars.zip([TypeMap.element(type), :integer]).to_h)
              node.with(children: visit_all(node.children, inner))
            end
          end

          def scoped(kind)
            frame = Frame.new(@seq += 1, kind, [], false, nil)
            @frames.push(frame)
            node = yield
            @frames.pop
            @closed << frame
            frame.node = frame.marked ? node.with(block: frame.seq) : node
          end

          # line is where the read is in the template: the server reads are listed with it (boto check).
          def read(source, locals, line)
            scope = scope_for(locals)
            reads = Deps.of(source, scope)
            [@root, *@frames].each { it.deps |= reads }
            result = Expression.compile(source, scope)
            return result unless result.equal?(Expression::SERVER)

            mark_owner
            @server_reads << Analysis::ServerRead.new(line:, source:)
            result
          end

          # The outermost each around the expression, else the innermost if, else the root.
          def mark_owner
            owner = @frames.find { it.kind == :each } || @frames.last || @root
            owner.marked = true
          end

          def scope_for(locals) = locals.reduce(@scope) { |scope, (name, type)| scope.with_local(name, type) }

          def type_of(result) = result.equal?(Expression::SERVER) ? nil : result.type
        end
      end
    end
  end
end
