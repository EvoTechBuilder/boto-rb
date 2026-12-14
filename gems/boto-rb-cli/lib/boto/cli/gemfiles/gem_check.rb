# frozen_string_literal: true

require "stringio"

module Boto
  module CLI
    module Gemfiles
      # The gem problems of `boto check`: Gemfile.projects in sync with the projects' Gemfiles, and every plugin a project
      # declares being in a Gemfile that the project, one of its refs or the root provides.
      class GemCheck
        # Evaluated for production: that is the environment whose gems the image ships.
        PRODUCTION = "production"
        PROJECT_GEMFILE = "Gemfile"
        CONFIG_DIR = "config"
        PLUGINS_CONFIG = "config/plugins.rb"
        INDENT = "  "
        OUT_OF_DATE_MESSAGE = "Gemfile.projects is out of date with the projects' Gemfiles (run `boto bundle`):"
        EVALUATION_MESSAGE = "%<path>s could not be evaluated: %<message>s"
        UNDECLARED_MESSAGE = "%<path>s uses :%<plugin>s from \"%<gem>s\", which %<gemfile>s does not declare " \
                             "(nor its refs).\nAdd `gem \"%<gem>s\"` to %<gemfile>s and run `boto bundle`."

        # Raised inside the check so a plugin config that cannot be evaluated is reported, not fatal.
        class EvaluationFailed < StandardError; end

        def initialize(plan, root:)
          @plan = plan
          @root = root
        end

        def gemfile_problems
          return [] unless managed?

          gemfile = ProjectsGemfile.new(root: @root, projects: @plan.projects)
          expected = gemfile.expected
          return [] if expected == gemfile.current

          [out_of_date_message(GemfileChanges.new(gemfile.current, expected).lines)]
        rescue GemfileConflict => error
          [error.message]
        end

        def plugin_problems(names)
          names.select { project_gemfile?(_1) }.flat_map { project_plugin_problems(_1) }
        end

        # The gems a project's storage services may come from; nil when the project has no Gemfile to check.
        def storage_gems(name) = project_gemfile?(name) ? allowed_gems(name) : nil

        private

        # Solutions made before per-project Gemfiles have neither file, so they are not checked.
        def managed?
          File.file?(File.join(@root, ProjectsGemfile::FILE_NAME)) || @plan.projects.any? { project_gemfile?(_1.name) }
        end

        def out_of_date_message(changes)
          [OUT_OF_DATE_MESSAGE, *changes.map { "#{INDENT}#{_1}" }].join("\n")
        end

        def project_plugin_problems(name)
          undeclared_plugins(name, configuration(name))
        rescue EvaluationFailed => error
          [error.message]
        end

        def configuration(name)
          # The boot's own warnings would repeat the ones boto check prints.
          Boto::Boot.new(@plan, root: @root, warn_output: StringIO.new).configuration(name, env_name: PRODUCTION)
        rescue StandardError => error
          raise EvaluationFailed, format(EVALUATION_MESSAGE, path: File.join(@plan.project(name).path, CONFIG_DIR),
                                                             message: error.message)
        end

        def undeclared_plugins(name, config)
          allowed = allowed_gems(name)
          config.plugin_classes.filter_map do |klass|
            gem = PluginGems.gem_name(klass)
            undeclared_message(name, klass, gem) if gem && !allowed.include?(gem)
          end
        end

        def undeclared_message(name, klass, gem)
          format(UNDECLARED_MESSAGE, path: File.join(@plan.project(name).path, PLUGINS_CONFIG),
                                     plugin: klass.plugin_name, gem: gem, gemfile: project_gemfile_path(name))
        end

        def allowed_gems(name)
          owners = [name, *@plan.dependencies_of(name)]
          owners.flat_map { declared_gems(_1) } + root_gems
        end

        def declared_gems(name)
          ProjectGemfile.new(project_gemfile_path(name), root: @root).declarations.map(&:name)
        end

        def root_gems
          @root_gems ||= RootGemfile.new(@root).gem_names
        end

        def project_gemfile?(name)
          File.file?(File.join(@root, project_gemfile_path(name)))
        end

        def project_gemfile_path(name) = File.join(@plan.project(name).path, PROJECT_GEMFILE)
      end
    end
  end
end
