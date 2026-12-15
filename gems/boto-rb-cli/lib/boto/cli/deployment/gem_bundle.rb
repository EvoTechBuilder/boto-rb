# frozen_string_literal: true

require "fileutils"
require "pathname"

module Boto
  module CLI
    module Deployment
      # Copies what one service needs from the solution into a reduced solution at `out`.
      class GemBundle
        BOTOFILE_NAME = "Botofile"
        PROJECT_GEMFILE = "Gemfile"
        ROOT_FILES = %w[Gemfile Gemfile.projects Gemfile.lock .ruby-version].freeze
        CREDENTIALS_DIR = "config/credentials"
        # node_modules and dist of a spa are rebuilt in the image (npm ci, npm run build). storage is the default
        # root of a Disk service: its files are data of the machine, like tmp.
        EXCLUDED_DIRS = %w[test tmp log storage node_modules dist].freeze
        ENV_FILE = ".env"
        ENV_FILE_PREFIX = ".env."
        # A local SQLite database (and its -wal, -shm, -journal) is data of this machine, never part of the deploy.
        SQLITE_FILE = /\.sqlite3(-\w+)?\z/
        # Keys (config/master.key and the like) stay with the developer: the image gets the encrypted file only.
        KEY_SUFFIX = ".key"
        PARENT_DIR = ".."
        PATH_SOURCE = :path
        GATEWAY_TEMPLATE = :gateway

        def initialize(root:, solution:, project_name:, out:)
          @root = root
          @solution = solution
          @project_name = project_name
          @out = out
        end

        # Returns the projects copied and the ones left out, both as names.
        def copy
          FileUtils.mkdir_p(@out)
          names = closure
          names.each { copy_project(it) }
          ROOT_FILES.select { File.file?(File.join(@root, it)) }.each { copy_file(it) }
          copy_tree(CREDENTIALS_DIR)
          local_gem_paths(names).uniq.each { copy_tree(it) }
          write_botofile(names)
          { projects: names, skipped: @solution.projects.map(&:name) - names }
        end

        private

        # A gateway's refs only route services in development; in production it only monitors. A frontend reads its
        # APIs from the src/api/ it was built with. Both ship alone. The management UI is no project: it ships none.
        def closure
          return [] if management_ui?

          ships_alone? ? [@project_name] : [*@solution.dependencies_of(@project_name), @project_name]
        end

        def ships_alone? = !management_ui? && (gateway? || frontend?)

        # Checked before any project lookup: the management UI has no project to look up.
        def management_ui? = @project_name == Boto::Botofile::MANAGEMENT_UI_PROJECT

        def template = @solution.project(@project_name).template

        def gateway? = template == GATEWAY_TEMPLATE

        def frontend? = Boto::Templates.frontend?(template)

        def copy_project(name)
          project = @solution.project(name)
          copy_tree(project.path, skip: disk_roots(project))
        end

        # The Disk roots hold uploads, not code: the image gets config/storage.yml and never these folders.
        def disk_roots(project)
          StorageServices.new(project: project, root: @root, env: {}).disk_roots.map { Pathname.new(it).cleanpath.to_s }
        end

        def copy_tree(relative, skip: [])
          source = File.join(@root, relative)
          return unless File.directory?(source)

          files_under(source).each do |file|
            copy_file(File.join(relative, file)) unless excluded?(file) || skipped?(file, skip)
          end
        end

        def skipped?(file, roots) = roots.any? { file.start_with?("#{it}/") }

        def files_under(dir)
          Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).select { File.file?(File.join(dir, it)) }
        end

        def excluded?(relative)
          EXCLUDED_DIRS.include?(relative.split("/").first) || env_file?(File.basename(relative)) ||
            SQLITE_FILE.match?(relative) || key_file?(File.basename(relative))
        end

        def env_file?(name) = name == ENV_FILE || name.start_with?(ENV_FILE_PREFIX)

        def key_file?(name) = name.end_with?(KEY_SUFFIX)

        def copy_file(relative)
          destination = File.join(@out, relative)
          FileUtils.mkdir_p(File.dirname(destination))
          FileUtils.cp(File.join(@root, relative), destination, preserve: true)
        end

        def local_gem_paths(names)
          names.flat_map do |name|
            declarations_of(name).filter_map { |declaration| local_path(declaration) }
          end
        end

        def declarations_of(name)
          path = File.join(@solution.project(name).path, PROJECT_GEMFILE)
          Gemfiles::ProjectGemfile.new(path, root: @root).declarations
        end

        def local_path(declaration)
          source = declaration.source
          return unless source[:type] == PATH_SOURCE

          path = source[:path]
          raise Error, outside_message(declaration, path) if outside?(path)

          path
        end

        def outside?(path) = Pathname.new(path).each_filename.first == PARENT_DIR

        def outside_message(declaration, path)
          %(gem "#{declaration.name}" in #{declaration.file} uses path "#{path}", ) +
            "outside the solution; it cannot go into the image"
        end

        def write_botofile(names)
          source = File.read(File.join(@root, BOTOFILE_NAME), encoding: Encoding::UTF_8)
          kept = Workspace::BotofileEditor.keep_projects(source, names)
          kept = Workspace::BotofileEditor.drop_refs(kept, project: @project_name) if ships_alone?
          File.write(File.join(@out, BOTOFILE_NAME), kept)
        end
      end
    end
  end
end
