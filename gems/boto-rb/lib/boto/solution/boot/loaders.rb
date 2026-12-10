# frozen_string_literal: true

module Boto
  class Boot
    # Sets up, eager loads and unloads the Zeitwerk loaders of a boot. The registry (project name => loader) is the
    # boot's @loaders, shared here, so the boot knows which loaders this call created.
    class Loaders
      def initialize(solution:, root:, warnings:, registry:)
        @solution = solution
        @root = root
        @warnings = warnings
        @loaders = registry
      end

      def loader_for(name)
        @loaders[name] ||= ProjectLoader.new(@solution.project(name), root: @root)
      end

      # The block runs after the loaders are set up and before the eager load (see Boot#load).
      def load_projects(names, created, &before_eager_load)
        loaders = names.map { loader_for(_1) }
        loaders.each(&:setup)
        yield if block_given?
        loaders.each(&:eager_load)
        names.each { prepare_models(_1) }
      rescue Zeitwerk::NameError => error
        discard(created)
        raise loaders.filter_map { _1.misnamed_middleware(error) }.first || error
      rescue StandardError
        discard(created)
        raise
      end

      # Key types come from the project's ids, so its models are prepared once its code is loaded. They compile
      # later, after the plugins had the chance to give them their id and timestamps from the database.
      def prepare_models(name)
        ids = @solution.project(name).ids
        Model::Discovery.models_in(loader_for(name).namespace).reject(&:compiled?).each { _1.prepare!(ids:) }
      end

      def compile_models(name)
        Model::Discovery.models_in(loader_for(name).namespace).each(&:compile!)
      end

      # Without the eager load: the constants resolve on use, so config/plugins.rb can name the project's classes.
      def setup_projects(names)
        names.each { loader_for(_1).setup }
      end

      # Another boot of this process (boto run keeps one per server) already autoloads it: a second loader would
      # be refused by Zeitwerk, and the constants resolve through the first one.
      def managed_elsewhere?(name)
        project = @solution.project(name)
        source_root = ProjectLayout.new(project, dir: File.join(@root, project.path)).source_root
        Zeitwerk::Loader.all_dirs.include?(source_root)
      end

      def discard(names)
        names.each { |name| unload_quietly(name, @loaders.delete(name)) }
      end

      # Safe to call twice; Boot#shutdown stops the apps before this unloads the code.
      def unload_all
        @loaders.each { |name, loader| unload_quietly(name, loader) }
      ensure
        @loaders.clear
      end

      private

      def unload_quietly(name, loader)
        loader.unload
      rescue StandardError => e
        @warnings.write(format(UNLOAD_WARNING, name: name, error: e.class, message: e.message))
      end
    end
  end
end
