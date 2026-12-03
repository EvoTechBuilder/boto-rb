# frozen_string_literal: true

require "erb"
require "fileutils"

module Boto
  module CLI
    module Gemfiles
      # Writes the gems of a new project. In a solution with Gemfile.projects they go to the project's own Gemfile
      # and the generated Gemfile.projects; in an older solution they are appended to the root Gemfile, as before.
      class ProjectGemfileSetup
        PROJECT_TEMPLATE = "project"
        PROJECTS_NOTE = "Run boto bundle to install the project's gems."
        ROOT_NOTE = "Run bundle install to install the database gems."

        def initialize(root:, project:, http:, driver:, template_gem: nil)
          @root = root
          @project = project
          @http = http
          @driver = driver
          @template_gem = template_gem
          @legacy = !ProjectsGemfile.enabled?(root)
        end

        # Older solutions only: the database gems the root Gemfile lacks. Checked before anything is written.
        def missing_root_gems(database)
          return {} unless @legacy && database

          GemfileEditor.new(@root).missing(database.gems)
        end

        # Returns the files created in the project folder. An older solution gets no Gemfile for the project.
        def write_project_gemfile
          return [] if @legacy

          gems = ProjectGems.new(http: @http, driver: @driver, template_gem: @template_gem, frontend: frontend?).lines
          return write_frontend_gemfile(gems) if frontend?

          Generators::Base.new(Generators::Base.official_dir(PROJECT_TEMPLATE))
                          .generate(project_dir, gems: gems, name: @project.name)
        end

        # Regenerates Gemfile.projects from the projects of the new Botofile; returns the lines to print.
        def regenerate(projects)
          return [] if @legacy

          gemfile = ProjectsGemfile.new(root: @root, projects: projects)
          gemfile.write(gemfile.expected)
          ["update #{ProjectsGemfile::FILE_NAME}", PROJECTS_NOTE]
        end

        # Appends the missing root gems (older solutions); returns the lines to print.
        def append_root_gems(missing)
          return [] if missing.empty?

          GemfileEditor.new(@root).append(missing)
          ["update Gemfile", ROOT_NOTE]
        end

        private

        # The project template's bin/ would overwrite the frontend's own, so a frontend gets only the Gemfile rendered.
        def write_frontend_gemfile(gems)
          FileUtils.mkdir_p(project_dir)
          File.write(File.join(project_dir, "Gemfile"), render_project_gemfile(gems))
          ["Gemfile"]
        end

        def render_project_gemfile(gems)
          source = File.read(File.join(Generators::Base.official_dir(PROJECT_TEMPLATE), "Gemfile.erb"))
          ERB.new(source, trim_mode: Generators::Base::ERB_TRIM_MODE).result_with_hash(gems: gems, name: @project.name)
        end

        def project_dir = File.join(@root, @project.path)

        def frontend? = Boto::Templates.frontend?(@project.template)
      end
    end
  end
end
