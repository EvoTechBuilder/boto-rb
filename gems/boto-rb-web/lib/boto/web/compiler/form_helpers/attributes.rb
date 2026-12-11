# frozen_string_literal: true

require "bigdecimal"

module Boto
  module Web
    module Compiler
      class FormHelpers
        # The HTML attributes of a field's control, read from the field and the JSON Schema of its type. Markup merges
        # the call's options over them, so the attributes the template passes win.
        class Attributes
          INPUT_TYPES = {
            Integer => "number", BigDecimal => "number", Float => "number",
            Boto::Boolean => "checkbox", Date => "date", Time => "datetime-local"
          }.freeze
          DEFAULT_INPUT_TYPE = "text"
          # JSON Schema keyword => HTML attribute. The JSON pattern is already anchored with ^ and $, as HTML expects.
          RESTRICTIONS = {
            "minimum" => "min", "maximum" => "max", "minLength" => "minlength", "maxLength" => "maxlength",
            "pattern" => "pattern"
          }.freeze
          # A textarea has no number, date or pattern: only its length is a restriction the browser checks.
          TEXTAREA_RESTRICTIONS = %w[minlength maxlength].freeze
          SCALE = "x-boto-scale"

          def self.id_of(form, field) = "#{form.name}_#{field.name}"

          def initialize(field, form)
            @field = field
            @form = form
            @schema = field.type.json_schema
          end

          def input
            type = INPUT_TYPES.fetch(@field.declared_type, DEFAULT_INPUT_TYPE)
            base.merge({ "type" => type }, restrictions, control)
          end

          def textarea
            base.merge(restrictions.slice(*TEXTAREA_RESTRICTIONS), control)
          end

          def checkbox
            base.merge({ "type" => "checkbox" }, control.except("required"))
          end

          def select = base.merge(control)

          private

          def base = { "name" => @field.name.to_s, "id" => id }

          def id = self.class.id_of(@form, @field)

          def control
            {
              "required" => @field.required,
              "[(model)]" => @field.name.to_s,
              "[attr.aria-invalid]" => "#{@form.field_error_state(@field)} ? true : nil",
              "aria-describedby" => "#{id}-error"
            }
          end

          def restrictions
            found = @schema.slice(*RESTRICTIONS.keys).to_h { |key, value| [RESTRICTIONS.fetch(key), text(value)] }
            scale = @schema[SCALE]
            scale ? found.merge("step" => step(scale)) : found
          end

          # The step of a decimal with a scale of 2 is 0.01, and of a scale of 0 is 1.
          def step(scale) = format("%.#{scale}f", 10.0**-scale)

          def text(value) = value.is_a?(BigDecimal) ? value.to_s("F") : value
        end
      end
    end
  end
end
