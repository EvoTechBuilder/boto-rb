# frozen_string_literal: true

module Boto
  module Jobs
    # The settings of the :jobs plugin, checked when it is configured: a bad one fails the boot, not a job run.
    class Options
      DEFAULT_QUEUES = { default: 5 }.freeze
      DEFAULT_PROCESSES = 1
      MIN_QUEUE_SIZE = 1
      MIN_PROCESSES = 0

      attr_reader :queues, :processes

      def initialize(queues:, processes:, schedule:, panel_actions:, development:)
        @queues = checked_queues(queues)
        @processes = checked_integer(:processes, processes, MIN_PROCESSES)
        @schedule = checked_boolean(:schedule, schedule)
        @panel_actions = panel_actions.nil? ? development : checked_boolean(:panel_actions, panel_actions)
        freeze
      end

      def schedule? = @schedule

      def panel_actions? = @panel_actions

      private

      def checked_queues(value)
        valid = value.is_a?(Hash) && !value.empty? &&
                value.all? { |name, size| name.is_a?(Symbol) && whole?(size, MIN_QUEUE_SIZE) }
        raise ArgumentError, "jobs: queues must be a non-empty Hash of Symbol => Integer >= 1" unless valid

        value.dup.freeze
      end

      def checked_integer(name, value, minimum)
        raise ArgumentError, "jobs: #{name} must be an Integer >= #{minimum}" unless whole?(value, minimum)

        value
      end

      def checked_boolean(name, value)
        raise ArgumentError, "jobs: #{name} must be true or false" unless [true, false].include?(value)

        value
      end

      def whole?(value, minimum) = value.is_a?(Integer) && value >= minimum
    end
  end
end
