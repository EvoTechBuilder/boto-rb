# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class Queries
        class LiveInstancesTest < Minitest::Test
          NOW = Time.utc(2026, 12, 3, 12, 0, 0)
          STALE_AFTER = 120

          class FakeStore
            attr_reader :window

            def initialize(runtime_rows)
              @runtime_rows = runtime_rows
            end

            def runtime_series(service:, from:, to:)
              @window = [from, to]
              @runtime_rows
            end
          end

          def test_only_keeps_the_instances_seen_within_stale_after
            live = LiveInstances.new(store: FakeStore.new([]), clock: clock, stale_after: STALE_AFTER)
            fresh = { "instance" => "a", "last_seen" => NOW - 60 }
            stale = { "instance" => "b", "last_seen" => NOW - 300 }

            assert_equal [fresh], live.only([fresh, stale])
          end

          def test_runtime_covers_the_minutes_around_now_and_only_the_live_instances
            store = FakeStore.new([{ "instance" => "a" }, { "instance" => "b" }])
            live = LiveInstances.new(store: store, clock: clock, stale_after: STALE_AFTER)
            minute = Period.minute_floor(NOW)

            assert_equal [{ "instance" => "a" }], live.runtime("pedidos", [{ "instance" => "a" }])
            assert_equal [Time.at(minute - 120).utc, Time.at(minute + 60).utc], store.window
          end

          private

          def clock
            Struct.new(:now).new(NOW)
          end
        end
      end
    end
  end
end
