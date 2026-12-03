# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # Finds the repository of a model by convention: Catalogo::Category is read by Catalogo::CategoryRepository.
      # A model of a library has no repository there (a library has no database), so the project that points to
      # it stores it: from Sales::Order, Catalog::Product is read by Sales::ProductRepository (entity Catalog::Product).
      module ModelLookup
        SUFFIX = "Repository"
        SEPARATOR = "::"

        module_function

        def find(model, from: nil)
          repository?(constant(path(model))) || stored_by(model, from)
        end

        def repository_for!(model, from: nil)
          find(model, from:) || raise(MissingDeclarationError, missing_message(model))
        end

        def path(model) = "#{model.name}#{SUFFIX}"

        def stored_by(model, from)
          return if from.nil?

          namespace = from.name.partition(SEPARATOR).first
          repository = repository?(constant("#{namespace}#{SEPARATOR}#{model.name.rpartition(SEPARATOR).last}#{SUFFIX}"))
          # By name: a reload (dev, or boto check booting each app) gives the model a new class object.
          repository if repository&.entity_class&.name == model.name
        end

        def repository?(candidate) = (candidate if candidate.is_a?(Class) && candidate < Repository)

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
