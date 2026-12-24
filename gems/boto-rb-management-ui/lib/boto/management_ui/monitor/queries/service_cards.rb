# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      class Queries
        # The service list of the panel: one card per service with its points, its spark, its live instances and
        # its current CPU and memory. A service with browser pages in the period is a spa.
        class ServiceCards
          SECONDS_PER_MINUTE = 60

          def initialize(store:, clock:, live:)
            @store = store
            @clock = clock
            @live = live
          end

          def names
            @store.services.sort
          end

          def total(period)
            Points.total(names.flat_map { |name| route_rows(name, period) })
          end

          def cards(period)
            names.map { |name| card(name, period) }
          end

          private

          def card(name, period)
            rows = route_rows(name, period)
            live = @live.of(name)
            current = RuntimeView.totals(RuntimeView.current(@live.runtime(name, live), current_minute))
            Points.summary(Points.total(rows), period.seconds).merge(
              "name" => name, "kind" => kind_of(name, period), "jobs" => @store.jobs?(name), "health" => nil,
              "instances" => live.size,
              "spark" => Points.spark(rows, @clock.now).map { |count| count / SECONDS_PER_MINUTE.to_f },
              "cpu" => current["cores"], "cpu_limit" => current["cpu_limit"],
              "memory" => current["memory"], "memory_limit" => current["memory_limit"]
            )
          end

          # The gateway does not know the template of a service, so the browser pages tell a spa from a service.
          def kind_of(name, period)
            browser_series(name, period, "page").empty? ? "service" : "spa"
          end

          def route_rows(service, period)
            browser_series(service, period, "routes")
          end

          def browser_series(service, period, kind)
            from, to = period.window(@clock.now)
            @store.series(service: service, from: from, to: to).select { |row| row["kind"] == kind }
          end

          def current_minute
            Period.minute_floor(@clock.now)
          end
        end
      end
    end
  end
end
