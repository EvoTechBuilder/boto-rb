# frozen_string_literal: true

require "json"

module Boto
  module Web
    module Compiler
      class ModuleWriter
        # One element of the template as template-literal text, with the attributes in the server's order.
        class TagJs
          BOOLEAN_PROPERTIES = Renderer::ErbSource::BOOLEAN_PROPERTIES

          def initialize(result, scope, loops)
            @result = result
            @scope = scope
            @loops = loops
          end

          def element(tag, content = "")
            return child(tag, content) if tag.child

            "<#{tag.name}#{parts(tag).join}>"
          end

          private

          def parts(tag)
            statics = tag.attributes.grep(Directives::Static)
            [*scope_parts, *static_parts(statics), *event_parts(tag), *locals_part(tag), *class_part(tag, statics),
             *style_part(tag, statics), *value_parts(tag, statics)]
          end

          # A child is the element the server renders in its place; content is the parent's, already template-literal text.
          def child(tag, content)
            path = [tag.slot.to_s, *@loops.map { "${#{it}}" }].join(".")
            attrs = [*event_parts(tag), *locals_part(tag), *track_part(tag), *model_attrs(tag), *inputs_part(tag)].join

            %(<#{tag.name} data-component="#{tag.child.name}" data-path="#{tag.name}:#{path}"#{attrs}>#{content}</#{tag.name}>)
          end

          # The data-inputs the server writes on a child: every declared input in order, its default (or null) when
          # the parent does not pass it.
          def inputs_part(tag)
            bound = tag.attributes.grep(Directives::Directive).select { it.kind == :property }.to_h { [it.name.to_s, it] }
            entries = Snapshot::Inputs.items(tag.child).map { input_entry(it, bound[it.name.to_s]) }

            [%(${attr("data-inputs", JSON.stringify({ #{[*entries, *model_entry(tag)].join(', ')} }))})]
          end

          # The bound model travels with the inputs, as the state the parent's value is written to (see Snapshot::Inputs).
          def model_entry(tag)
            binding = model_binding(tag)
            return [] unless binding

            [input_entry(tag.child.definition.states.fetch(tag.child.definition.model_name), binding)]
          end

          def track_part(tag) = directives(tag).select { it.kind == :track }.map { track_attr(it) }

          def track_attr(dir) = "${attr(\"data-key\", (#{js_of(dir)}))}"

          def model_attrs(tag)
            binding = model_binding(tag)
            return [] unless binding

            [%( data-model="#{binding.source}" data-model-name="#{tag.child.definition.model_name}")]
          end

          def model_binding(tag) = directives(tag).find { it.kind == :model }

          def input_entry(item, binding)
            name = JSON.generate(item.name.to_s)
            return "#{name}: #{default_json(item)}" if binding.nil?

            shape = JSON.generate(TypeShape.describe(TypeMap.of(item.declared_type)))
            "#{name}: dehydrate(#{shape}, (#{js_of(binding)}))"
          end

          # As the server dumps it, so both renders write the same data-inputs.
          def default_json(item) = item.default.nil? ? "null" : JSON.generate(item.type.dump(item.default))

          def scope_parts = @result.scope ? [Js.text(" #{@result.scope}")] : []

          def static_parts(statics)
            statics.reject { %w[class style].include?(it.name) }.map do |static|
              Js.text(static.value == true ? " #{static.name}" : %( #{static.name}="#{static.value}"))
            end
          end

          def event_parts(tag)
            events = directives(tag).select { it.kind == :event }
            return [] if events.empty?

            entries = events.map { "#{[it.name, *it.modifiers].join('.')}:#{it.handler}" }
            [%( data-on="#{entries.join(' ')}")]
          end

          def locals_part(tag)
            names = directives(tag).select do
              it.kind == :event
            end.flat_map { @result.handlers.fetch(it.handler).locals }.uniq
            return [] if names.empty?

            ["${localsAttr({ #{names.map { "#{it}: #{it}" }.join(', ')} })}"]
          end

          def class_part(tag, statics) = bound_part("classAttr", "class", %i[class class_map], tag, statics)

          def style_part(tag, statics) = bound_part("styleAttr", "style", %i[style], tag, statics)

          # The static text keeps its own names; the bindings add theirs (or their declarations) after it.
          def bound_part(helper, name, kinds, tag, statics)
            bindings = directives(tag).select { kinds.include?(it.kind) }
            static = static_text(statics, name)
            return [] if static.nil? && bindings.empty?

            ["${#{helper}(#{JSON.generate(static)}, [#{bindings.map { pair(it) }.join(', ')}])}"]
          end

          def pair(binding)
            js = Js.value(binding.source, @scope).js
            return "...Object.entries((#{js}))" if binding.kind == :class_map

            "[#{JSON.generate(binding.name)}, (#{js})]"
          end

          def static_text(statics, name)
            value = statics.find { it.name == name }&.value
            value.is_a?(String) ? value : nil
          end

          def value_parts(tag, statics)
            directives(tag).flat_map do |dir|
              case dir.kind
              when :property then ["${#{property_helper(dir.name)}(#{JSON.generate(dir.name)}, (#{js_of(dir)}))}"]
              when :attribute then ["${attr(#{JSON.generate(dir.name)}, (#{js_of(dir)}))}"]
              when :track then [track_attr(dir)]
              when :model then model_parts(dir, statics)
              else []
              end
            end
          end

          def property_helper(name) = BOOLEAN_PROPERTIES.include?(name) ? "boolAttr" : "attr"

          def model_parts(dir, statics)
            checkbox = statics.any? { it.name == "type" && it.value == "checkbox" }
            value = checkbox ? %(${boolAttr("checked", (#{js_of(dir)}))}) : %(${attr("value", (#{js_of(dir)}))})
            [Js.text(%( data-model="#{dir.source}")), value]
          end

          def js_of(dir) = Js.value(dir.source, @scope).js

          def directives(tag) = tag.attributes.grep(Directives::Directive)
        end
      end
    end
  end
end
