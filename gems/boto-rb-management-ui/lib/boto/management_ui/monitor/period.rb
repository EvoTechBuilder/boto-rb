# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # A period of the panel: how far back the queries look, and how wide each point of a chart is.
      class Period
        SECONDS = { "15m" => 900, "1h" => 3_600, "24h" => 86_400, "7d" => 604_800 }.freeze
        STEPS = [60, 300, 3_600].freeze
        MAX_POINTS = 300
        SECONDS_PER_MINUTE = 60

        attr_reader :name, :seconds

        def self.valid?(name)
          SECONDS.key?(name)
        end

        def self.parse(name)
          raise ArgumentError, "period must be one of #{SECONDS.keys.join(", ")}" unless valid?(name)

          new(name, SECONDS.fetch(name))
        end

        def self.minute_floor(time)
          seconds = time.to_i
          seconds - (seconds % SECONDS_PER_MINUTE)
        end

        def initialize(name, seconds)
          @name = name
          @seconds = seconds
        end

        # Seconds per chart point: the smallest step that keeps a chart within MAX_POINTS points.
        def step
          STEPS.find { |candidate| seconds / candidate <= MAX_POINTS }
        end

        # [from, to) as Times, where `to` is the end of the current minute.
        def window(now)
          to = self.class.minute_floor(now) + SECONDS_PER_MINUTE
          [Time.at(to - seconds).utc, Time.at(to).utc]
        end
      end
    end
  end
end
