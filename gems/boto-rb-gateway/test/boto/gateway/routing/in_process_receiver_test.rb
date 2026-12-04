# frozen_string_literal: true

require "test_helper"
require_relative "../../../support/batch_fixture"

module Boto
  module Gateway
    class InProcessReceiverTest < Minitest::Test
      def setup
        @store = Boto::ManagementUi::Monitor::MemoryStore.new
        @receiver = Routing::InProcessReceiver.new(store: @store)
      end

      def test_a_valid_batch_reaches_the_store
        @receiver.ingest(Boto::ManagementUi::Monitor::BatchFixture.batch, received_at: Time.now)

        assert_equal ["pedidos"], @store.services
      end

      def test_an_invalid_batch_is_refused_before_the_store
        batch = Boto::ManagementUi::Monitor::BatchFixture.batch("service" => "Pedidos!")

        assert_raises(Boto::ManagementUi::Monitor::BatchSchema::Invalid) { @receiver.ingest(batch, received_at: Time.now) }
        assert_empty @store.services
      end
    end
  end
end
