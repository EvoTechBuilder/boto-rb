# frozen_string_literal: true

module Boto
  module CLI
    # The generated Gemfile.projects of a solution: one version of each gem across all projects.
    class ProjectsGemfile
      FILE_NAME = "Gemfile.projects"
      PROJECT_GEMFILE = "Gemfile"

      def initialize(root:, projects:)
        @root = root
        @projects = projects
      end

      def expected
        GemfileMerger.new(boto_version: Boto::CLI::VERSION, root_gems: RootGemfile.new(@root).gem_names)
                     .merge(entries)
      end

      def current
        File.read(path) if File.file?(path)
      end

      def path = File.join(@root, FILE_NAME)

      def write(content)
        File.write(path, content)
      end

      private

      def entries
        @projects.map do |project|
          declarations = ProjectGemfile.new(File.join(project.path, PROJECT_GEMFILE), root: @root).declarations
          [project.bundle_group, declarations]
        end
      end
    end
  end
end
