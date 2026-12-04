# frozen_string_literal: true

require "boto/database"

module Boto
  module ManagementUi
    # Configuration of the management UI, read only from the environment. Production refuses to boot without the
    # token, the database and the users; the other environments keep the monitor in memory.
    class Setup
      PRODUCTION = "production"
      TOKEN_VARIABLE = "BOTO_MONITOR_TOKEN"
      DATABASE_VARIABLE = "DATABASE_URL"
      USERS_VARIABLE = "BOTO_MANAGEMENT_USERS"
      RETENTION_VARIABLE = "BOTO_MONITOR_RETENTION"
      PUBLIC_INGEST_VARIABLE = "BOTO_MONITOR_PUBLIC_INGEST"
      REQUIRED_VARIABLES = [TOKEN_VARIABLE, DATABASE_VARIABLE, USERS_VARIABLE].freeze
      MISSING_MESSAGE = "management-ui: production needs %<variable>s in the environment"
      USERS_MESSAGE = "management-ui: #{USERS_VARIABLE} must be name:hash pairs separated by commas"
      DUPLICATE_USER_MESSAGE = "management-ui: #{USERS_VARIABLE} has a user name more than once"
      RETENTION_MESSAGE = "management-ui: #{RETENTION_VARIABLE} must be two positive integers like \"7,3\", got %<value>s"
      PUBLIC_INGEST_ON = "1"
      PAIR_SEPARATOR = ","
      NAME_SEPARATOR = ":"
      RETENTION_PATTERN = /\A(\d+),(\d+)\z/
      RETENTION_KEYS = %i[metrics traces].freeze
      DEFAULT_RETENTION = { metrics: 7, traces: 3 }.freeze
      MAX_CONNECTIONS = 5
      NO_USERS = {}.freeze

      def initialize(env_name:, env: ENV, clock: Time)
        @env_name = env_name
        @env = env
        @clock = clock
      end

      def production? = @env_name == PRODUCTION

      def check!
        return unless production?

        REQUIRED_VARIABLES.each { required(_1) }
      end

      def token = value(TOKEN_VARIABLE)

      def public_ingest? = @env[PUBLIC_INGEST_VARIABLE] == PUBLIC_INGEST_ON

      def retention_days
        text = value(RETENTION_VARIABLE)
        return DEFAULT_RETENTION unless text

        days = retention_numbers(text)
        raise ArgumentError, format(RETENTION_MESSAGE, value: text.inspect) unless days&.all?(&:positive?)

        RETENTION_KEYS.zip(days).to_h.freeze
      end

      # Hash of user name => scrypt hash. Split at the first ":" so the hash may hold "$" and "=".
      def users
        text = value(USERS_VARIABLE)
        return NO_USERS unless text

        pairs = text.split(PAIR_SEPARATOR).map { parse_user(_1) }
        raise ArgumentError, DUPLICATE_USER_MESSAGE unless pairs.map(&:first).uniq.size == pairs.size

        pairs.to_h.freeze
      end

      def store
        return Boto::ManagementUi::Monitor::MemoryStore.new(clock: @clock) unless production?

        database = Boto::Database::Connections.open(required(DATABASE_VARIABLE), max_connections: MAX_CONNECTIONS)
        Boto::ManagementUi::Monitor::Schema.apply(database)
        Boto::ManagementUi::Monitor::SqlStore.new(database:, clock: @clock)
      end

      private

      # Nil when unset or empty, so an empty variable counts as missing.
      def value(name)
        text = @env[name]
        text unless text.to_s.empty?
      end

      def required(name)
        value(name) || raise(ArgumentError, format(MISSING_MESSAGE, variable: name))
      end

      def retention_numbers(text)
        match = RETENTION_PATTERN.match(text)
        match&.captures&.map(&:to_i)
      end

      # The message names the pair's problem but never echoes it: the pair holds the hash.
      def parse_user(pair)
        name, hash = pair.split(NAME_SEPARATOR, 2)
        raise ArgumentError, USERS_MESSAGE if name.to_s.empty? || hash.to_s.empty?

        [name, hash]
      end
    end
  end
end
