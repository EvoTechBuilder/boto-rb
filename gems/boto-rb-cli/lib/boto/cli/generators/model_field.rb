# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # One field of `boto g model`, as the model declares it and as its migration column creates it.
      class ModelField
        # An attachment is stored as its JSON value: the service, key, filename, content type, size and checksum.
        ATTACHMENT_COLUMN = "json"
        # A local_time is stored in a plain time column; the model converts it to the application's zone.
        COLUMN_TYPES = { "local_time" => "time" }.freeze

        attr_reader :spec

        def initialize(spec)
          @spec = spec
        end

        def name = spec.name
        def type_source = spec.type_source
        def required? = spec.required
        def references? = spec.references?

        # The attribute the model reads: a reference stores its foreign key.
        def key = references? ? "#{name}_id" : name

        def size = spec.type.options[:size]

        # The line in the model body: a field declaration, or a belongs_to for a reference.
        def line = references? ? belongs_to : declaration

        def declaration = "field :#{name}, #{type_source}#{suffix(declaration_arguments)}"

        def belongs_to = "belongs_to :#{name}#{suffix(belongs_to_arguments)}"

        # A model of another project is named by its constant, as the runtime's belongs_to expects.
        def belongs_to_arguments
          [("model: \"#{target}\"" if spec.owner), ("required: false" unless required?)].compact
        end

        def target = ConstantName.new(name, namespace: Boto::Project.namespace_for(spec.owner)).constant

        def column = "t.#{column_type} :#{name}#{suffix(column_arguments)}"

        private

        def suffix(arguments) = arguments.map { ", #{it}" }.join

        def declaration_arguments = [("required: false" unless required?), *constraints].compact

        # The text flag is the model's own: the schema declares a text field as a plain String.
        def constraints
          spec.type.word == "text" ? [*spec.constraints, "text: true"] : spec.constraints
        end

        def column_type
          return FieldType::REFERENCES if references?

          return ATTACHMENT_COLUMN if spec.type.word == FieldType::ATTACHMENT

          COLUMN_TYPES.fetch(spec.type.word, spec.type.word)
        end

        def column_arguments
          return [("null: true" unless required?)].compact if references?

          [("null: false" if required?), *options_arguments].compact
        end

        def options_arguments = spec.type.options.map { |key, value| "#{key}: #{value}" }
      end
    end
  end
end
