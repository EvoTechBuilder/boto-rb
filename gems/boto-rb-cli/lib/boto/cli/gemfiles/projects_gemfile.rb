# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # The generated Gemfile.projects of a solution: one version of each gem across all projects.
      class ProjectsGemfile
        FILE_NAME = "Gemfile.projects"
        PROJECT_GEMFILE = "Gemfile"
        EVAL_PATTERN = /^\s*eval_gemfile\s+["']#{Regexp.escape(FILE_NAME)}["']/

        # A solution made by `boto new` loads this file from its root Gemfile; older ones keep the gems there.
        def self.enabled?(root)
          path = File.join(root, RootGemfile::FILE_NAME)
          File.file?(path) && EVAL_PATTERN.match?(File.read(path, encoding: Encoding::UTF_8))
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
          File.read(path, encoding: Encoding::UTF_8) if File.file?(path)
        end

        def path = File.join(@root, FILE_NAME)

        def write(content)
          File.write(path, content)
        end

        private

        # Only a project with a Gemfile of its own gets a group: a frontend from before the Gemfile has none.
        def entries
          @projects.filter_map do |project|
            path = File.join(project.path, PROJECT_GEMFILE)
            next unless File.file?(File.join(@root, path))

            [project.bundle_group, ProjectGemfile.new(path, root: @root).declarations]
          end
        end
      end
    end
  end
end
