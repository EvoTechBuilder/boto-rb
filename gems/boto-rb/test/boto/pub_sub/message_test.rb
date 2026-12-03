# frozen_string_literal: true

require "test_helper"

module Boto
  module PubSub
    class MessageTest < Minitest::Test
      def test_message_is_a_data_with_four_fields
        message = Message.new(channel: "orders", event: :created, data: { "id" => 1 }, id: 7)

        assert_kind_of Data, message
        assert_equal %i[channel event data id], Message.members
        assert_equal "orders", message.channel
        assert_equal :created, message.event
        assert_equal({ "id" => 1 }, message.data)
        assert_equal 7, message.id
      end

      def test_id_can_be_nil
        assert_nil Message.new(channel: "orders", event: :created, data: nil, id: nil).id
      end
    end
  end
end
