# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns `boto generate model` into the model and its test, plus the repository and migration of its table.
      # Without boto-rb-data in the Gemfile only the model and its test are written.
      class ModelBlueprint < Blueprint
        KIND = "model"
        SKIPPED_DATABASE = "skip repository and migration: boto-rb-data is not in the Gemfile " \
                           '(add gem "boto-rb-data" and run bundle install)'
        NO_CONSUMER = "<project>"

        # http and template tell why there is no repository: a project without HTTP has no table at all.
        # consumer is the HTTP project that stores the model, for the note; NO_CONSUMER when none references it.
        # columns: the MigrationColumns of the fields, which give the table's columns and its notes.
        def initialize(name:, namespace:, fields:, ids:, database:, layout:, columns:, http: true, template: nil,
                       project: nil, consumer: nil, skip_repository: false, skip_migration: false, no_id: false,
                       no_timestamps: false, clock: Time)
          super(KIND, name: name, fields: fields, namespace: namespace, layout: layout)
          @name = name
          @namespace = namespace
          @ids = ids
          @database = database
          @http = http
          @template = template
          @project = project
          @consumer = consumer || NO_CONSUMER
          @skip_repository = skip_repository
          @skip_migration = skip_migration
          @no_id = no_id
          @no_timestamps = no_timestamps
          @columns = columns
          @model_fields = fields.map { ModelField.new(_1) }
          @test_data = ModelTestData.new(@model_fields, ids: ids)
          @repository = RepositoryBlueprint.new(name: name, namespace: namespace, layout: layout)
          @migration = MigrationBlueprint.new(name: "create_#{table}", clock: clock, layout: layout, table: table,
                                              columns: columns.lines, id: !no_id,
                                              timestamps: !no_timestamps, primary_key: composite_key)
        end

        def files(with_test:)
          own = super
          return own unless @database

          [*own, *repository_files(with_test), *migration_files]
        end

        def report = @database ? [summary, *notes] : [unstored_note]

        private

        def table = @repository.table

        def references = @model_fields.select(&:references?)

        # Without id, the foreign keys of a join table identify each row together.
        def composite_key = @no_id ? references.map(&:key) : []

        def id_label = @no_id ? "none" : @ids

        # With a repository the model learns id and timestamps from its table; without one it has to say so.
        def model_options
          return [] if @database && !@skip_repository

          [("id false" if @no_id), ("timestamps false" if @no_timestamps)].compact
        end

        def unstored_note = @http ? SKIPPED_DATABASE : no_table_note

        def no_table_note
          "note: #{@project} is a #{@template}, so its models have no table. Store them in the\n" \
            "      project that owns the data:\n" \
            "        bin/boto g repository #{@consumer} #{@name} --model #{@project}/#{@name}"
        end

        def summary
          line = "model #{constant}  table #{table}  id: #{id_label}"
          return line if references.empty?

          "#{line}  belongs_to: #{references.map(&:name).join(", ")}"
        end

        def notes
          [*association_notes, *(@skip_migration ? [] : @columns.notes)]
        end

        # A model of a referenced project cannot point back: the project it lives in does not reference this one.
        def association_notes
          references.reject { _1.spec.owner }.map do |field|
            target = ConstantName.new(field.name, namespace: @namespace).constant
            "note: add has_many :#{table} to #{target} if you need it"
          end
        end

        def repository_files(with_test)
          return [] if @skip_repository

          @repository.files(with_test: with_test)
        end

        def migration_files = @skip_migration ? [] : @migration.files

        def locals
          super.merge(
            lines: [*model_options, *@model_fields.map(&:line)], examples: @test_data.examples,
            required_keys: @test_data.required_keys, sized: @test_data.sized, numeric_keys: @test_data.numeric_keys
          )
        end
      end
    end
  end
end
