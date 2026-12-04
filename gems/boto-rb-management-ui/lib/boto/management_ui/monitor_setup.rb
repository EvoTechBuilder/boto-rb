# frozen_string_literal: true

module Boto
  module ManagementUi
    # What the monitor needs from the environment. Production refuses to boot without the :auth that guards the
    # panel, the token that checks the batches and the :database that keeps them; the other environments use memory.
    class MonitorSetup
      PRODUCTION = "production"
      TOKEN_VARIABLE = "BOTO_MONITOR_TOKEN"
      AUTH_PLUGIN = :auth
      DATABASE_PLUGIN = :database
      RETENTION_KEYS = %i[metrics traces].freeze
      DEFAULT_RETENTION = { metrics: 7, traces: 3 }.freeze
      AUTH_MESSAGE = "gateway: production needs the :auth plugin in config/plugins.rb to protect the /_boto panel"
      TOKEN_MESSAGE = "gateway: production needs #{TOKEN_VARIABLE} in the env of the gateway project"
      DATABASE_MESSAGE = "gateway: production keeps the monitor in the project database; create config/database.yml"
      RETENTION_MESSAGE = "gateway: retention must be { metrics: days, traces: days } of positive Integers, got %<value>s"

      def initialize(env_name:, env:)
        @env_name = env_name
        @env = env
      end

      def production? = @env_name == PRODUCTION

      # Production refuses to boot without the three pieces; the plugin names are the ones the project declares.
      def check!(plugin_names)
        return unless production?

        raise ArgumentError, AUTH_MESSAGE unless plugin_names.include?(AUTH_PLUGIN)
        raise ArgumentError, TOKEN_MESSAGE unless token
        raise ArgumentError, DATABASE_MESSAGE unless plugin_names.include?(DATABASE_PLUGIN)
      end

      # Nil when unset or empty. Development may run without it: the ingest then accepts batches from its own process.
      def token
        value = @env&.[](TOKEN_VARIABLE)
        value unless value.to_s.empty?
      end

      def store(namespace:, clock: Time)
        return Boto::ManagementUi::Monitor::MemoryStore.new(clock:) unless production?

        database = Boto::Database::Connections.for(namespace)
        Boto::ManagementUi::Monitor::Schema.apply(database)
        Boto::ManagementUi::Monitor::SqlStore.new(database:, clock:)
      end

      # Days kept per kind. Missing kinds take their default; anything else is refused at boot.
      def retention_days(value)
        return DEFAULT_RETENTION if value.nil?
        raise ArgumentError, format(RETENTION_MESSAGE, value: value.inspect) unless valid_retention?(value)

        DEFAULT_RETENTION.merge(value).freeze
      end

      private

      def valid_retention?(value)
        value.is_a?(Hash) && value.keys.all? { RETENTION_KEYS.include?(_1) } &&
          value.values.all? { _1.is_a?(Integer) && _1.positive? }
      end
    end
  end
end
