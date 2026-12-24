# frozen_string_literal: true

module Boto
  module Jobs
    # The database's own clock, in seconds since 1970. The queue's times come from here, so the app's clock and the
    # write zone of the connection do not move them.
    class DatabaseClock
      SQL = {
        postgres: "CAST(floor(extract(epoch FROM clock_timestamp())) AS bigint)",
        sqlite: "CAST(strftime('%s', 'now') AS INTEGER)"
      }.freeze

      def initialize(pool)
        @pool = pool
      end

      # A SQL expression, to write the current time inside a statement.
      def sql = SQL.fetch(@pool.dialect.name)

      def now = @pool.select_column("SELECT #{sql}").first
    end
  end
end
