# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns `boto generate repository <project> <entity>` into the repository file and its test.
      class RepositoryBlueprint
        # A model the repository wraps: its name in the project that owns it, and its constant there.
        ModelRef = Data.define(:name, :constant)

        SUFFIX = "repository"
        LAYOUT_KIND = :repositories
        TEST_DIR = "test"
        TEST_SUFFIX = "_test"
        TEST_CLASS_SUFFIX = "Test"
        # Table names are the plural of the last name segment, so "products/item" maps to "items".
        # Same rule as the foreign keys of Boto::Migration, so "category" and its references meet in "categories".
        PLURAL_SUFFIX = "s"
        PLURAL_Y = "y"
        PLURAL_IES = "ies"
        TABLE_PATTERN = /\A[a-z][a-z0-9_]*\z/
        NAME_MESSAGE = "repository names are entity names, so write product instead of product_repository"
        TABLE_MESSAGE = %(invalid table "%s" (use lowercase snake_case))

        attr_reader :table

        # model: the ModelRef of another project's model (--model); by default, the model of this project named as the repository.
        def initialize(name:, namespace:, layout:, table: nil, model: nil)
          raise Error, NAME_MESSAGE if name.end_with?("_#{SUFFIX}")

          @folder = layout.folder(LAYOUT_KIND)
          @test_folder = layout.test_folder(LAYOUT_KIND)
          @model = model || own_model(name, namespace)
          @repository = ConstantName.new("#{name}_#{SUFFIX}", namespace: namespace)
          @table = table || self.class.table_for(@model.name)
          raise Error, format(TABLE_MESSAGE, @table) unless TABLE_PATTERN.match?(@table)
        end

        def constant = @repository.constant

        def self.table_for(name)
          last = name.split("/").last
          last.end_with?(PLURAL_Y) ? "#{last.delete_suffix(PLURAL_Y)}#{PLURAL_IES}" : "#{last}#{PLURAL_SUFFIX}"
        end

        def files(with_test:)
          return [source_file] unless with_test

          [source_file, test_file]
        end

        private

        def own_model(name, namespace)
          ModelRef.new(name: name, constant: ConstantName.new(name, namespace: namespace).constant)
        end

        def source_file
          GeneratedFile.new(path: File.join(@folder, "#{@repository.relative_path}.rb"), content: render("file.rb.erb"))
        end

        def test_file
          path = File.join(TEST_DIR, @test_folder, "#{@repository.relative_path}#{TEST_SUFFIX}.rb")
          GeneratedFile.new(path: path, content: render("test.rb.erb"))
        end

        def render(template)
          Blueprint.render("repository", template, locals)
        end

        def locals
          {
            constant: constant,
            entity: @model.constant,
            table: @table,
            test_class: "#{constant}#{TEST_CLASS_SUFFIX}"
          }
        end
      end
    end
  end
end
