# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns `boto generate job <project> <name> [fields]` into the job under its jobs folder and its test, which
      # performs it once with perform_now. Each field is a param, declared as an endpoint declares its own.
      class JobBlueprint
        KIND = "job"
        FOLDER = "jobs"
        TEST_SUFFIX = "_test"
        TEST_CLASS_SUFFIX = "Test"
        # A sample value per scalar type, for the test's perform_now call; list types take an empty array.
        SAMPLE_VALUES = {
          "String" => '"text"', "Integer" => "1", "Float" => "1.5", "BigDecimal" => 'BigDecimal("1")',
          "Boto::Boolean" => "true", "Date" => '"2026-01-01"', "Time" => '"2026-01-01T00:00:00Z"',
          "Boto::LocalTime" => '"2026-01-01T00:00:00"', "Boto::Json" => "{}",
          "Boto::Uuid" => '"00000000-0000-0000-0000-000000000000"'
        }.freeze
        EMPTY_LIST = "[]"

        # requirements: the JobRequirements of the project, whose notes the command prints.
        def initialize(name:, namespace:, fields:, layout:, requirements:)
          @item = ConstantName.new(name, namespace: "#{namespace}::#{FOLDER.capitalize}")
          @fields = fields
          @layout = layout
          @requirements = requirements
        end

        def constant = @item.constant

        def files(with_test:)
          return [source_file] unless with_test

          [source_file, test_file]
        end

        def report = @requirements.notes

        private

        def folder = FreeFolder.new(layout: @layout, name: FOLDER)

        def source_file
          GeneratedFile.new(path: File.join(folder.path, "#{@item.relative_path}.rb"), content: render("file.rb.erb"))
        end

        def test_file
          GeneratedFile.new(path: File.join(folder.test_path, "#{@item.relative_path}#{TEST_SUFFIX}.rb"),
                            content: render("test.rb.erb"))
        end

        def render(template) = Blueprint.render(KIND, template, locals)

        def locals
          {
            constant: constant,
            test_class: "#{constant}#{TEST_CLASS_SUFFIX}",
            declarations: @fields.map { it.declaration("param") },
            arguments: arguments,
            sample: @fields.map { "#{it.name}: #{SAMPLE_VALUES.fetch(it.type_source, EMPTY_LIST)}" }.join(", ")
          }
        end

        def arguments
          return "" if @fields.empty?

          required, optional = @fields.partition(&:required)
          "(#{[*required, *optional].map { keyword(it) }.join(', ')})"
        end

        # An optional field defaults to nil, as its param does not require it.
        def keyword(field)
          field.required ? "#{field.name}:" : "#{field.name}: nil"
        end
      end
    end
  end
end
