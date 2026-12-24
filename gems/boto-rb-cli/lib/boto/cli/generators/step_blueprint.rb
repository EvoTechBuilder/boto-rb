# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns `boto generate step <project> <name>` into a chunked step and its three parts: a reader, a processor and
      # a writer, each in its own folder under the same name. The processor gets a test; the others are left to the
      # project.
      class StepBlueprint
        KIND = "step"
        PARTS = {
          steps: ["steps", "step.rb.erb"],
          readers: ["readers", "reader.rb.erb"],
          processors: ["processors", "processor.rb.erb"],
          writers: ["writers", "writer.rb.erb"]
        }.freeze
        TEST_SUFFIX = "_test"
        TEST_CLASS_SUFFIX = "Test"

        # requirements: the JobRequirements of the project, whose notes the command prints.
        def initialize(name:, namespace:, layout:, requirements:)
          @name = name
          @layout = layout
          @requirements = requirements
          @constants = PARTS.keys.to_h { [it, ConstantName.new(name, namespace: "#{namespace}::#{it.capitalize}")] }
        end

        def constant = @constants.fetch(:steps).constant

        def files(with_test:)
          written = PARTS.map { |part, (folder, template)| part_file(part, folder, template) }
          return written unless with_test

          [*written, processor_test_file]
        end

        def report = @requirements.notes

        private

        def part_file(part, folder, template)
          path = File.join(FreeFolder.new(layout: @layout, name: folder).path, "#{@name}.rb")
          GeneratedFile.new(path: path, content: render(template, part))
        end

        def processor_test_file
          path = File.join(FreeFolder.new(layout: @layout, name: "processors").test_path, "#{@name}#{TEST_SUFFIX}.rb")
          GeneratedFile.new(path: path, content: render("processor_test.rb.erb", :processors))
        end

        def render(template, part)
          constant = @constants.fetch(part).constant
          Blueprint.render(KIND, template, constant: constant, test_class: "#{constant}#{TEST_CLASS_SUFFIX}",
                                           parts: constants)
        end

        def constants = @constants.transform_values(&:constant)
      end
    end
  end
end
