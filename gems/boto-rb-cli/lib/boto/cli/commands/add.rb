# frozen_string_literal: true

require "optparse"

module Boto
  module CLI
    module Commands
      class Add < Command
        SUMMARY = "Add a project to the solution"
        USAGE = "Usage: boto add <template> <name> [--refs a,b]"
        POSITION = 2
        REFS_SEPARATOR = ","
        NEXT_STEP = "next: cd %s && npm install"
        CSS_TOOLS = [Gemfiles::ProjectGems::TAILWIND].freeze
        OPTIONS = [
          Option.new(key: :refs, flags: %w[--refs], argument: "a,b",
                     description: "Projects it references, separated by commas"),
          Option.new(key: :css, flags: %w[--css], argument: "tailwind",
                     description: "Stylesheet tool of the web template (#{CSS_TOOLS.join(', ')})")
        ].freeze

        def self.help = "#{super}\n\nTemplates: #{generatable_names.join(', ')}"

        def self.generatable_names
          Boto::Templates.all.select { |template| Generators::Base.available?(template) }.map(&:name)
        end

        def call
          template, project, css = project_from_arguments
          ensure_available!(project)
          source = botofile_with(project)
          parsed = Boto::Botofile.parse(source, path: botofile_path)
          driver = parsed.project(project.name).database
          database = database_setup(template, project, parsed, driver)
          gemfiles = Gemfiles::ProjectGemfileSetup.new(root: cwd, project: project, http: owns_database?(template),
                                                       driver: driver, template_gem: template_gem(template), css: css)
          missing = gemfiles.missing_root_gems(database)
          files = generate(template, project, driver, css) + gemfiles.write_project_gemfile
          files += database.generate(project_dir(project)) if database
          File.write(botofile_path, source)
          files += client_files(template, parsed, project)
          files.each { |file| out.puts "create #{project.path}/#{file}" }
          out.puts "update #{BOTOFILE_NAME}"
          gemfiles.regenerate(parsed.projects).each { out.puts it }
          docker_files = Deployment::DockerFiles.new(root: cwd)
          out.puts "create #{Deployment::DockerFiles::IGNORE_FILE}" if docker_files.copy_ignore_file
          gemfiles.append_root_gems(missing).each { out.puts it }
          out.puts format(NEXT_STEP, project.path) if frontend?(template)
          SUCCESS
        end

        private

        # After the Botofile: the OpenAPI of the refs is read from the solution on disk, which must declare the frontend.
        def client_files(template, parsed, project)
          return [] unless frontend?(template)

          Frontend::ClientSync.new(root: cwd, solution: parsed, err: err).write(project.name).keys
        end

        def frontend?(template) = Boto::Templates.frontend?(template.name)

        # A template from a gem (boto-rb-gateway, or a third party's) is declared in the project's Gemfile; the official
        # ones come with boto-rb, and one loaded from a folder has no gem to declare. A gem the root Gemfile already
        # declares (`boto templates install` puts it there) is not declared again: Bundler refuses the duplicate.
        def template_gem(template)
          source = template.source
          return if source == Boto::Template::OFFICIAL_SOURCE || source.include?(File::SEPARATOR)

          source unless root_declares?(source)
        end

        def root_declares?(gem_name)
          File.file?(File.join(cwd, Gemfiles::GemfileEditor::FILE_NAME)) &&
            Gemfiles::GemfileEditor.new(cwd).missing(gem_name => nil).empty?
        end

        def project_from_arguments
          values = {}
          positional = option_parser(values).parse(argv)
          raise Error, USAGE unless positional.size == 2

          template, project = build_project(*positional, refs: refs_from(values[:refs]))
          [template, project, css_from(values[:css], template)]
        rescue OptionParser::ParseError => e
          raise Error, e.message
        end

        # Only the web template has a stylesheet tool; the value is checked before anything is written.
        def css_from(value, template)
          return if value.nil?
          raise Error, "--css is only for the web template" unless Boto::Templates.web?(template.name)
          raise Error, %(invalid css "#{value}", use one of: #{CSS_TOOLS.join(', ')}) unless CSS_TOOLS.include?(value)

          value
        end

        def build_project(template_name, name, refs:)
          template = template_for(template_name)
          raise Error, %(invalid project name "#{name}") unless Boto::Botofile::NAME_FORMAT.match?(name)

          ensure_refs_declared!(refs)
          [template, Boto::Project.new(name: name, template: template.name, refs: refs, line: 0)]
        end

        def template_for(name)
          raise Error, Boto::Templates.unknown_message(name) unless Boto::Templates.key?(name)

          template = Boto::Templates.fetch(name)
          raise Error, "template :#{template.name} has no files yet" unless Generators::Base.available?(template)

          template
        end

        def refs_from(value)
          return [] if value.nil?

          refs = value.split(REFS_SEPARATOR, -1)
          raise Error, %(invalid refs "#{value}") if refs.empty? || refs.any?(&:empty?)

          refs
        end

        def ensure_refs_declared!(refs)
          declared = solution.projects.map(&:name)
          unknown = refs.find { |ref| !declared.include?(ref) }
          raise Error, %(unknown project "#{unknown}") if unknown
        end

        def ensure_available!(project)
          if solution.projects.any? { |declared| declared.name == project.name }
            raise Error, %(project "#{project.name}" already exists)
          end
          return unless File.exist?(File.join(cwd, project.path))

          raise Error, %(directory "#{project.path}" already exists)
        end

        def generate(template, project, driver, css)
          Generators::Base.for_template(template).generate(project_dir(project), template_locals(project, driver, css))
        end

        def project_dir(project) = File.join(cwd, project.path)

        def template_locals(project, driver, css)
          { name: project.name, namespace: project.namespace_name, refs: project.refs,
            template: project.template, boto_version: Boto::CLI::VERSION, css: css,
            **Deployment::DockerFiles.new(root: cwd).locals(project, driver) }
        end

        # Parses the new Botofile before anything is written, so a bad line never reaches disk.
        def botofile_with(project)
          source = File.read(botofile_path, encoding: Encoding::UTF_8)
          source += "\n" unless source.end_with?("\n")
          source += declaration(project)
          Boto::Botofile.parse(source, path: botofile_path)
          source
        end

        def declaration(project)
          refs = project.refs.empty? ? "" : ", refs: %w[#{project.refs.join(' ')}]"
          %(project "#{project.name}", template: :#{project.template}#{refs}\n)
        end

        # Only templates that own tables get a database; the driver is the one the solution declares, default included.
        def database_setup(template, project, parsed, driver)
          return unless owns_database?(template)

          CLI::Db::Setup.new(solution: parsed.name, project: project.name, driver: driver)
        end

        def owns_database?(template) = Boto::Templates.database?(template.name)

        def botofile_path = File.join(cwd, BOTOFILE_NAME)
      end
    end
  end
end
