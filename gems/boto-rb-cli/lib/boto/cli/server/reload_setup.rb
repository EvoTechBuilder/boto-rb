# frozen_string_literal: true

module Boto
  module CLI
    class Server
      # Builds the Reloader of a development run: the files whose change reloads the solution, and the manifests whose
      # change asks for a restart instead.
      class ReloadSetup
        CONFIG_FOLDER = "config"
        RUBY_TREE = "**/*.rb"
        # The templates, styles and scripts of a web project: the boot reads them, so a change reloads the solution.
        VIEW_TREE = "**/*.{erb,css,js}"
        HELPERS_FOLDER = "helpers"
        ENV_FILES_GLOB = ".env*"
        GEMFILE = "Gemfile"
        GEMFILE_LOCK = "Gemfile.lock"

        # load_solution: the Reloader calls it again on each reload, so it must read the Botofile each time.
        def initialize(cwd:, out:, err:, env:, load_solution:)
          @cwd = cwd
          @out = out
          @err = err
          @env = env
          @load_solution = load_solution
        end

        def build_reloader(plan, ports, env_name, process_env, after_reload:, before_reload: -> {})
          Reloader.new(
            root: @cwd, ports: ports, env_name: env_name, out: @out, err: @err,
            load_solution: @load_solution,
            watcher: FileWatcher.new(code_patterns(plan)),
            manifest_watchers: manifest_watchers, env: @env, process_env: process_env,
            before_reload: before_reload, after_reload: after_reload
          )
        end

        def code_patterns(plan)
          plan.projects.flat_map do |project|
            dir = File.join(@cwd, project.path)
            [*code_globs(project, dir), File.join(dir, CONFIG_FOLDER, RUBY_TREE), File.join(dir, ENV_FILES_GLOB),
             *view_globs(project, dir)]
          end
        end

        def manifest_watchers
          { Command::BOTOFILE_NAME => manifest_watcher(Command::BOTOFILE_NAME),
            GEMFILE => manifest_watcher(GEMFILE, GEMFILE_LOCK),
            Reloader::SOLUTION_ENV => manifest_watcher(ENV_FILES_GLOB) }
        end

        private

        # The loaded top-level folders, plus the folder of each kind even before it exists, so a schemas/ created
        # while boto run is up is watched. An ignore: nested under a loaded folder is still watched (at most a reload).
        def code_globs(project, dir)
          layout = Boto::ProjectLayout.new(project, dir: dir)
          folders = layout.code_dirs + Boto::ProjectLayout::CODE_KINDS.map { layout.folder(it) }
          folders.uniq.map { File.join(dir, it, RUBY_TREE) }
        end

        # Only web projects have views; their folders sit under src/ (or the flat layout), so the layout gives the roots.
        def view_globs(project, dir)
          return [] unless Boto::Templates.web?(project.template)

          layout = Boto::ProjectLayout.new(project, dir: dir)
          roots = [layout.views_root, layout.assets_root, File.join(layout.source_root, HELPERS_FOLDER)]
          roots.map { File.join(it, VIEW_TREE) }
        end

        def manifest_watcher(*names)
          FileWatcher.new(names.map { |name| File.join(@cwd, name) })
        end
      end
    end
  end
end
