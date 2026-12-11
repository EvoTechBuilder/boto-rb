# frozen_string_literal: true

module Boto
  module Web
    # UI kits: a gem ships components, templates and CSS the way a web project does. Its
    # lib/boto/ui/<name>/ui.rb declares the kit, and load finds those files in the bundle.
    # Like Boto::Templates, the registry fills once per process when the kit files load.
    module UI
      Kit = Data.define(:name, :prefix, :root, :gem_name)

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

        # Loads each kit file once, by realpath, so a second call loads nothing new.
        def load(find_files: Gem.method(:find_latest_files))
          LOCK.synchronize { load_new_files(find_files.call(GEM_PATTERN)) }
          registry.values
        end

        # The kits whose gem the Bundler group declares (the project's boto_project_<name> group).
        def for_project(group, kits:, dependencies: -> { Bundler.definition.dependencies })
          return [] unless defined?(Bundler)

          gems = dependencies.call.select { |dep| dep.groups.include?(group.to_sym) }.map(&:name)
          kits.select { |kit| gems.include?(kit.gem_name) }
        end

        # For tests: forgets the kits and the files loaded, so the next load runs them again.
        def reset!
          LOCK.synchronize do
            @registry = nil
            @loaded_paths = nil
          end
        end

        private

        def registry = @registry ||= {}

        def loaded_paths = @loaded_paths ||= Set.new

        def load_new_files(paths)
          paths.map { |path| File.realpath(path) }.uniq.each do |path|
            next if loaded_paths.include?(path)

            # Kernel.load: the module's own load (the public entry point) shadows it here.
            Kernel.load(path)
            loaded_paths << path
          end
        end

        def checked_prefix(prefix)
          return if prefix.nil?

          prefix = prefix.to_s
          raise ReservedPrefixError, "UI kit prefix #{RESERVED_PREFIX.inspect} is reserved for the framework" if prefix == RESERVED_PREFIX

          prefix
        end

        # The gem whose folder holds the ui.rb; nil when the file is outside every spec.
        def gem_name_for(path, specs)
          specs.find { |spec| path.start_with?(File.join(spec.full_gem_path, "")) }&.name
        end

        def duplicate_message(existing, kit)
          "UI kit :#{kit.name} is defined twice, by #{existing.root} and #{kit.root}"
        end
      end
    end
  end
end
