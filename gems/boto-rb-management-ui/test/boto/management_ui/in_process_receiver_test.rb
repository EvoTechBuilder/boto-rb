# frozen_string_literal: true

require "test_helper"
require_relative "monitor/batch_fixture"

module Boto
  module ManagementUi
    # The development receiver: it returns the reply the ingest would send, a Hash with the requests or nil.
    class InProcessReceiverTest < Minitest::Test
      NOW = Time.utc(2026, 12, 1, 14, 0, 10)

      def setup
        @store = Monitor::MemoryStore.new(clock: Struct.new(:now).new(NOW))
        @receiver = InProcessReceiver.new(store: @store)
      end

      def test_returns_the_requests_of_a_batch_that_takes_them
        @store.request_job_action("pedidos", 42, "delete", "development", now: NOW)
        reply = @receiver.ingest(batch(takes_actions: true), received_at: NOW)

        assert_equal({ "actions" => [{ "id" => 1, "job_id" => 42, "action" => "delete", "user" => "development" }] },
                     reply)
      end

      def test_returns_nil_without_requests
        assert_nil @receiver.ingest(batch(takes_actions: true), received_at: NOW)
      end

      def test_stores_the_batch_even_without_a_reply
        @receiver.ingest(batch(takes_actions: false), received_at: NOW)

        assert_equal ["pedidos"], @store.services
      end

      private

      def batch(takes_actions:)
        Monitor::BatchFixture.batch("jobs" => Monitor::BatchFixture.jobs("takes_actions" => takes_actions))
      end
    end
  end
end
