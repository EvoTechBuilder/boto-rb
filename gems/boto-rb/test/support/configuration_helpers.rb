# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module ConfigurationTestPlugins
  class Hosts < Boto::Plugin
    scope :global
  end

  class RateLimit < Boto::Plugin; end
  class CustomThing < Boto::Plugin; end
  class Other < Boto::Plugin; end

  class Allowing < Boto::Plugin
    attr_reader :allow

    private

    def configure(allow:)
      @allow = allow
    end
  end

  class Pooled < Boto::Plugin
    attr_reader :url, :pool

    private

    def configure(url:, pool: 1)
      @url = url
      @pool = pool
    end
  end

  # Records each instance in the log array passed as option, so tests can count builds.
  class Counting < Boto::Plugin
    private

    def configure(log:)
      log << self
    end
  end

  # Calls the option value, so tests can check whether a lambda ran.
  class Resolving < Boto::Plugin
    attr_reader :value

    private

    def configure(value:)
      @value = value.call
    end
  end
end

module Boto
  module Plugins; end

  # Shared by the Configuration tests: a fresh configuration per test and helpers to write config files.
  module ConfigurationHelpers
    CURRENT_KEY = Boto::Configuration::CURRENT_KEY

    def setup
      @config = Boto::Configuration.new(env_name: "test")
      Boto::Plugins.const_set(:TestEcho, Class.new(Boto::Plugin))
    end

    def teardown
      Boto::Plugins.send(:remove_const, :TestEcho)
      Boto::Plugins.send(:remove_const, :LookupProbe) if Boto::Plugins.const_defined?(:LookupProbe, false)
      Thread.current[CURRENT_KEY] = nil
    end

    private

    HOSTS_PLUGINS_FILE = "Boto::Plugin.configure { |plugin| plugin.use ConfigurationTestPlugins::Hosts }\n"

    # Relative to a project's config folder, in the order Configuration.load expects.
    CONFIG_PATHS = ["app.rb", "plugins.rb", "environments/development.rb",
                    "environments/development/app.rb", "environments/development/plugins.rb"].freeze

    def config_paths(dir) = CONFIG_PATHS.map { File.join(dir, _1) }

    def write_config(dir, relative_path, source)
      path = File.join(dir, relative_path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)
      path
    end

    def names(plugins)
      plugins.map { |plugin| plugin.class.plugin_name }
    end

    def with_phase(name, &block)
      @config.with_phase(name, &block)
    end

    def write_app(dir, source)
      write_file(dir, "app.rb", source)
    end

    def write_file(dir, name, source)
      path = File.join(dir, name)
      File.write(path, source)
      path
    end

    # Puts boto/<feature>.rb on $LOAD_PATH for the block; undoes the load path and feature cache after.
    def with_feature(feature, source)
      Dir.mktmpdir do |dir|
        Dir.mkdir(File.join(dir, "boto"))
        File.write(File.join(dir, "boto", "#{feature}.rb"), source)
        $LOAD_PATH.unshift(dir)
        begin
          yield
        ensure
          $LOAD_PATH.delete(dir)
          $LOADED_FEATURES.reject! { |loaded| loaded.end_with?("/boto/#{feature}.rb") }
        end
      end
    end

    def with_current(config)
      previous = Thread.current[CURRENT_KEY]
      Thread.current[CURRENT_KEY] = config
      yield
    ensure
      Thread.current[CURRENT_KEY] = previous
    end
  end
end
