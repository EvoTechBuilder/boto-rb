# frozen_string_literal: true

module Boto
  module CLI
    # The generated Gemfile.projects of a solution: one version of each gem across all projects.
    class ProjectsGemfile
      FILE_NAME = "Gemfile.projects"
      PROJECT_GEMFILE = "Gemfile"
      EVAL_PATTERN = /^\s*eval_gemfile\s+["']#{Regexp.escape(FILE_NAME)}["']/

      # A solution made by `boto new` loads this file from its root Gemfile; older ones keep the gems there.
      def self.enabled?(root)
        path = File.join(root, RootGemfile::FILE_NAME)
        File.file?(path) && EVAL_PATTERN.match?(File.read(path))
      end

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

      # A frontend has no Gemfile of its own, so it gets no group.
      def entries
        @projects.reject { Boto::Templates.frontend?(_1.template) }.map do |project|
          declarations = ProjectGemfile.new(File.join(project.path, PROJECT_GEMFILE), root: @root).declarations
          [project.bundle_group, declarations]
        end
      end
    end
  end
end
