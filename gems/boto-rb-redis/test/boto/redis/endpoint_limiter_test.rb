# frozen_string_literal: true

require "test_helper"
require "securerandom"

class Boto::Redis::EndpointLimiterTest < Minitest::Test
  PERIOD = 60
  # 1_000 falls in window 16 (960..1020), so the window ends 20 seconds later.
  START = 1_000.0
  WINDOW_RESET = 20
  EMAIL = "alice@example.com"

  def setup
    @url = redis_url_or_skip
    @prefix = "boto:test:#{SecureRandom.hex(4)}"
    @store = Boto::Redis::RateLimitStore.new(url: @url, prefix: @prefix, clock: -> { START })
    @redis = ::RedisClient.new(url: @url)
  end

  def teardown
    delete_test_keys if @url
    @store&.close
    @redis&.close
  end

  def test_counts_and_blocks_with_retry_after
    limiter = build_limiter(limit: 2, scope: "login")

    limiter.check!(EMAIL)
    limiter.check!(EMAIL)
    error = assert_raises(Boto::Error::TooManyRequests) { limiter.check!(EMAIL) }

    assert_equal WINDOW_RESET, error.retry_after
  end

  def test_scopes_do_not_share_counts
    login = build_limiter(limit: 1, scope: "login")
    signup = build_limiter(limit: 1, scope: "signup")

    login.check!(EMAIL)
    assert_nil signup.check!(EMAIL)
    assert_raises(Boto::Error::TooManyRequests) { login.check!(EMAIL) }
  end

  def test_stored_key_is_a_digest_not_the_raw_key
    build_limiter(limit: 5, scope: "login").check!(EMAIL)

    keys = stored_keys
    assert_equal 1, keys.size
    refute_includes keys.first, EMAIL
    assert_includes keys.first, Boto::Security::Secrets.digest(EMAIL).unpack1("H*")
  end

  private

  def build_limiter(limit:, scope:)
    Boto::Plugins::RateLimit::EndpointLimiter.new(store: @store, limit: limit, period: PERIOD, scope: scope)
  end

  def stored_keys
    @redis.call("KEYS", "#{@prefix}:*")
  end

  def delete_test_keys
    keys = stored_keys
    @redis.call("DEL", *keys) unless keys.empty?
  end
end
