# frozen_string_literal: true

require "erb"
require "json"

module Boto
  module Web
    # Renders a component's HTML on the server, from the same template the browser runs.
    # Each class is analyzed and compiled to ERB once; each block gets its own ERB, for the "block" request.
    class Renderer
      Compiled = Data.define(:result, :context)

      attr_reader :helpers

      # registry finds the child components; scope maps a class to its CSS scope attribute (nil: none);
      # helpers are modules whose methods the templates can call, next to the series helpers;
      # client_helper_names are the ones that also run in the browser, so the analysis splits blocks the same way.
      def initialize(snapshot:, registry: Registry.new, scope: nil, helpers: [], client_helper_names: [])
        @snapshot = snapshot
        @registry = registry
        @scope = scope
        @helpers = helpers.freeze
        @client_helper_names = client_helper_names.freeze
        @compiled = {}
      end

      def render(instance, content: "")
        context_class(instance.class).new(instance, self, content:).__render__
      end

      def render_root(instance, tag:, path:, attrs: "", content: "")
        snapshot = Html.escape(@snapshot.dump(instance))
        %(<#{tag} data-component="#{instance.class.name}" data-path="#{Html.escape(path)}" data-snapshot="#{snapshot}"#{attrs}>) +
          render(instance, content:) + "</#{tag}>"
      end

      # The child's inputs ride in data-inputs, so the browser refreshes them after each morph of the parent.
      # shortcut: sources run one after another; run them with Boto.concurrently once the render collects children before mounting
      def render_child(klass, inputs:, tag:, path:, attrs:, invoker: nil, content: "")
        instance = klass.build(invoker:, **inputs)
        render_root(instance, tag:, path:, content:,
                              attrs: attrs + Html.attr("data-inputs", inputs_json(instance, inputs)))
      end

      def render_block(instance, id)
        check_block!(instance.class, id)
        context_class(instance.class).new(instance, self).public_send(block_method(id))
      end

      def component_for(selector)
        @registry.component_for(selector) or raise ArgumentError, "no component for #{selector}"
      end

      # The analyzed tree and blocks of a class, cached: the dispatcher reads blocks and child tags from it.
      def analysis(klass) = compiled(klass).result

      # The class the templates of klass run in: built on the first use, then only instantiated.
      def context_class(klass) = compiled(klass).context

      private

      def compiled(klass)
        @compiled[klass] ||= begin
          result = Compiler::Analysis.new(klass, registry: @registry, scope: scope_for(klass),
                                                 helpers: @client_helper_names).call
          Compiled.new(result:, context: build_context(klass, result))
        end
      end

      def build_context(klass, result)
        RenderContext.subclass(klass, helpers: @helpers, file: klass.name.to_s, codes: template_codes(result))
      end

      # The whole component is __render__; each server block has its own method, so a block renders alone.
      def template_codes(result)
        codes = { __render__: ERB.new(ErbSource.new(result).component).src }
        result.blocks.values.each_with_object(codes) do |block, all|
          all[block_method(block.id)] = ERB.new(ErbSource.block(result, block)).src
        end
      end

      def block_method(id) = :"__render_block_#{id}__"

      def check_block!(klass, id)
        return if compiled(klass).result.blocks.values.any? { _1.id == id }

        raise ArgumentError, "unknown block #{id} in #{klass.name}"
      end

      def scope_for(klass) = @scope&.call(klass)

      # The same values the snapshot's "i" holds, so the browser reads them back with the same types.
      def inputs_json(instance, given) = JSON.generate(Snapshot::Inputs.child_dump(instance, given))
    end
  end
end
