# frozen_string_literal: true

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
        KEY_HINT = "Set it, or read it in a lambda (-> { plugin.env.fetch(\"%<key>s\") }) where the option accepts one."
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
        rescue GemfileConflict => e
          [e.message]
        end

        def plugin_problems(names)
          names.select { project_gemfile?(it) }.flat_map { project_plugin_problems(it) }
        end

        # The gems a project's storage services may come from; nil when the project has no Gemfile to check.
        def storage_gems(name) = project_gemfile?(name) ? allowed_gems(name) : nil

        private

        # Solutions made before per-project Gemfiles have neither file, so they are not checked.
        def managed?
          File.file?(File.join(@root, ProjectsGemfile::FILE_NAME)) || @plan.projects.any? { project_gemfile?(it.name) }
        end

        def out_of_date_message(changes)
          [OUT_OF_DATE_MESSAGE, *changes.map { "#{INDENT}#{it}" }].join("\n")
        end

        def project_plugin_problems(name)
          undeclared_plugins(name, configuration(name))
        rescue EvaluationFailed => e
          [e.message]
        end

        def configuration(name)
          Workspace::ProductionConfig.new(@plan, root: @root).configuration(name).config
        rescue StandardError => e
          raise EvaluationFailed, evaluation_message(name, e)
        end

        def evaluation_message(name, error)
          message = format(EVALUATION_MESSAGE, path: File.join(@plan.project(name).path, CONFIG_DIR),
                                               message: error.message)
          return message unless error.is_a?(KeyError)

          "#{message}\n#{format(KEY_HINT, key: error.key)}"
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
          owners.flat_map { declared_gems(it) } + root_gems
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
