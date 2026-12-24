# frozen_string_literal: true

require "test_helper"
require "stringio"

module Boto
  module Jobs
    class Monitor
      class ActionsTest < Minitest::Test
        # Runs every item as a done one, and records what it was given.
        class FakeActions
          attr_reader :received

          def initialize
            @received = []
          end

          def call(items)
            @received << items
            items.map { |item| { "id" => item["id"], "status" => "done" } }
          end
        end

        def test_takes_actions_only_with_panel_actions_and_a_runner
          assert takes(panel_actions: true, takes_actions: true)
          refute takes(panel_actions: false, takes_actions: true)
          refute takes(panel_actions: true, takes_actions: false)
        end

        def test_a_manual_run_never_takes_actions
          monitor = monitor(panel_actions: true)
          monitor.activate

          refute monitor.drain[:takes_actions]
        end

        def test_stop_taking_actions_refuses_what_comes_after
          monitor = monitor(panel_actions: true)
          monitor.activate(takes_actions: true)
          monitor.stop_taking_actions
          monitor.perform([{ "id" => 1 }])

          assert_empty monitor.drain[:action_results]
        end

        def test_perform_hands_the_items_and_keeps_the_results_for_one_drain
          actions = FakeActions.new
          monitor = monitor(panel_actions: true, actions:)
          monitor.activate(takes_actions: true)
          monitor.perform([{ "id" => 1 }])

          assert_equal [{ "id" => 1, "status" => "done" }], monitor.drain[:action_results]
          assert_empty monitor.drain[:action_results]
          assert_equal 1, actions.received.size
        end

        def test_results_go_out_fifty_per_drain
          monitor = monitor(panel_actions: true)
          monitor.activate(takes_actions: true)
          monitor.perform(Array.new(60) { { "id" => it + 1 } })

          assert_equal 50, monitor.drain[:action_results].size
          assert_equal 10, monitor.drain[:action_results].size
        end

        def test_pending_until_the_results_are_drained
          monitor = monitor(panel_actions: true)
          monitor.activate(takes_actions: true)
          monitor.perform([{ "id" => 1 }])

          assert_predicate monitor, :pending?
          monitor.drain

          refute_predicate monitor, :pending?
        end

        private

        def takes(panel_actions:, takes_actions:)
          monitor = monitor(panel_actions:)
          monitor.activate(takes_actions:)
          monitor.drain[:takes_actions]
        end

        def monitor(panel_actions:, actions: FakeActions.new)
          Boto::Jobs::Monitor.new(panel_actions:, actions:, output: StringIO.new)
        end
      end
    end
  end
end
