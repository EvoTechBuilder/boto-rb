# frozen_string_literal: true

module Boto
  module CLI
    # A gem adds a Rack app that `boto run` serves beside the solution: it ships boto/companions/<name>.rb, which
    # calls define. The registry loads those files on the first lookup, like the auto plugins of the core.
    module Companion
      GEM_PATTERN = "boto/companions/*.rb"
      LOCK = Mutex.new

      class << self
        # nil means the files the gems ship; tests set it to keep the bundle's companions out of their runs.
        attr_writer :gem_files

        def define(name, &block)
          raise ArgumentError, "companion name must be a Symbol, got #{name.inspect}" unless name.is_a?(Symbol)
          raise ArgumentError, "companion :#{name} needs a define block" unless block
          raise ArgumentError, "companion :#{name} is already defined" if definitions.key?(name)

          setup = Setup.new(name)
          block.call(setup)
          definitions[name] = setup.definition
        end

        # The registered companions, in the order their files were loaded.
        def all
          LOCK.synchronize do
            load_gem_files unless @loaded
            definitions.values
          end
        end

        # For tests: forgets the registry so the next lookup loads the gem files again.
        def reset!
          LOCK.synchronize do
            @definitions = nil
            @loaded = false
          end
        end

        private

        def definitions = @definitions ||= {}

        # load, not require: a reset! must run the registrations again.
        # realpath + uniq: the same file can be on $LOAD_PATH twice.
        def load_gem_files
          (@gem_files || Gem.find_files(GEM_PATTERN)).map { File.realpath(_1) }.uniq.sort.each { load(_1) }
          @loaded = true
        end
      end
    end
  end
end
