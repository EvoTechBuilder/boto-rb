# frozen_string_literal: true

module Boto
  module Storage
    # The services of one project, built from the config/storage.yml read at the boot. The default (app.storage)
    # is built at the boot, with its Mirror parts; the other services are built on the first fetch. The cache is
    # the only mutable state, and it lives in the instance.
    class Registry
      NOT_SET_MESSAGE = "%<path>s: app.storage is not set; declares %<names>s"
      UNDECLARED_MESSAGE = "%<path>s: app.storage :%<name>s is not declared; declares %<names>s"
      UNKNOWN_NAME_MESSAGE = "storage service %<name>s is not declared in %<path>s"
      PATH_MESSAGE = "%<path>s: %<name>s serves its URLs at %<own>s, but the project serves them at %<shared>s"

      attr_reader :default, :path

      # config is the Hash of ConfigFile.parse; default is the app.storage name; path is the file's relative path.
      def initialize(config:, default:, project_dir:, path:)
        @config = config
        @file = path
        @builder = Builder.new(file: path, project_dir: project_dir)
        @services = {}
        @mutex = Mutex.new
        @default = fetch(default_name(default))
        @path = @default.path
        @services.each { |key, service| check_path!(key, service) }
      end

      def fetch(name)
        key = name.to_s
        cached(key) || remember(key, build(key))
      end

      def services_in_use = @mutex.synchronize { @services.values }

      private

      def default_name(default)
        raise ConfigError, format(NOT_SET_MESSAGE, path: @file, names: names) if default.nil?
        return default.to_s if @config.key?(default.to_s)

        raise ConfigError, format(UNDECLARED_MESSAGE, path: @file, name: default, names: names)
      end

      def names = @config.keys.join(", ")

      def build(key)
        entry = @config.fetch(key) { raise UnknownService, format(UNKNOWN_NAME_MESSAGE, name: key, path: @file) }
        @builder.build(key, entry) { |part| fetch(part) }
      end

      def cached(key) = @mutex.synchronize { @services[key] }

      # Two fibers can build the same name at once; the first one stored wins.
      def remember(key, service)
        @mutex.synchronize do
          check_path!(key, service)
          @services[key] ||= service
        end
      end

      # The @path is nil while the default is being built; the sweep in the constructor covers those services.
      def check_path!(key, service)
        return if @path.nil? || service.path == @path

        raise ConfigError, format(PATH_MESSAGE, path: @file, name: key, own: service.path, shared: @path)
      end
    end
  end
end
