# frozen_string_literal: true

require "erb"
require "json"

module Boto
  module Web
    # Renders a component's HTML on the server, from the same template the browser runs.
    # Each class is analyzed and compiled to ERB once; each block gets its own ERB, for the "block" request.
    class Renderer
      Compiled = Data.define(:result, :code)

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
        @block_code = {}
      end

      def render(instance)
        RenderContext.new(instance, self).run(compiled(instance.class).code)
      end

      def render_root(instance, tag:, path:, attrs: "")
        snapshot = Html.escape(@snapshot.dump(instance))
        %(<#{tag} data-component="#{instance.class.name}" data-path="#{Html.escape(path)}" data-snapshot="#{snapshot}"#{attrs}>) +
          render(instance) + "</#{tag}>"
      end

      # The child's inputs ride in data-inputs, so the browser refreshes them after each morph of the parent.
      def render_child(klass, inputs:, tag:, path:, attrs:)
        instance = klass.build(**inputs)
        render_root(instance, tag:, path:, attrs: attrs + Html.attr("data-inputs", inputs_json(instance)))
      end

      def render_block(instance, id)
        RenderContext.new(instance, self).run(block_code(instance.class, id))
      end

      def component_for(selector)
        @registry.component_for(selector) or raise ArgumentError, "no component for #{selector}"
      end

      # The analyzed tree and blocks of a class, cached: the dispatcher reads blocks and child tags from it.
      def analysis(klass) = compiled(klass).result

      private

      def compiled(klass)
        @compiled[klass] ||= begin
          result = Compiler::Analysis.new(klass, registry: @registry, scope: scope_for(klass),
                                                 helpers: @client_helper_names).call
          Compiled.new(result:, code: ERB.new(ErbSource.new(result).component).src)
        end
      end

      def scope_for(klass) = @scope&.call(klass)

      def block_code(klass, id)
        result = compiled(klass).result
        block = result.blocks.values.find { _1.id == id } or raise ArgumentError, "unknown block #{id} in #{klass.name}"

        @block_code[[klass, id]] ||= ERB.new(ErbSource.block(result, block)).src
      end

      # The same values the snapshot's "i" holds, so the browser reads them back with the same types.
      def inputs_json(instance) = JSON.generate(Snapshot::Inputs.dump(instance))
    end
  end
end
