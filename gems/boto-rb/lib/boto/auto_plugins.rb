# frozen_string_literal: true

module Boto
  # Plugins that a gem turns on by itself when a project has what they need (e.g. :database with config/database.yml).
  # Each gem ships boto/auto_plugins/*.rb, which registers a condition over the project directory.
  module AutoPlugins
    GEM_PATTERN = "boto/auto_plugins/*.rb"
    LOCK = Mutex.new

    class << self
      # Internal: called by the files in boto/auto_plugins while the registry loads.
      def register(name, &condition)
        raise ArgumentError, "auto plugins can only be registered from boto/auto_plugins files" unless @collecting
        raise ArgumentError, "auto plugin :#{name} needs a condition block" unless condition

        @collecting[name.to_sym] = condition
      end

      # Adds each auto plugin whose condition holds for the project and that the project does not declare itself.
      def apply(config, project_dir)
        registry.each do |name, condition|
          next if config.declared?(name) || !condition.call(project_dir)

          config.declare_plugin(name)
        end
        config
      end

      # For tests: forgets the registry so the next lookup loads it again.
      def reset!
        LOCK.synchronize { @registry = nil }
      end

      private

      def registry
        @registry || LOCK.synchronize { @registry || load_registry }
      end

      def load_registry
        @collecting = {}
        # load, not require: a reset! must run the registrations again.
        gem_files.each { |path| load(path) }
        @registry = @collecting.freeze
      ensure
        @collecting = nil
      end

      # realpath + uniq: the same file can be on $LOAD_PATH twice.
      def gem_files
        Gem.find_files(GEM_PATTERN).map { File.realpath(_1) }.uniq.sort
      end
    end
  end
end
