# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    module Monitor
      class MemoryStore
        class NPlusOneTableTest < Minitest::Test
          def test_a_fingerprint_adds_its_count_keeps_the_biggest_max_repeats_and_the_first_at
            table = NPlusOneTable.new
            table.add("pedidos", [entry(count: 1, max_repeats: 5, first_at: "2026-12-03T11:00:00Z")])
            table.add("pedidos", [entry(count: 2, max_repeats: 9, first_at: "2026-12-03T11:30:00Z")])

            group = table.get("pedidos").first
            assert_equal [3, 9, "2026-12-03T11:00:00Z"], group.values_at("count", "max_repeats", "first_at")
          end

          private

          def entry(count:, max_repeats:, first_at:)
            { "fingerprint" => "sql-1", "count" => count, "max_repeats" => max_repeats, "first_at" => first_at,
              "last_at" => first_at }
          end
        end
      end
    end
  end
end
