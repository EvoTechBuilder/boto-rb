# frozen_string_literal: true

module Boto
  class Model
    # Finds the models a project defines under its namespace. It walks the constants instead of keeping a
    # registry, so a project unload removes its models from the search with the constants.
    module Discovery
      module_function

      def models_in(namespace)
        namespace.constants(false).flat_map { models_of(namespace, _1) }
      end

      def models_of(namespace, const)
        value = namespace.const_get(const, false)
        return [] unless value.is_a?(Module) && value.name&.start_with?("#{namespace.name}::")
        return [value] if value < Model

        models_in(value)
      end
    end
  end
end
