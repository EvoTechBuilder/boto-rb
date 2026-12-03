# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Builds the blueprint of `boto generate model`: checks its fields and asks the Gemfiles whether
      # boto-rb-data is there.
      class ModelBuilder
        # fields: a callable that parses the field specs into fields, checking them against the project.
        # gemfile: the solution's root Gemfile (older solutions keep the gems there);
        # project_gemfile: the project's own.
        def initialize(project:, folder:, layout:, gemfile:, project_gemfile:, fields:, clock:)
          @project = project
          @folder = folder
          @layout = layout
          @gemfile = gemfile
          @project_gemfile = project_gemfile
          @fields = fields
          @clock = clock
        end

        def build(name, args, options)
          fields = @fields.call(args)
          ModelChecker.new(@folder).check!(fields)
          ModelBlueprint.new(name: name, namespace: @project.namespace_name, fields: fields, ids: @project.ids,
                             database: database_gem?, skip_repository: options[:skip_repository],
                             skip_migration: options[:skip_migration], no_id: options[:no_id],
                             no_timestamps: options[:no_timestamps], layout: @layout, clock: @clock)
        end

        private

        def database_gem?
          @project_gemfile.declares?(Gemfiles::DatabaseGems::DATA_GEM) ||
            @gemfile.missing(Gemfiles::DatabaseGems.data_declarations).empty?
        end
      end
    end
  end
end
