# frozen_string_literal: true

require "uri"

module Boto
  module Plugins
    # Connects the project to its database through a Boto::Orm::Pool. The pool is registered under the project
    # namespace at start, and it answers the /health/ready probe with a test query.
    # The connection comes from config/database.yml only.
    class Database < Boto::Plugin
      MASK = "***"
      UNPARSEABLE_URL = "[unparseable url]"
      HEALTH_CHECK = :database
      HEALTH_SQL = "SELECT 1"
      POOL_MESSAGE = "database: pool must be a positive Integer"
      NO_SOURCE_MESSAGE = "database: needs config/database.yml in the project"
      URL_REMOVED_MESSAGE = "database: url: was removed in 1.0; move it to config/database.yml"
      LOGGER_REMOVED_MESSAGE = "the :database logger option was removed in Boto 3.0; use :telemetry or pool.instrument"
      SUMMARY_KEYS = %i[adapter host port database].freeze

      # No #call: the plugin only has a lifecycle (connect, disconnect, health), so the core leaves it out of
      # every request stack.

      def attach(app)
        @namespace = Object.const_get(app.title)
      end

      # The query hook watches the pool only after the repositories check, so a failed boot leaves nothing watched.
      def start
        Boto::Repository::Accessors.resolve_all!(@namespace)
        database = open_connection
        check_repositories(database)
        Boto::Database::QueryHook.watch(database)
        @database = database
        Boto::Database::Connections.register(@namespace, @database)
      end

      # Safe to call twice: the second call finds nothing left to close.
      def stop
        return unless @database

        Boto::Database::Connections.unregister(@namespace)
        Boto::Database::QueryHook.unwatch(@database)
        @database.disconnect
        @database = nil
      end

      def health_checks
        { HEALTH_CHECK => -> { @database.select(HEALTH_SQL) } }
      end

      def inspect
        "#<#{self.class.name} target=#{masked_target} pool=#{@pool}>"
      end

      def open_connection
        Boto::Database::Connections.open(@url, @options, size: @pool, time_zone: write_time_zone)
      end

      private

      # UTC is nil for the Orm, which then writes the same text as before the time zone existed.
      def write_time_zone
        zone = Boto.database_time_zone
        zone.utc? ? nil : zone.tzinfo
      end

      def configure(url: nil, pool: nil, logger: nil)
        raise ArgumentError, URL_REMOVED_MESSAGE unless url.nil?
        raise ArgumentError, LOGGER_REMOVED_MESSAGE unless logger.nil?

        configure_file(pool)
      end

      def configure_file(pool)
        raise ArgumentError, NO_SOURCE_MESSAGE unless config_file?

        settings = Boto::Database::ConfigFile.load(config_path, env_name: env_name, env: env, project_dir: project_dir,
                                                                credentials: project_credentials)
        @url = settings.url
        @options = settings.options
        @pool = validate_pool(pool || settings.pool)
      end

      def config_file? = project_dir && File.file?(config_path)

      def config_path = File.join(project_dir.to_s, Boto::Database::ConfigFile::RELATIVE_PATH)

      def validate_pool(pool)
        return pool if pool.is_a?(Integer) && pool.positive?

        raise ArgumentError, POOL_MESSAGE
      end

      # Runs before the connection is registered, so a failed check leaves no connection behind. The shapes are
      # inferred for all the models before any of them compiles, so a relationship sees the right ids.
      def check_repositories(database)
        found = repositories
        found.each { it.infer_shape!(database) }
        found.each { it.prepare!(database) }
        found.each { it.check!(database) }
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
        return masked_url(@url) if @url

        @options.slice(*SUMMARY_KEYS).inspect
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
