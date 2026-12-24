# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Parses the field specs of a generator command into fields, and refuses the types a kind cannot take:
      # a schema has no references and no attachment, a model and a migration have no upload (file).
      class FieldList
        SHELL_EXPANDED = /\A(?:string|decimal)\d+\z/
        TYPE_HINT = "use #{FieldSpec::TYPES.keys.join(', ')}, [type] or the name of a schema of the project"
        REFERENCES_MESSAGE = "references only applies to model"
        FILE_MODEL_MESSAGE = "file only applies to schema (a model or migration stores an attachment)"
        ATTACHMENT_SCHEMA_MESSAGE = "attachment only applies to model and migration; " \
                                    "in a schema, use file{image/png} for an upload"
        JOB_PARAM_MESSAGE = "%<name>s cannot be a job param: job params are scalars or lists of them, " \
                            "e.g. order_id:integer"

        # namespace: the project's, which the type names resolve in; folder: its ProjectFolder, which finds the schemas.
        def initialize(namespace:, folder:)
          @namespace = namespace
          @folder = folder
        end

        def parse(specs)
          specs.map do |spec|
            field = FieldSpec.parse(spec, namespace: @namespace)
            ensure_schema!(field)
            field
          end
        end

        # Only a model can point at another model; an attachment belongs to a model, and a schema only takes an upload.
        def schema(specs)
          parse(specs).each do |field|
            raise Error, REFERENCES_MESSAGE if field.references?
            raise Error, ATTACHMENT_SCHEMA_MESSAGE if field.type.word == FieldType::ATTACHMENT
          end
        end

        # A model stores attachments; an upload (file{types}) is only a schema field.
        def model(specs)
          parse(specs).each do |field|
            raise Error, FILE_MODEL_MESSAGE if field.type.word == FieldType::FILE
          end
        end

        # A job's params travel as JSON with the queued row: scalars and lists of them, never a reference or an upload.
        def job(specs)
          parse(specs).each do |field|
            raise Error, format(JOB_PARAM_MESSAGE, name: field.name) unless FieldSpec::TYPES.key?(field.type.word)
          end
        end

        private

        # A typo such as price:decimal would otherwise become a missing constant that only fails at boot.
        def ensure_schema!(field)
          reference = field.schema_reference
          return if reference.nil? || @folder.schema?(reference)

          type = reference.delete_suffix("_#{FieldSpec::SCHEMA_SUFFIX}")
          raise Error, %(unknown type "#{type}" for field "#{field.name}" (#{TYPE_HINT})#{expansion_hint(type)})
        end

        # Unquoted, the shell turns price:decimal{10,2} into price:decimal10 price:decimal2.
        def expansion_hint(type)
          return "" unless SHELL_EXPANDED.match?(type)

          %(; the shell expands {n,m}: quote the field, as in 'price:decimal{10,2}')
        end
      end
    end
  end
end
