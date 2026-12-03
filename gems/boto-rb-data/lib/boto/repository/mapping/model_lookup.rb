# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # Finds the repository of a model by convention: Catalogo::Category is read by Catalogo::CategoryRepository.
      module ModelLookup
        SUFFIX = "Repository"

        module_function

        def find(model)
          repository = constant(path(model))
          repository if repository.is_a?(Class) && repository < Repository
        end

        def repository_for!(model)
          find(model) || raise(MissingDeclarationError, missing_message(model))
        end

        def path(model) = "#{model.name}#{SUFFIX}"

        def missing_message(model)
          "#{model} has no repository; declare #{path(model)} with `entity #{model}`"
        end

        # Walks the segments with inherit off, so a top-level constant cannot stand in for a namespaced one.
        def constant(path)
          path.split("::").reduce(Object) do |scope, segment|
            return nil unless scope.const_defined?(segment, false)

            scope.const_get(segment, false)
          end
        end
      end
    end
  end
end
