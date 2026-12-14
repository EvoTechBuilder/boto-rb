# frozen_string_literal: true

require "open3"

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # A Disk root inside the solution must be ignored by git, or its uploads end up in the repository. Only warns.
        # Outside a git repository nothing is checked.
        class RootIgnored
          MESSAGE = "%<name>s: the root %<root>s of %<storage>s is inside the solution and git does not ignore it " \
                    "(add %<rule>s to .gitignore)"
          GIT = "git"
          DIRECTORY_SUFFIX = "/"

          def initialize(project:, root:, services:, runner: Open3.method(:capture2e))
            @project = project
            @root = File.expand_path(root)
            @dir = File.join(@root, project.path)
            @services = services
            @runner = runner
          end

          def warnings
            return [] unless git_repository?

            disks = @services.services_of(StorageServices::DISK)
            disks.filter_map { |name, entry| message(name, entry[StorageServices::ROOT_KEY]) }
          end

          private

          def message(storage, root)
            return unless root.is_a?(String)

            rule = inside_solution(root)
            return if rule.nil? || ignored?(rule)

            format(MESSAGE, name: @project.name, root: root, storage: storage, rule: rule)
          end

          # The root as a path from the solution folder, with a trailing slash (git matches folders that way).
          def inside_solution(root)
            absolute = File.expand_path(root, @dir)
            prefix = "#{@root}/"
            return unless absolute.start_with?(prefix)

            absolute.delete_prefix(prefix) + DIRECTORY_SUFFIX
          end

          def ignored?(rule) = git_success?("check-ignore", "-q", rule)

          def git_repository? = git_success?("rev-parse", "--is-inside-work-tree")

          def git_success?(*args)
            _output, status = @runner.call(GIT, "-C", @root, *args)
            status.success?
          rescue Errno::ENOENT
            false # git is not installed: nothing to check
          end
        end
      end
    end
  end
end
