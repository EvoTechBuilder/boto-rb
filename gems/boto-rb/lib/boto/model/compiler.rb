# frozen_string_literal: true

module Boto
  class Model
    # Writes the per-class methods as source, once, at compile!. Each field and relationship gets its own
    # reader and the initialize reads them by position, so a request runs no reflection.
    class Compiler
      def initialize(model)
        @model = model
        @definitions = model.field_definitions
        @associations = model.associations
      end

      def compile
        @model.class_eval(instance_source, __FILE__, __LINE__)
        self
      end

      private

      def instance_source
        <<~RUBY
          attr_reader #{names.map { |name| ":#{name}" }.join(", ")}
          #{association_readers}

          def initialize(**attrs)
            definitions = self.class.field_definitions
            #{association_locals}
            errors = []
            ::Boto::Model::Check.unknown_keys(attrs, self.class.input_names, errors)
            #{association_assignments}
            #{assignments}
            raise ::Boto::Model::Invalid.new(errors) unless errors.empty?

            freeze
          end

          def to_h
            { #{pairs} }
          end

          def association_values
            { #{association_pairs} }
          end

          def deconstruct_keys(_keys) = to_h

          def deconstruct = to_h.values
        RUBY
      end

      def names
        @definitions.map(&:name)
      end

      def association_readers
        @associations.map do |association|
          <<~RUBY
            def #{association.name}
              ::Boto::Model::Association.read(#{association.ivar_name}, :#{association.name})
            end
          RUBY
        end.join
      end

      # Without relationships the local would be unused, and Ruby warns about it on every boot.
      def association_locals
        return "" if @associations.empty?

        "associations = self.class.associations"
      end

      def association_assignments
        @associations.each_with_index.map do |association, index|
          "#{association.ivar_name} = ::Boto::Model::AssociationCheck.loaded(associations[#{index}], attrs, errors)"
        end.join("\n")
      end

      def assignments
        @definitions.each_with_index.map { |definition, index| assignment(definition, index) }.join("\n")
      end

      def assignment(definition, index)
        owner = @associations.index { _1.belongs_to? && _1.key == definition.name }
        return "@#{definition.name} = ::Boto::Model::Check.field(definitions[#{index}], attrs, errors)" unless owner

        association = @associations[owner]
        "@#{definition.name} = ::Boto::Model::AssociationCheck.foreign_key(definitions[#{index}], " \
          "associations[#{owner}], #{association.ivar_name}, attrs, errors)"
      end

      def pairs
        names.map { |name| "#{name}: @#{name}" }.join(", ")
      end

      def association_pairs
        @associations.map { |association| "#{association.name}: #{association.ivar_name}" }.join(", ")
      end
    end
  end
end
