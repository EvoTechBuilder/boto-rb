# frozen_string_literal: true

module Boto
  module Telemetry
    module Metrics
      # Reads the size and the connections in use of the project's database pool, for the runtime figures of a batch.
      # It answers nil when the project has no registered database (no :database plugin, or boto-rb-data not loaded).
      # Sequel exposes the checked-out connections only on its threaded pool; the fiber pool answers in_use: nil.
      class DatabasePool
        def initialize(title)
          @title = title
        end

        def call
          database = registered_database
          return nil unless database

          pool = database.pool
          { size: pool.max_size, in_use: pool.respond_to?(:allocated) ? pool.allocated.size : nil }
        end

        private

        def registered_database
          return nil unless @title && defined?(Boto::Database::Connections) && Object.const_defined?(@title)

          namespace = Object.const_get(@title)
          Boto::Database::Connections.registered?(namespace) ? Boto::Database::Connections.for(namespace) : nil
        end
      end
    end
  end
end
