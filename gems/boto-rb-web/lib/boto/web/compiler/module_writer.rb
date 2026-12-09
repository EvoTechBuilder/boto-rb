# frozen_string_literal: true

require "json"

module Boto
  module Web
    module Compiler
      # The browser module of a component: render produces the HTML the server renders, and the other exports
      # are what the runtime needs to keep it in step (handlers, computeds, server blocks, deps and types).
      class ModuleWriter
        # scope is the CSS attribute of the class (nil: none); client_helpers maps each project helper that runs in
        # the browser to its compiled arrow (see ClientHelper).
        # base is relative to the module's URL: components are served at <app>/boto-web/components/<Class>.js.
        def initialize(component_class, registry: Registry.new, scope: nil, base: "../", client_helpers: {})
          @component = component_class
          @base = base
          @client_helpers = client_helpers
          @helper_names = client_helpers.keys.freeze
          @scope = TypeScope.new(component_class, helpers: @helper_names)
          @result = Analysis.new(component_class, registry:, scope:, helpers: @helper_names).call
        end

        def source
          [imports, helpers_export, render_export, handlers_export, computeds_export, blocks_export, deps_export,
           types_export, live_export, stores_export].join("\n") + "\n"
        end

        private

        def imports
          <<~JS
            import { D } from "#{@base}template/decimal.js";
            import { R } from "#{@base}template/ruby.js";
            import { H } from "#{@base}template/helpers.js";
            import { esc, attr, boolAttr, classAttr, styleAttr, localsAttr } from "#{@base}template/html.js";
            import { dehydrate } from "#{@base}template/hydrate.js";
          JS
        end

        # P is the project's client helpers, called by the template as P.name(...), as H holds the series ones.
        def helpers_export
          entries = @client_helpers.map { |name, js| "#{name}: #{js}" }
          "const P = Object.freeze({ #{entries.join(", ")} });\n"
        end

        def render_export = "export const render = ($) => `#{TemplateJs.new(@result, @scope).call}`;\n"

        def handlers_export = "export const handlers = #{HandlersJs.new(@result, @component).call};\n"

        def computeds_export
          entries = @component.definition.computeds.filter_map do |name|
            node = ComputedBody.of(@component, name) or next

            result = Expression.compile_node(node, TypeScope.new(@component, helpers: @helper_names))
            "#{name}: ($) => #{result.js}" unless result.equal?(Expression::SERVER)
          end
          "export const computeds = { #{entries.join(", ")} };\n"
        end

        def blocks_export
          blocks = @result.blocks.values.to_h { [_1.id, _1.deps.map(&:to_s)] }
          "export const blocks = #{JSON.generate(blocks)};\n"
        end

        def deps_export = "export const deps = #{JSON.generate(@result.deps.map(&:to_s))};\n"

        def types_export
          declared = [*@component.definition.inputs.values, *@component.definition.states.values]
          types = declared.to_h { [_1.name.to_s, TypeShape.describe(TypeMap.of(_1.declared_type))] }
          params = @component.declared_params.to_h { |name, type| [name.to_s, TypeShape.describe(TypeMap.of(type))] }
          "export const types = #{JSON.generate(types.merge(params))};\n"
        end

        # The states the browser keeps in its storage, with the key the runtime reads and writes (see component/store).
        def stores_export
          stores = @component.definition.states.values.filter_map do |state|
            next unless Boto::Component::Store::BROWSER_KINDS.include?(state.store)

            key = Boto::Component::Store.browser_key(@component.name, state)
            [state.name.to_s, { store: state.store.to_s, key: }]
          end
          "export const stores = #{JSON.generate(stores.to_h)};\n"
        end

        # A view that subscribes is live: the runtime asks it to refresh on each channel event.
        def live_export = "export const live = #{!@component.definition.channels_block.nil?};\n"
      end
    end
  end
end
