# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns the arguments of `boto generate` into the blueprint of its kind, after checking them against the project.
      class BlueprintBuilder
        ENDPOINT_KIND = "endpoint"
        MODEL_KIND = "model"
        REPOSITORY_KIND = "repository"
        MIGRATION_KIND = "migration"
        VIEW_KIND = "view"
        COMPONENT_KIND = "component"
        TABLE_KINDS = [REPOSITORY_KIND, MIGRATION_KIND].freeze
        KINDS = [*Blueprint::KINDS.keys, REPOSITORY_KIND, MIGRATION_KIND].freeze
        NO_FIELD_KINDS = ["operation", REPOSITORY_KIND].freeze
        CREATE_PREFIX = "create_"
        MIGRATION_TABLE_MESSAGE = "migration with fields needs a create_<table> name or --table"
        MODEL_OPTIONS = %i[skip_repository skip_migration].freeze
        MODEL_REFERENCE = %r{\A([^/]+)/(.+)\z}
        MODEL_REFERENCE_MESSAGE = "--model takes <project>/<model>, like catalog/product"
        NOT_REFERENCED_MESSAGE = "%{project} is not referenced by %{owner} (boto ref %{owner} %{project})"
        UNKNOWN_MODEL_MESSAGE = %(unknown model "%s" (generate it first))
        MODEL_SHAPE_FLAGS = { no_id: "--no-id", no_timestamps: "--no-timestamps" }.freeze
        SHELL_EXPANDED = /\A(?:string|decimal)\d+\z/
        TYPE_HINT = "use #{FieldSpec::TYPES.keys.join(", ")}, [type] or the name of a schema of the project"

        # gemfile and project_gemfile tell whether a model can have its repository and migration.
        # layout tells where each kind of file goes; folder checks what is already there.
        # projects are the solution's, in Botofile order; folder_for gives the ProjectFolder of any of them.
        # endpoint_exists tells whether the project already has the endpoint of a name (a view then writes no endpoint).
        def initialize(project:, projects:, folder:, folder_for:, layout:, gemfile:, project_gemfile:,
                       endpoint_exists:, clock: Time)
          @project = project
          @projects = projects
          @folder = folder
          @folder_for = folder_for
          @layout = layout
          @endpoint_exists = endpoint_exists
          @gemfile = gemfile
          @project_gemfile = project_gemfile
          @clock = MigrationClock.new(clock, latest: folder.latest_migration_time)
        end

        def build(kind, name, args, options)
          return endpoint(name, args, options) if kind == ENDPOINT_KIND

          ensure_no_endpoint_options!(options)
          ensure_no_table_option!(kind, options)
          ensure_model_option!(kind, options)
          ensure_no_model_options!(kind, options)
          ensure_source_option!(kind, options)
          ensure_no_fields!(kind, args)
          return repository(name, options) if kind == REPOSITORY_KIND
          return migration(name, args, options) if kind == MIGRATION_KIND
          return model(name, args, options) if kind == MODEL_KIND
          return view(name, args, options) if kind == VIEW_KIND
          return component(name, args, options) if kind == COMPONENT_KIND

          Blueprint.new(kind, name: name, fields: schema_fields(args), namespace: namespace, layout: @layout)
        end

        private

        def namespace = @project.namespace_name

        def ensure_no_endpoint_options!(options)
          return unless options[:body] || options[:returns]

          raise Error, "--body and --returns only apply to endpoint"
        end

        def ensure_no_table_option!(kind, options)
          return if TABLE_KINDS.include?(kind) || options[:table].nil?

          raise Error, "--table only applies to repository and migration"
        end

        def ensure_model_option!(kind, options)
          return if kind == REPOSITORY_KIND || options[:model].nil?

          raise Error, "--model only applies to repository"
        end

        def ensure_no_model_options!(kind, options)
          return if kind == MODEL_KIND

          if MODEL_OPTIONS.any? { options[_1] }
            raise Error, "--skip-repository and --skip-migration only apply to model"
          end

          MODEL_SHAPE_FLAGS.each do |key, flag|
            raise Error, "#{flag} only applies to model" if options[key]
          end
        end

        # Without fields the migration stays an empty file; with a table or fields it creates the table.
        def migration(name, args, options)
          table = migration_table(name, args, options[:table])
          return MigrationBlueprint.new(name: name, clock: @clock, layout: @layout) unless table

          columns = MigrationColumns.new(fields(args), folder: @folder, project: @project.name)
          MigrationBlueprint.new(name: name, clock: @clock, layout: @layout, table: table, columns: columns.lines,
                                 notes: columns.notes)
        end

        def migration_table(name, args, table)
          return table if table
          return if args.empty?
          raise Error, MIGRATION_TABLE_MESSAGE unless name.start_with?(CREATE_PREFIX)

          name.delete_prefix(CREATE_PREFIX)
        end

        def repository(name, options)
          model = options[:model] && referenced_model(options[:model])
          RepositoryBlueprint.new(name: name, namespace: namespace, layout: @layout,
                                  table: options[:table], model: model)
        end

        # `<project>/<model>`: the model must be in this project or in one it references, and already generated.
        def referenced_model(reference)
          match = MODEL_REFERENCE.match(reference) or raise Error, MODEL_REFERENCE_MESSAGE
          project_name, model_name = match.captures
          owner = referenced_project(project_name)
          constant = ConstantName.new(model_name, namespace: owner.namespace_name).constant
          raise Error, format(UNKNOWN_MODEL_MESSAGE, reference) unless @folder_for.call(owner).model?(model_name)

          RepositoryBlueprint::ModelRef.new(name: model_name, constant: constant)
        end

        # This project's folder first, then its refs' in Botofile order: where a references field looks for its model.
        def model_folders
          refs = @projects.select { @project.refs.include?(_1.name) }
          [[@project.name, @folder], *refs.map { [_1.name, @folder_for.call(_1)] }].to_h
        end

        def referenced_project(name)
          return @project if name == @project.name
          return @projects.find { _1.name == name } if @project.refs.include?(name)

          raise Error, format(NOT_REFERENCED_MESSAGE, project: name, owner: @project.name)
        end

        def model(name, args, options)
          ModelBuilder.new(project: @project, folder: @folder, folders: model_folders, layout: @layout,
                           gemfile: @gemfile, project_gemfile: @project_gemfile, fields: method(:fields),
                           clock: @clock, consumer: consumer)
                      .build(name, args, options)
        end

        # The first HTTP project, in Botofile order, that references this one: it stores this project's models.
        def consumer
          @projects.find { Boto::Templates.http?(_1.template) && _1.refs.include?(@project.name) }&.name
        end

        def ensure_no_fields!(kind, args)
          return unless NO_FIELD_KINDS.include?(kind) && args.any?

          raise Error, "#{kind} takes no fields"
        end

        # Only a model can point at another model, so a schema refuses references.
        def schema_fields(args)
          fields(args).each do |field|
            raise Error, "references only applies to model" if field.references?
          end
        end

        def endpoint(name, args, options)
          ensure_http!
          EndpointBuilder.new(project: @project, folder: @folder, layout: @layout, fields: method(:fields))
                         .build(name, args, options)
        end

        def fields(specs)
          specs.map do |spec|
            field = FieldSpec.parse(spec, namespace: namespace)
            ensure_schema!(field)
            field
          end
        end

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

        def ensure_http!
          return if Boto::Templates.http?(@project.template)

          raise Error, "endpoints are only generated for HTTP projects (#{@project.name} uses :#{@project.template})"
        end

        def view(name, args, options)
          ensure_web!
          PageBuilder.new(project: @project, folder: @folder, layout: @layout, fields: method(:fields),
                          endpoint_exists: @endpoint_exists).build(name, args, options)
        end

        def component(name, args, options)
          ensure_web!
          ComponentBlueprint.new(name: name, namespace: namespace, fields: schema_fields(args), layout: @layout,
                                 source: source_endpoint(options[:source]))
        end

        # The endpoint a component mounts from: one of this project, named as the endpoint generator names it.
        def source_endpoint(name)
          return if name.nil?
          return ConstantName.new(name, namespace: namespace).constant if @endpoint_exists.call(name)

          raise Error, %(unknown endpoint "#{name}" for --source (no endpoint of #{@project.name} with that name))
        end

        def ensure_source_option!(kind, options)
          return if kind == COMPONENT_KIND || options[:source].nil?

          raise Error, "--source only applies to component"
        end

        def ensure_web!
          return if Boto::Templates.web?(@project.template)

          raise Error, "views and components are only generated for web projects " \
                       "(#{@project.name} uses :#{@project.template})"
        end
      end
    end
  end
end
