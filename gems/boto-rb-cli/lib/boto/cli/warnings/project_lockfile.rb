# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Bundler run inside a project folder writes a Gemfile.lock that nothing reads: the solution keeps one
      # at the root. Only warns; nothing here fails.
      class ProjectLockfile
        LOCKFILE = "Gemfile.lock"
        MESSAGE = "%<name>s: %<path>s is never read: the solution has a single Gemfile.lock at the root; " \
                  "delete it and run boto bundle"

        def initialize(project:, dir:)
          @project = project
          @dir = dir
        end

        def warnings
          return [] unless File.file?(File.join(@dir, LOCKFILE))

          [format(MESSAGE, name: @project.name, path: File.join(@project.path, LOCKFILE))]
        end
      end
    end
  end
end
