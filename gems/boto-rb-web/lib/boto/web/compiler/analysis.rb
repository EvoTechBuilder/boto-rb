# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      # What a component's template needs at render time: the tree with its tags annotated, the handlers
      # (h1, h2...) and the server blocks (b1, b2...), numbered in document order.
      class Analysis
        # pieces: Strings (HTML) and Directives::Tag, in order.
        Markup = Data.define(:pieces)
        # kind is :action or :assign; locals are the block locals the handler reads; scope types them for the writer.
        Handler = Data.define(:kind, :source, :locals, :scope)
        # node is the If/Each node (or the array of nodes, for the root block).
        Block = Data.define(:id, :deps, :node)
        # A component tag with content: id names the ERB variable that holds the content's HTML; children are the parent's nodes.
        ChildContent = Data.define(:id, :tag, :children)
        # A read the browser cannot run: line is in the template, source is the Ruby expression.
        ServerRead = Data.define(:line, :source)
        IgnoredAttribute = Data.define(:line, :tag, :name)
        # blocks is keyed by the node's seq: 0 is the root. deps are all the states, inputs and computeds read.
        # scope is the attribute every tag gets when the component has a .css (nil otherwise), given by the caller.
        # server_reads are the reads outside the browser subset, in document order.
        # ignored_attributes are the ones on a component's tag that reach nothing, in document order.
        Result = Data.define(:tree, :handlers, :blocks, :deps, :scope, :server_reads, :ignored_attributes)

        # registry finds the child components by their selector; path is the component's template;
        # helpers are the names of the project's client helpers, which an expression may call in the browser.
        def initialize(component_class, registry: Registry.new, path: registry.template_path(component_class),
                       scope: nil, helpers: [])
          @component = component_class
          @registry = registry
          @path = path
          @scope = scope
          @helpers = helpers
        end

        def call
          tree = Template.parse(source, path: @path)
          walker = Walker.new(@component, registry: @registry, path: @path, helpers: @helpers)
          nodes = walker.call(tree)
          Result.new(tree: nodes, handlers: walker.handlers, blocks: walker.blocks, deps: walker.deps, scope: @scope,
                     server_reads: walker.server_reads, ignored_attributes: walker.ignored_attributes)
        end

        private

        # The template is UTF-8 whatever the locale says: a US-ASCII read fails on any accented text.
        def source
          text = File.read(@path, encoding: "UTF-8")
          return text unless form_view?

          FormHelpers.rewrite(text, path: @path, view: @component, registry: @registry)
        end

        def form_view? = @component < Boto::View && !@component.definition.forms.empty?
      end
    end
  end
end
