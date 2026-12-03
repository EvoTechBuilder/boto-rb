# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Builds the blueprint of `boto generate model`: checks its fields and asks the Gemfiles whether
      # boto-rb-data is there. Only HTTP projects have tables, so the others never get a repository or migration.
      class ModelBuilder
        # fields: a callable that parses the field specs into fields, checking them against the project.
        # gemfile: the solution's root Gemfile (older solutions keep the gems there);
        # project_gemfile: the project's own.
        # consumer: the HTTP project that stores the models of a project without a table, for the note.
        # folders: the ProjectFolder of this project and of its refs, where a reference looks for its model.
        def initialize(project:, folder:, folders:, layout:, gemfile:, project_gemfile:, fields:, clock:, consumer: nil)
          @project = project
          @folder = folder
          @folders = folders
          @layout = layout
          @gemfile = gemfile
          @project_gemfile = project_gemfile
          @fields = fields
          @clock = clock
          @consumer = consumer
        end

        def build(name, args, options)
          fields = ModelChecker.new(@folders).check!(@fields.call(args))
          columns = MigrationColumns.new(fields, folder: @folder, project: @project.name)
          ModelBlueprint.new(name: name, namespace: @project.namespace_name, fields: fields, ids: @project.ids,
                             columns: columns, database: database_gem?, http: http?, template: @project.template,
                             project: @project.name, consumer: @consumer,
                             skip_repository: options[:skip_repository],
                             skip_migration: options[:skip_migration], no_id: options[:no_id],
                             no_timestamps: options[:no_timestamps], layout: @layout, clock: @clock)
        end

        private

        def http? = Boto::Templates.http?(@project.template)

        def database_gem?
          http? && (@project_gemfile.declares?(Gemfiles::DatabaseGems::DATA_GEM) ||
                    @gemfile.missing(Gemfiles::DatabaseGems.data_declarations).empty?)
        end
      end
    end
  end
end
