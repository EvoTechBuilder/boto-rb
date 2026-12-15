# frozen_string_literal: true

require "erb"

module Boto
  module CLI
    module Generators
      # Turns a kind, a name and its fields into the files to write: the source file and, optionally, its test.
      class Blueprint
        TEMPLATES_ROOT = File.expand_path("../../../../templates/generate", __dir__)
        TEMPLATE_TRIM_MODE = "-"
        SOURCE_TEMPLATE = "file.rb.erb"
        TEST_TEMPLATE = "test.rb.erb"
        TEST_DIR = "test"
        TEST_SUFFIX = "_test"
        TEST_CLASS_SUFFIX = "Test"
        # The dispatch by kind: the layout kind of its folder, and the suffix of the names (nil for none).
        # flat_message: the kind's names are single words, so a folder in the name is refused with this message.
        KINDS = {
          "schema" => { layout: :schemas, suffix: "schema" },
          "model" => { layout: :models, suffix: nil },
          "endpoint" => { layout: :endpoints, suffix: nil },
          "operation" => {
            layout: :operations, suffix: nil,
            flat_message: "operation names are verbs without folders, e.g. create_product"
          },
          "view" => { layout: :views, suffix: nil },
          "component" => {
            layout: :components, suffix: nil,
            flat_message: "component names are flat, one selector each, e.g. cart"
          }
        }.freeze

        attr_reader :kind, :item, :fields

        def initialize(kind, name:, fields:, namespace:, layout:)
          @kind = kind
          @settings = KINDS.fetch(kind)
          @layout = layout
          @item = named(name, namespace)
          @fields = fields
        end

        def constant = item.constant

        def files(with_test:)
          return [source_file] unless with_test

          [source_file, test_file]
        end

        private

        def named(name, namespace)
          flat_message = @settings[:flat_message]
          raise Error, flat_message if flat_message && name.include?("/")

          constant_name = ConstantName.new(name, namespace: namespace)
          suffix = @settings[:suffix]
          suffix ? constant_name.with_suffix(suffix) : constant_name
        end

        def folder = @layout.folder(@settings.fetch(:layout))

        def source_file
          GeneratedFile.new(path: File.join(folder, "#{item.relative_path}.rb"), content: render(SOURCE_TEMPLATE))
        end

        def test_file
          path = File.join(TEST_DIR, @layout.test_folder(@settings.fetch(:layout)),
                           "#{item.relative_path}#{TEST_SUFFIX}.rb")
          GeneratedFile.new(path: path, content: render(TEST_TEMPLATE))
        end

        def render(template)
          self.class.render(kind, template, locals)
        end

        def self.render(kind, template, locals)
          source = File.read(File.join(TEMPLATES_ROOT, kind, template), encoding: Encoding::UTF_8)
          ERB.new(source, trim_mode: TEMPLATE_TRIM_MODE).result_with_hash(locals)
        end

        def locals
          {
            constant: item.constant,
            test_class: "#{item.constant}#{TEST_CLASS_SUFFIX}",
            declarations: fields.map(&:declaration),
            members: fields.map { ":#{it.name}" }.join(", ")
          }
        end
      end
    end
  end
end
