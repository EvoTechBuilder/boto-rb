# frozen_string_literal: true

require "test_helper"

class Boto::Plugins::RateLimit::EndpointLimiterTest < Minitest::Test
  LIMIT = 2
  PERIOD = 60
  SCOPE = "Pedidos::Users::Login"

  # Records the keys it is asked to count, so tests can inspect what reaches the store.
  class RecordingStore
    attr_reader :keys

    def initialize(delegate)
      @delegate = delegate
      @keys = []
    end

    def increment(key, period)
      @keys << key
      @delegate.increment(key, period)
    end
  end

  def setup
    @now = 0.0
    @clock = -> { @now }
    @store = Boto::Plugins::RateLimit::MemoryStore.new(clock: @clock)
  end

  def test_allows_requests_up_to_the_limit_and_blocks_the_next_one
    limiter = build_limiter

    assert_nil limiter.check!("ana@example.com")
    assert_nil limiter.check!("ana@example.com")

    error = assert_raises(Boto::Error::TooManyRequests) { limiter.check!("ana@example.com") }
    assert_equal 429, error.status
    assert_equal PERIOD, error.retry_after
    assert_equal({ "retry-after" => PERIOD.to_s }, error.headers)
  end

  def test_retry_after_counts_the_seconds_left_in_the_window
    limiter = build_limiter
    2.times { limiter.check!("ana") }

    @now = 45.5
    error = assert_raises(Boto::Error::TooManyRequests) { limiter.check!("ana") }
    assert_equal 15, error.retry_after
  end

  def test_releases_the_key_when_the_window_changes
    limiter = build_limiter
    2.times { limiter.check!("ana") }

    @now = PERIOD.to_f
    assert_nil limiter.check!("ana")
  end

  def test_different_keys_do_not_share_a_count
    limiter = build_limiter
    2.times { limiter.check!("ana") }

    assert_nil limiter.check!("bia")
  end

  def test_same_key_in_different_scopes_does_not_share_a_count
    login = build_limiter(scope: "Pedidos::Users::Login")
    signup = build_limiter(scope: "Pedidos::Users::Signup")
    2.times { login.check!("ana") }

    assert_nil signup.check!("ana")
    assert_raises(Boto::Error::TooManyRequests) { login.check!("ana") }
  end

  def test_nil_key_is_counted_as_an_empty_string
    limiter = build_limiter

    assert_nil limiter.check!(nil)
    assert_nil limiter.check!("")
    assert_raises(Boto::Error::TooManyRequests) { limiter.check!("") }
  end

  def test_the_store_only_receives_a_hashed_key_with_the_scope_prefix
    store = RecordingStore.new(@store)
    build_limiter(store: store).check!("ana@example.com")

    key = store.keys.first
    assert key.start_with?("endpoint:#{SCOPE}:")
    refute_includes key, "ana@example.com"
    assert_match(/\Aendpoint:#{Regexp.escape(SCOPE)}:[0-9a-f]{64}\z/o, key)
  end

  def test_the_store_key_is_the_hex_digest_of_the_key
    store = RecordingStore.new(@store)
    build_limiter(store: store).check!("ana")

    expected = Boto::Security::Secrets.digest("ana").unpack1("H*")
    assert_equal "endpoint:#{SCOPE}:#{expected}", store.keys.first
  end

  def test_endpoint_limiter_of_the_plugin_uses_the_plugin_store
    store = RecordingStore.new(@store)
    plugin = Boto::Plugins::RateLimit.new(env_name: "production", limit: 5, period: PERIOD, store: store)

    plugin.endpoint_limiter(limit: LIMIT, period: PERIOD, scope: SCOPE).check!("ana")

    assert_equal 1, store.keys.size
  end

  def test_endpoint_limiter_of_the_plugin_is_an_endpoint_limiter
    plugin = Boto::Plugins::RateLimit.new(env_name: "production", limit: 5, period: PERIOD, clock: @clock)
    limiter = plugin.endpoint_limiter(limit: LIMIT, period: PERIOD, scope: SCOPE)

    assert_kind_of Boto::Plugins::RateLimit::EndpointLimiter, limiter
    assert_equal [LIMIT, PERIOD, SCOPE], [limiter.limit, limiter.period, limiter.scope]
  end

  def test_rejects_invalid_limit_period_and_scope
    plugin = Boto::Plugins::RateLimit.new(env_name: "production", limit: 5, period: PERIOD, clock: @clock)

    assert_raises(ArgumentError) { plugin.endpoint_limiter(limit: 0, period: PERIOD, scope: SCOPE) }
    assert_raises(ArgumentError) { plugin.endpoint_limiter(limit: "2", period: PERIOD, scope: SCOPE) }
    assert_raises(ArgumentError) { plugin.endpoint_limiter(limit: LIMIT, period: -1, scope: SCOPE) }
    assert_raises(ArgumentError) { plugin.endpoint_limiter(limit: LIMIT, period: PERIOD, scope: "") }
    assert_raises(ArgumentError) { plugin.endpoint_limiter(limit: LIMIT, period: PERIOD, scope: nil) }
    assert_raises(ArgumentError) { plugin.endpoint_limiter(limit: LIMIT, period: PERIOD, scope: :login) }
  end

  private

  def build_limiter(store: @store, scope: SCOPE)
    Boto::Plugins::RateLimit::EndpointLimiter.new(store: store, limit: LIMIT, period: PERIOD, scope: scope)
  end
end
