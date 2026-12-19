# frozen_string_literal: true

require "test_helper"

module Boto
  module ManagementUi
    class LoginThrottleTest < Minitest::Test
      CLIENT = { "REMOTE_ADDR" => "203.0.113.7" }.freeze
      OTHER = { "REMOTE_ADDR" => "203.0.113.8" }.freeze

      def setup
        @now = 120.0
        @throttle = LoginThrottle.new(limit: 3, period: 60, clock: -> { @now })
      end

      def test_a_client_is_refused_once_it_reaches_the_limit
        2.times { @throttle.failed(CLIENT) }
        assert_nil @throttle.retry_after(CLIENT)

        @throttle.failed(CLIENT)
        assert_equal 60, @throttle.retry_after(CLIENT)
        assert_nil @throttle.retry_after(OTHER)
      end

      def test_the_next_window_starts_from_zero
        3.times { @throttle.failed(CLIENT) }
        @now = 150.4
        assert_equal 30, @throttle.retry_after(CLIENT)

        @now = 180.0
        assert_nil @throttle.retry_after(CLIENT)
      end

      def test_the_forwarded_client_counts_behind_a_private_proxy
        3.times { |index| @throttle.failed(behind_proxy("198.51.100.#{index}")) }
        assert_nil @throttle.retry_after(behind_proxy("198.51.100.9"))

        3.times { @throttle.failed(behind_proxy("198.51.100.9")) }
        refute_nil @throttle.retry_after(behind_proxy("198.51.100.9"))
      end

      private

      def behind_proxy(client) = { "REMOTE_ADDR" => "10.0.0.2", "HTTP_X_FORWARDED_FOR" => client }
    end
  end
end
