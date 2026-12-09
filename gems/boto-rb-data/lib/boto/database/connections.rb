# frozen_string_literal: true

require "sequel"

module Boto
  module Database
    # Databases of the running projects, keyed by namespace. The :database plugin fills it at start and
    # empties it at stop, so it only changes at boot and shutdown; the lock covers the hand-off between threads.
    class Connections
      @registry = {}
      @lock = Mutex.new

      class << self
        def register(namespace, database)
          @lock.synchronize { @registry[namespace] = database }
        end

        def unregister(namespace)
          @lock.synchronize { @registry.delete(namespace) }
        end

        def registered?(namespace)
          @lock.synchronize { @registry.key?(namespace) }
        end

        def for(namespace)
          database = @lock.synchronize { @registry[namespace] }
          database || raise(MissingDatabaseError, namespace)
        end

        # Opens a database with no project behind it, e.g. the management UI in production. A new
        # Sequel::Database on every call, not registered: the caller owns it and must disconnect it.
        # The options win over the url, as in Sequel.connect; a nil url connects by the options alone.
        def open(url, options = {}, max_connections:, logger: nil)
          Boto::Database::SqliteUrl.prepare(url) if url
          Sequel.connect(*[url].compact, **options, max_connections: max_connections, test: true, logger: logger)
        rescue StandardError => error
          # cause: nil keeps the driver error, which may print the URL, out of the boot report.
          raise Boto::Database::ConnectionError, "database: could not connect (#{error.class})", cause: nil
        end
      end
    end
  end
end
