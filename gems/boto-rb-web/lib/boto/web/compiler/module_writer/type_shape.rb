# frozen_string_literal: true

module Boto
  module Web
    module Compiler
      class ModuleWriter
        # The shape of a type as the runtime converts it: scalars by name, lists and schemas recursively.
        # The module's types export and the child inputs of a template both use it.
        module TypeShape
          SCALAR_NAMES = TypeMap::SCALARS.values.freeze

          module_function

          def describe(type)
            return { "list" => describe(type[1]) } if TypeMap.list_type?(type)
            return { "schema" => schema_fields(type[1]) } if TypeMap.schema_type?(type)

            SCALAR_NAMES.include?(type) ? type.to_s : "any"
          end

          def schema_fields(schema)
            schema.fields.to_h { [it.key, describe(TypeMap.of(it.declared_type))] }
          end
        end
      end
    end
  end
end
