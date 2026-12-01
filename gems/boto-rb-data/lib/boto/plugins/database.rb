# frozen_string_literal: true

require "sequel"
require "uri"

module Boto
  module Plugins
    # Connects the project to its database with Sequel. The connection is registered under the project
    # namespace at start, and it answers the /health/ready probe with a test query.
    # Without options it reads config/database.yml; a url: option is deprecated and wins over the file.
    class Database < Boto::Plugin
      MASK = "***"
      UNPARSEABLE_URL = "[unparseable url]"
      FIBER_EXTENSION = :fiber_concurrency
      HEALTH_CHECK = :database
      URL_MESSAGE = "database: url must be a non-empty String or a callable that returns one"
      POOL_MESSAGE = "database: pool must be a positive Integer"
      NO_SOURCE_MESSAGE = "database: needs url: or config/database.yml in the project"
      DEPRECATED_URL_MESSAGE = "database: url: in config/plugins.rb is deprecated; move it to config/database.yml"
      SUMMARY_KEYS = %i[adapter host port database].freeze

      # No #call: the plugin only has a lifecycle (connect, disconnect, health), so the core leaves it out of
      # every request stack.

      def attach(app)
        @namespace = Object.const_get(app.title)
      end

      def start
        Sequel.extension FIBER_EXTENSION
        database = open_connection
        database.extend(Boto::Database::QueryHook::DatabaseExtension)
        check_repositories(database)
        @database = database
        Boto::Database::Connections.register(@namespace, @database)
      end

      # Safe to call twice: the second call finds nothing left to close.
      def stop
        return unless @database

        Boto::Database::Connections.unregister(@namespace)
        @database.disconnect
        @database = nil
      end

      def health_checks
        { HEALTH_CHECK => -> { @database.test_connection } }
      end

      def inspect
        "#<#{self.class.name} target=#{masked_target} pool=#{@pool}>"
      end

      # A new Sequel::Database on every call, not registered: the caller owns it and must disconnect it.
      def open_connection
        Boto::Database::SqliteUrl.prepare(@target)
        Sequel.connect(@target, max_connections: @pool, test: true, logger: @logger)
      rescue StandardError => error
        # cause: nil keeps the driver error, which may print the URL, out of the boot report.
        raise Boto::Database::ConnectionError, "database: could not connect (#{error.class})", cause: nil
      end

      private

      def configure(url: nil, pool: nil, logger: nil, warn_output: $stderr)
        @logger = logger
        url ? configure_url(url, pool, warn_output) : configure_file(pool)
      end

      def configure_url(url, pool, warn_output)
        warn_output.puts(DEPRECATED_URL_MESSAGE)
        @target = resolve_url(url)
        @pool = validate_pool(pool || Boto::Database::ConnectionSettings::DEFAULT_POOL)
      end

      def configure_file(pool)
        raise ArgumentError, NO_SOURCE_MESSAGE unless config_file?

        settings = Boto::Database::ConfigFile.load(config_path, env_name: env_name, env: env, project_dir: project_dir)
        @target = settings.target
        @pool = validate_pool(pool || settings.pool)
      end

      def config_file? = project_dir && File.file?(config_path)

      def config_path = File.join(project_dir.to_s, Boto::Database::ConfigFile::RELATIVE_PATH)

      # A callable is resolved here, at boot, so a missing secret (KeyError) stops the boot.
      def resolve_url(url)
        value = url.respond_to?(:call) ? url.call : url
        return value if value.is_a?(String) && !value.strip.empty?

        raise ArgumentError, URL_MESSAGE
      end

      def validate_pool(pool)
        return pool if pool.is_a?(Integer) && pool.positive?

        raise ArgumentError, POOL_MESSAGE
      end

      # Runs before the connection is registered, so a failed check leaves no connection behind. The shapes are
      # inferred for all the models before any of them compiles, so a relationship sees the right ids.
      def check_repositories(database)
        found = repositories
        found.each { _1.infer_shape!(database) }
        found.each(&:prepare!)
        found.each { _1.check!(database) }
      rescue StandardError
        database.disconnect
        raise
      end

      # Only the classes already loaded: the core eager loads the project code before it starts the plugins.
      def repositories
        prefix = "#{@namespace.name}::"
        Boto::Repository.subclasses.select do |repository|
          repository.name.to_s.start_with?(prefix) && repository.declared?
        end
      end

      def masked_target
        return masked_url(@target) unless @target.is_a?(Hash)

        @target.slice(*SUMMARY_KEYS).inspect
      end

      def masked_url(url)
        uri = URI.parse(url)
        uri.password = MASK if uri.password
        uri.to_s
      rescue URI::InvalidURIError
        UNPARSEABLE_URL
      end
    end
  end
end
