# frozen_string_literal: true

require "optparse"

module Boto
  module CLI
    module Commands
      class Generate < Command
        SUMMARY = "Generate a schema, model, endpoint, operation, repository, migration, view, component, " \
                  "oidc-login, job or step with its test"
        USAGE = "Usage: boto generate <schema|model|endpoint|operation|repository|migration|view|component|storage|" \
                "oidc-login|job|step> <project> <name> [args] [--skip-tests] [--force]"
        POSITION = 4
        OPTIONS = [
          Option.new(key: :skip_tests, flags: %w[--skip-tests], description: "Do not generate the test file"),
          Option.new(key: :force, flags: %w[--force], description: "Overwrite files that already exist"),
          Option.new(key: :body, flags: %w[--body], argument: "NAME",
                     description: "Schema of the request body (endpoint)"),
          Option.new(key: :returns, flags: %w[--returns], argument: "NAME",
                     description: "Schema of the response, [NAME] for a list (endpoint)"),
          Option.new(key: :no_body, flags: %w[--no-body],
                     description: "Do not deduce the request body schema from the action (endpoint)"),
          Option.new(key: :no_returns, flags: %w[--no-returns],
                     description: "Do not deduce the response schema from the action (endpoint)"),
          Option.new(key: :table, flags: %w[--table], argument: "NAME",
                     description: "Table of the repository or migration with fields (default: plural of the name)"),
          Option.new(key: :model, flags: %w[--model], argument: "PROJECT/MODEL",
                     description: "Model of this project or of one it references, wrapped by the repository"),
          Option.new(key: :skip_repository, flags: %w[--skip-repository],
                     description: "Do not generate the repository (model)"),
          Option.new(key: :skip_migration, flags: %w[--skip-migration],
                     description: "Do not generate the migration (model)"),
          Option.new(key: :no_id, flags: %w[--no-id],
                     description: "Table without id: the references become its primary key (model)"),
          Option.new(key: :no_timestamps, flags: %w[--no-timestamps],
                     description: "Table without created_at and updated_at (model)"),
          Option.new(key: :source, flags: %w[--source], argument: "ENDPOINT",
                     description: "Endpoint of this project the component mounts from, e.g. me/show (component)")
        ].freeze
        EXAMPLES = [
          "boto g endpoint catalogo products/show",
          "boto g endpoint catalogo products/publish post /products/:id/publish",
          "boto g view painel orders/show   (endpoint, schema, view and tests; the view mounts the endpoint's value)",
          "boto g component painel cart --source orders/show",
          "boto g oidc-login painel corp   (sessions/start, callback and destroy; the provider is declared with :oidc)",
          "boto g job pedidos send_receipt order_id:integer   (src/jobs, with its test; needs the :jobs plugin)",
          "boto g step pedidos invoice_orders   (the step, its reader, processor and writer, and the processor's test)"
        ].freeze

        def self.help = [super, endpoint_help].join("\n\n")

        def self.endpoint_help
          actions = Generators::EndpointConvention::KNOWN_ACTIONS.map { |action| action_row(action) }
          ["Endpoint actions (the last part of the name; verb and path follow from it):", *actions,
           "", "Examples:", *EXAMPLES.map { "  #{it}" }].join("\n")
        end

        # Shows the convention for a sample resource, so the table cannot drift from Generators::EndpointConvention.
        def self.action_row(action)
          rule = Generators::EndpointConvention.for("products/#{action}")
          "  #{action.ljust(8)}#{rule.verb.upcase.ljust(8)}#{rule.path}"
        end

        def initialize(argv, out:, err:, cwd:, clock: Time, env: ENV, invoked_from: nil)
          super(argv, out: out, err: err, cwd: cwd, env: env, invoked_from: invoked_from)
          @clock = clock
        end

        def call
          options = {}
          kind, *positional = parse_arguments(options)
          raise Error, USAGE if kind.nil?

          ensure_kind!(kind)
          plan = solution
          project_name, explicit, name, *args = project_arguments(plan, positional)
          raise Error, USAGE unless named?(project_name, name, kind)

          project = find_project(plan, project_name, explicit: explicit)
          blueprint = build_blueprint(plan, project, kind, name, args, options)
          files = blueprint.files(with_test: with_test?(plan, project, options))
          ensure_writable!(project, files, force: options[:force])
          ensure_no_clash!(project, files, blueprint.constant)
          write_files(project, files)
          print_report(blueprint)
          SUCCESS
        end

        private

        # Only the kinds in NAMELESS_KINDS may leave the name out: `boto g storage <project>` is the local storage.
        def named?(project_name, name, kind)
          return false if project_name.nil?

          name || Generators::BlueprintBuilder::NAMELESS_KINDS.include?(kind)
        end

        def parse_arguments(options)
          option_parser(options).parse(argv)
        rescue OptionParser::ParseError => e
          raise Error, e.message
        end

        def ensure_kind!(kind)
          return if Generators::BlueprintBuilder::KINDS.include?(kind)

          raise Error, %(unknown generator "#{kind}" (available: #{Generators::BlueprintBuilder::KINDS.join(', ')}))
        end

        # With BOTO_PROJECT the project can be left out: a second word that is not a declared project is the name.
        def project_arguments(plan, positional)
          first, *rest = positional
          return [first, true, *rest] if default_project.nil? || declared?(plan, first)

          [default_project, false, *positional]
        end

        def declared?(plan, name) = plan.projects.any? { it.name == name }

        def find_project(plan, name, explicit:)
          project = plan.projects.find { |declared| declared.name == name }
          raise Error, self.class.unknown_project_message(name, explicit: explicit) unless project

          project
        end

        def build_blueprint(plan, project, kind, name, args, options)
          Generators::BlueprintBuilder.new(project: project, projects: plan.projects, folder: project_folder(project),
                                           folder_for: method(:project_folder), layout: project_layout(project),
                                           gemfile: Gemfiles::GemfileEditor.new(cwd),
                                           project_gemfile: project_gemfile(project),
                                           endpoint_exists: endpoint_exists(project), clock: @clock)
                                      .build(kind, name, args, options)
        end

        def endpoint_exists(project)
          folder = File.join(project_dir(project), project_layout(project).folder(:endpoints))
          ->(name) { File.file?(File.join(folder, "#{name}.rb")) }
        end

        def project_layout(project) = Boto::ProjectLayout.new(project, dir: project_dir(project))

        def project_folder(project)
          Workspace::ProjectFolder.new(project_dir(project), layout: project_layout(project))
        end

        def project_gemfile(project)
          Gemfiles::ProjectGemfile.new(File.join(project.path, Gemfiles::ProjectsGemfile::PROJECT_GEMFILE), root: cwd)
        end

        def with_test?(plan, project, options)
          !options[:skip_tests] && plan.generate_tests?(project.name)
        end

        # Checks every path before the first write, so a refused run leaves the project untouched.
        def ensure_writable!(project, files, force:)
          dir = project_dir(project)
          files.each { |file| file.target(dir) }
          return if force

          existing = files.find { |file| !file.update && file.exist?(dir) }
          return unless existing

          raise Error, %(#{shown_path(project, existing)} already exists (use --force to overwrite))
        end

        # Runs even with --force: --force replaces only this command's own file, never a file in another folder.
        def ensure_no_clash!(project, files, constant)
          folder = project_folder(project)
          files.each do |file|
            clash = folder.clashing_path(file)
            raise Error, "#{constant} already exists in #{File.join(project.path, clash)}" if clash
          end
        end

        def write_files(project, files)
          files.each do |file|
            file.write(project_dir(project))
            out.puts "#{file.action} #{shown_path(project, file)}"
          end
        end

        # Only endpoints report notices and a summary; the other kinds print just their files.
        def print_report(blueprint)
          return unless blueprint.respond_to?(:report)

          blueprint.report.each { out.puts it }
        end

        def project_dir(project) = File.join(cwd, project.path)

        def shown_path(project, file) = File.join(project.path, file.path)
      end
    end
  end
end
