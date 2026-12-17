# frozen_string_literal: true

module Boto
  module Database
    # Databases of the running projects, keyed by namespace. The :database plugin fills it at start and
    # empties it at stop, so it only changes at boot and shutdown; the lock covers the hand-off between threads.
    class Connections
      DEFAULT_CHECKOUT_TIMEOUT = Boto::Orm::DEFAULT_CHECKOUT_TIMEOUT
      PROBE_SQL = "SELECT 1"

      @registry = {}
      @lock = Mutex.new

      class << self
        def register(namespace, pool)
          @lock.synchronize { @registry[namespace] = pool }
        end

        def unregister(namespace)
          @lock.synchronize { @registry.delete(namespace) }
        end

        def registered?(namespace)
          @lock.synchronize { @registry.key?(namespace) }
        end

        def for(namespace)
          pool = @lock.synchronize { @registry[namespace] }
          pool || raise(MissingDatabaseError, namespace)
        end

        # Opens a pool with no project behind it, e.g. the management UI in production. A new Boto::Orm::Pool
        # on every call, not registered: the caller owns it and must disconnect it.
        # time_zone is the write zone (nil: UTC).
        def open(url, options = {}, size:, time_zone: nil)
          target = OrmUrl.build(url, options)
          SqliteUrl.prepare(target)
          pool = Boto::Orm.connect(target, size: size, checkout_timeout: checkout_timeout(options),
                                           time_zone: time_zone,
                                           prepared_statements: options.fetch(:prepared_statements, true))
          probe(pool)
        rescue StandardError => e
          pool&.disconnect
          # cause: nil keeps the driver error, which may print the URL, out of the boot report.
          raise Boto::Database::ConnectionError, "database: could not connect (#{e.class})", cause: nil
        end

        private

        def checkout_timeout(options) = options.fetch(:pool_timeout, DEFAULT_CHECKOUT_TIMEOUT)

        # The Orm connects on first use; the probe makes a bad url fail at boot, not on the first request.
        def probe(pool)
          pool.select(PROBE_SQL)
          pool
        end
      end
    end
  end
end
