# frozen_string_literal: true

module Boto
  class Model
    # Writes the per-class methods as source, once, at compile!. Each field gets its own reader and
    # the initialize reads fields by position, so a request runs no reflection.
    class Compiler
      def initialize(model)
        @model = model
        @definitions = model.field_definitions
      end

      def compile
        @model.class_eval(instance_source, __FILE__, __LINE__)
        self
      end

      private

      def instance_source
        <<~RUBY
          attr_reader #{names.map { |name| ":#{name}" }.join(", ")}

          def initialize(**attrs)
            definitions = self.class.field_definitions
            errors = []
            ::Boto::Model::Check.unknown_keys(attrs, self.class.field_names, errors)
            #{assignments}
            raise ::Boto::Model::Invalid.new(errors) unless errors.empty?

            freeze
          end

          def to_h
            { #{pairs} }
          end

          def deconstruct_keys(_keys) = to_h

          def deconstruct = to_h.values
        RUBY
      end

      def names
        @definitions.map(&:name)
      end

      def assignments
        @definitions.each_with_index.map do |definition, index|
          "@#{definition.name} = ::Boto::Model::Check.field(definitions[#{index}], attrs, errors)"
        end.join("\n")
      end

      def pairs
        names.map { |name| "#{name}: @#{name}" }.join(", ")
      end
    end
  end
end
