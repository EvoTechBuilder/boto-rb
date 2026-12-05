# frozen_string_literal: true

require "json"

module Boto
  module Web
    module Compiler
      # The browser module of a component: render produces the HTML the server renders, and the other exports
      # are what the runtime needs to keep it in step (handlers, computeds, server blocks, deps and types).
      class ModuleWriter
        # scope is the CSS attribute of the class (nil: none); helpers are the project's client helpers, task 8b.
        def initialize(component_class, registry: Registry.new, scope: nil, base: "/boto-web/", helpers: [])
          raise ArgumentError, "client helpers are not supported yet (task 8b)" if helpers.any?

          @component = component_class
          @base = base
          @scope = TypeScope.new(component_class)
          @result = Analysis.new(component_class, registry:, scope:).call
        end

        def source
          [imports, render_export, handlers_export, computeds_export, blocks_export, deps_export, types_export,
           live_export].join("\n") + "\n"
        end

        private

        def imports
          <<~JS
            import { D } from "#{@base}decimal.js";
            import { R } from "#{@base}ruby.js";
            import { H } from "#{@base}helpers.js";
            import { esc, attr, boolAttr, classAttr, styleAttr, localsAttr } from "#{@base}html.js";
            import { dehydrate } from "#{@base}hydrate.js";
          JS
        end

        def render_export = "export const render = ($) => `#{TemplateJs.new(@result, @scope).call}`;\n"

        def handlers_export = "export const handlers = #{HandlersJs.new(@result).call};\n"

        def computeds_export
          entries = @component.definition.computeds.filter_map do |name|
            node = ComputedBody.of(@component, name) or next

            result = Expression.compile_node(node, TypeScope.new(@component))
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
          "export const types = #{JSON.generate(types)};\n"
        end

        # A view that subscribes is live: the runtime asks it to refresh on each channel event.
        def live_export = "export const live = #{!@component.definition.channels_block.nil?};\n"
      end
    end
  end
end
