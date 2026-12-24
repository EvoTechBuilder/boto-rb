# frozen_string_literal: true

require "test_helper"

# Two projects of one solution: each namespace is bound to its own context, both holding a :pubsub plugin on one store.
module HelpersShop
  extend Boto::ProjectApp::Namespace

  class Charge < Boto::Operation
    def call = publish("orders", :paid, { "id" => input })
  end

  class Notice < Boto::Operation
    def call = publish("orders", :noted, {}, id: input)
  end

  class Feed < Boto::Endpoint
    def listen(*channels) = subscribe(*channels)
  end

  class Guard < Boto::Middleware
    def listen(*channels) = subscribe(*channels)
  end
end

module HelpersNotify
  extend Boto::ProjectApp::Namespace

  class Listener < Boto::Operation
    def call = subscribe("orders")
  end
end

class Boto::PubSub::HelpersTest < Minitest::Test
  # Stands for a store that is draining or whose connection is gone.
  class DownStore
    def publish(_channel, _payload) = raise(Boto::PubSub::Unavailable, "draining")
  end

  def setup
    @store = Boto::PubSub::MemoryStore.new
    bind(HelpersShop, "shop", plugins: [pub_sub(@store)])
    bind(HelpersNotify, "notify", plugins: [pub_sub(@store)])
  end

  def test_publish_reaches_a_subscription_of_another_project
    subscription = HelpersNotify::Listener.call.value

    assert_equal 1, HelpersShop::Charge.call(7).value

    message = subscription.pop(timeout: 0)
    assert_equal "orders", message.channel
    assert_equal :paid, message.event
    assert_equal({ "id" => 7 }, message.data)
  end

  def test_publish_without_pubsub_plugin_raises_not_configured
    bind(HelpersShop, "shop", plugins: [])

    error = assert_raises(Boto::PubSub::NotConfigured) { HelpersShop::Charge.call(1) }

    assert_includes error.message, "shop has no :pubsub plugin"
    assert_includes error.message, "plugin.use :pubsub in config/plugins.rb"
  end

  def test_subscribe_without_pubsub_plugin_raises_not_configured
    bind(HelpersNotify, "notify", plugins: [])

    assert_raises(Boto::PubSub::NotConfigured) { HelpersNotify::Listener.call }
  end

  def test_publish_inside_transaction_raises
    with_transaction(true) do
      assert_raises(Boto::PubSub::TransactionError) { HelpersShop::Charge.call(1) }
    end
  end

  def test_publish_inside_test_transaction_delivers
    subscription = HelpersNotify::Listener.call.value

    with_transaction(Boto::Concurrency::TEST_TRANSACTION) do
      assert_equal 1, HelpersShop::Charge.call(7).value
    end

    assert_equal :paid, subscription.pop(timeout: 0).event
  end

  def test_transaction_flag_is_restored_after_the_check
    with_transaction(true) { assert_raises(Boto::PubSub::TransactionError) { HelpersShop::Charge.call(1) } }

    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_invalid_id_raises_argument_error
    assert_raises(ArgumentError) { HelpersShop::Notice.call("bad\nid") }
    assert_raises(ArgumentError) { HelpersShop::Notice.call("x" * 257) }
  end

  def test_unavailable_store_raises_with_on_publish_error_raise
    bind(HelpersShop, "shop", plugins: [pub_sub(DownStore.new, on_publish_error: :raise)])

    assert_raises(Boto::PubSub::Unavailable) { HelpersShop::Charge.call(1) }
  end

  def test_unavailable_store_logs_and_counts_zero_with_on_publish_error_log
    log = StringIO.new
    bind(HelpersShop, "shop", plugins: [pub_sub(DownStore.new, on_publish_error: :log, error_output: log)])

    assert_equal 0, HelpersShop::Charge.call(1).value
    assert_equal "pubsub: publish to orders failed: pub/sub unavailable: draining\n", log.string
  end

  def test_subscribe_records_the_subscription_in_the_request_env
    env = {}

    subscription = HelpersShop::Feed.new(env).listen("orders", :users)

    assert_instance_of Boto::PubSub::Subscription, subscription
    assert_equal %w[orders users], subscription.channels
    assert_equal [subscription], env["boto.subscriptions"]
  end

  def test_subscribe_drops_the_closed_subscriptions_from_the_request_env
    env = {}
    feed = HelpersShop::Feed.new(env)
    feed.listen("orders").close

    current = feed.listen("users")

    assert_equal [current], env["boto.subscriptions"]
  end

  def test_subscribe_in_middleware_returns_the_subscription_without_recording
    guard = HelpersShop::Guard.new(->(_env) { [200, {}, []] })

    assert_equal ["orders"], guard.listen("orders").channels
  end

  def test_subscribe_rejects_a_blank_or_non_string_channel
    feed = HelpersShop::Feed.new({})

    assert_raises(ArgumentError) { feed.listen("") }
    assert_raises(ArgumentError) { feed.listen(1) }
  end

  private

  def bind(namespace, name, plugins:)
    context = Boto::ProjectContext.new(name: name, env_name: "test", env: nil, plugins: plugins)
    namespace.bind_app(context)
  end

  def pub_sub(store, on_publish_error: :raise, error_output: StringIO.new)
    Boto::Plugins::PubSub.new(env_name: "test", store:, on_publish_error:, error_output:)
  end

  def with_transaction(flag)
    previous = Fiber[Boto::Concurrency::TRANSACTION_KEY]
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = flag
    yield
  ensure
    Fiber[Boto::Concurrency::TRANSACTION_KEY] = previous
  end
end
