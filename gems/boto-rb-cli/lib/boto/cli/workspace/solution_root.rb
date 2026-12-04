# frozen_string_literal: true

module Boto
  module CLI
    module Workspace
      # Finds the solution a folder belongs to, and the project whose folder holds a given folder.
      module SolutionRoot
        def self.find(start)
          dir = File.expand_path(start)
          loop do
            return dir if File.file?(File.join(dir, Command::BOTOFILE_NAME))

            parent = File.dirname(dir)
            return if parent == dir

            dir = parent
          end
        end

        # The deepest project folder that contains dir, so a project nested in another's folder wins.
        def self.project_for(projects, root:, dir:)
          folder = File.expand_path(dir)
          candidates = projects.select { |project| contains?(project_folder(root, project), folder) }
          candidates.max_by { |project| project.path.size }&.name
        end

        def self.project_folder(root, project) = File.expand_path(File.join(root, project.path))

        def self.contains?(base, dir) = dir == base || dir.start_with?(base + File::SEPARATOR)
      end
    end
  end
end
