# frozen_string_literal: true

module Boto
  module Web
    # UI kits: a gem ships components, templates and CSS the way a web project does. Its
    # lib/boto/ui/<name>/ui.rb declares the kit, and load finds those files in the bundle.
    # Like Boto::Templates, the registry fills once per process when the kit files load.
    module UI
      SRC_PATH = "src"
      COMPONENTS_PATH = File.join(SRC_PATH, "components")
      TEMPLATES_PATH = File.join(SRC_PATH, "views", "_components")
      ASSETS_PATH = File.join(SRC_PATH, "assets")
      HOOKS_FOLDER = "hooks"
      APP_CSS_FILE = "application.css"
      WORD_SEPARATOR = "_"

      Kit = Data.define(:name, :prefix, :root, :gem_name) do
        # Boto::UI::Testkit for the kit :testkit, as a project's namespace is derived from its name.
        def namespace_name = "Boto::UI::#{name.to_s.split(WORD_SEPARATOR).map(&:capitalize).join}"
        def components_namespace_name = "#{namespace_name}::Components"
        def components_root = File.join(root, COMPONENTS_PATH)
        def templates_root = File.join(root, TEMPLATES_PATH)
        def src_root = File.join(root, SRC_PATH)
        def hooks_root = File.join(root, ASSETS_PATH, HOOKS_FOLDER)
        def app_css = File.join(root, ASSETS_PATH, APP_CSS_FILE)

        # Nil until the kit is mounted (see UI.load): the constants exist only after its components load.
        def components_module
          Object.const_get(components_namespace_name) if Object.const_defined?(components_namespace_name)
        end

        def owns?(klass) = klass.name.to_s.start_with?("#{components_namespace_name}::")

        # The selector a project's templates write: the kit's prefix goes in front, as "tk-card".
        def selector_for(selector) = prefix ? "#{prefix}-#{selector}" : selector
      end

      class Error < StandardError; end
      class DuplicateKitError < Error; end
      # An ArgumentError, like the other checks of the DSL arguments.
      class ReservedPrefixError < ArgumentError; end

      GEM_PATTERN = "boto/ui/*/ui.rb"
      RESERVED_PREFIX = "boto"
      # Loading runs the kit files, and their define calls, so the lock wraps only the load loop.
      LOCK = Mutex.new

      class << self
        # Called from a kit's ui.rb. The kit's root is the folder of that file (src/ lives under it).
        def define(name, prefix: nil, path: caller_locations(1, 1).first.absolute_path, specs: Gem.loaded_specs.values)
          kit = Kit.new(name: name.to_sym, prefix: checked_prefix(prefix), root: File.dirname(path),
                        gem_name: gem_name_for(path, specs))
          existing = registry[kit.name]
          raise DuplicateKitError, duplicate_message(existing, kit) if existing

          registry[kit.name] = kit
        end

        # Loads each kit file once, by realpath, so a second call loads nothing new. Each kit's components are
        # mounted once per process: their constants stay defined, so a later boot reuses them.
        def load(find_files: Gem.method(:find_latest_files))
          LOCK.synchronize do
            load_new_files(find_files.call(GEM_PATTERN))
            registry.each_value { mount_components(it) }
          end
          registry.values
        end

        # The loaded kit a component class belongs to, or nil for a project's own.
        def kit_of(klass) = registry.values.find { it.owns?(klass) }

        # The kits whose gem the Bundler group declares (the project's boto_project_<name> group).
        def for_project(group, kits:, dependencies: -> { Bundler.definition.dependencies })
          return [] unless defined?(Bundler)

          gems = dependencies.call.select { |dep| dep.groups.include?(group.to_sym) }.map(&:name)
          kits.select { |kit| gems.include?(kit.gem_name) }
        end

        # For tests: forgets the kits and the files loaded, so the next load runs them again. The mounted
        # components stay: their constants cannot be defined twice.
        def reset!
          LOCK.synchronize do
            @registry = nil
            @loaded_paths = nil
          end
        end

        private

        def registry = @registry ||= {}

        def loaded_paths = @loaded_paths ||= Set.new

        def mounted_components = @mounted_components ||= {}

        def load_new_files(paths)
          paths.map { |path| File.realpath(path) }.uniq.each do |path|
            next if loaded_paths.include?(path)

            # Kernel.load: the module's own load (the public entry point) shadows it here.
            Kernel.load(path)
            loaded_paths << path
          end
        end

        def mount_components(kit)
          mounted_components.fetch(kit.root) { mounted_components[kit.root] = ComponentsLoader.new(kit).mount }
        end

        def checked_prefix(prefix)
          return if prefix.nil?

          prefix = prefix.to_s
          if prefix == RESERVED_PREFIX
            raise ReservedPrefixError,
                  "UI kit prefix #{RESERVED_PREFIX.inspect} is reserved for the framework"
          end

          prefix
        end

        # The gem whose folder holds the ui.rb; nil when the file is outside every spec. The nearest folder wins: a kit
        # under another gem's test folder belongs to its own gem.
        def gem_name_for(path, specs)
          specs.select { |spec| path.start_with?(File.join(spec.full_gem_path, "")) }
               .max_by { it.full_gem_path.length }&.name
        end

        def duplicate_message(existing, kit)
          "UI kit :#{kit.name} is defined twice, by #{existing.root} and #{kit.root}"
        end
      end
    end
  end
end
