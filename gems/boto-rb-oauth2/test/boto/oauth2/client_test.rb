# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class ClientTest < Minitest::Test
      SECRET_TOKEN = "token-that-must-not-leak"
      Tokens = TokenRequest::Tokens

      # Counts the requests like the token endpoint would, and can cede the fiber while it answers.
      class FakeTokenRequest
        attr_reader :calls

        def initialize(lifetime: 100, delay: 0, failures: 0)
          @lifetime = lifetime
          @delay = delay
          @failures = failures
          @calls = 0
          @clock = nil
        end

        attr_writer :clock

        def client_credentials(scopes:)
          @calls += 1
          sleep @delay if @delay.positive?
          raise TokenError, "provider refused the token request" if @calls <= @failures

          Tokens.new(access_token: "#{SECRET_TOKEN}-#{@calls}", token_type: "Bearer", refresh_token: nil, id_token: nil,
                     scope: scopes.join(" "), expires_at: @clock.now + @lifetime)
        end
      end

      class FakeClock
        attr_accessor :now

        def initialize(now) = @now = now
      end

      def setup
        @clock = FakeClock.new(Time.at(1_000_000))
        @requests = FakeTokenRequest.new
        @requests.clock = @clock
      end

      def build(**) = Client.new(token_request: @requests, clock: @clock, **)

      def test_second_call_is_served_from_the_cache
        client = build

        first = client.token
        second = client.token

        assert_equal first, second
        assert_equal 1, @requests.calls
      end

      def test_renews_the_token_before_it_expires
        client = build(refresh_before: 60)
        first = client.token

        @clock.now += 39
        assert_equal first, client.token

        @clock.now += 2
        refute_equal first, client.token
        assert_equal 2, @requests.calls
      end

      def test_a_token_without_expiry_is_requested_again_each_time
        requests = Object.new
        requests.define_singleton_method(:client_credentials) do |**|
          Tokens.new(access_token: "always-new", token_type: "Bearer", refresh_token: nil, id_token: nil,
                     scope: nil, expires_at: nil)
        end

        client = Client.new(token_request: requests, clock: @clock)

        assert_equal "always-new", client.token
        assert_equal "always-new", client.token
      end

      def test_concurrent_fibers_share_one_request
        requests = FakeTokenRequest.new(delay: 0.01)
        requests.clock = @clock
        client = Client.new(token_request: requests, clock: @clock)

        tokens = Sync do
          Array.new(10) { Async { client.token } }.map(&:wait)
        end

        assert_equal 1, requests.calls
        assert_equal 1, tokens.uniq.size
      end

      def test_error_reaches_every_waiting_fiber_and_the_next_call_retries
        requests = FakeTokenRequest.new(delay: 0.01, failures: 1)
        requests.clock = @clock
        client = Client.new(token_request: requests, clock: @clock)

        Sync do
          tasks = Array.new(3) { Async { client.token } }
          tasks.each { |task| assert_raises(TokenError) { task.wait } }
        end
        assert_equal 1, requests.calls

        assert_match SECRET_TOKEN, client.token
        assert_equal 2, requests.calls
      end

      def test_inspect_hides_the_token
        client = build(scopes: ["estoque:read"])
        client.token

        refute_includes client.inspect, SECRET_TOKEN
        assert_includes client.inspect, "estoque:read"
      end
    end
  end
end
