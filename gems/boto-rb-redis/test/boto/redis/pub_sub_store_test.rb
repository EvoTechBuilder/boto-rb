# frozen_string_literal: true

require "test_helper"
require "async"
require "securerandom"

class Boto::Redis::PubSubStoreTest < Minitest::Test
  PubSub = Boto::PubSub
  Store = Boto::Redis::PubSubStore
  WAIT_ATTEMPTS = 100
  WAIT_STEP = 0.01
  CLOSED_PORT_URL = "redis://127.0.0.1:1/0"

  def test_publish_reaches_the_subscription_and_counts_it
    url = redis_url_or_skip
    store = Store.new(url: url, solution: unique_solution)

    in_reactor(store) do
      subscription = store.subscribe(["orders"], queue_size: 10)

      assert_equal 1, store.publish("orders", PubSub.encode(:created, { "id" => 1 }, "7"))

      message = subscription.pop(timeout: 1)
      assert_equal "orders", message.channel
      assert_equal :created, message.event
      assert_equal({ "id" => 1 }, message.data)
      assert_equal "7", message.id
    end
  end

  def test_two_subscribers_share_the_channel_and_the_last_close_unsubscribes
    url = redis_url_or_skip
    solution = unique_solution
    store = Store.new(url: url, solution: solution)
    probe = ::RedisClient.new(url: url)
    wire = "boto:pubsub:#{solution}:orders"

    in_reactor(store) do
      first = store.subscribe(["orders"], queue_size: 10)
      second = store.subscribe(["orders"], queue_size: 10)
      assert_equal 1, subscribers_of(probe, wire)

      # PUBLISH counts connections, and this process has one subscription connection for the channel.
      assert_equal 1, store.publish("orders", PubSub.encode(:a, {}, nil))
      assert_equal :a, first.pop(timeout: 1).event
      assert_equal :a, second.pop(timeout: 1).event

      first.close
      assert_equal 1, store.publish("orders", PubSub.encode(:b, {}, nil))
      assert_equal :b, second.pop(timeout: 1).event

      second.close
      wait_until { subscribers_of(probe, wire).zero? }
    end
  end

  def test_different_solutions_do_not_see_each_other
    url = redis_url_or_skip
    first = Store.new(url: url, solution: unique_solution)
    second = Store.new(url: url, solution: unique_solution)

    in_reactor(first, second) do
      subscription = first.subscribe(["orders"], queue_size: 10)

      assert_equal 0, second.publish("orders", PubSub.encode(:x, {}, nil))
      assert_nil subscription.pop(timeout: 0.05)
    end
  end

  def test_start_with_redis_down_raises_without_the_url
    store = Store.new(url: CLOSED_PORT_URL, solution: unique_solution)

    error = assert_raises(PubSub::Unavailable) { Sync { store.start } }

    refute_includes error.message, CLOSED_PORT_URL
  end

  def test_publish_with_redis_down_raises_without_the_url
    store = Store.new(url: CLOSED_PORT_URL, solution: unique_solution)

    error = assert_raises(PubSub::Unavailable) { Sync { store.publish("orders", "{}") } }

    refute_includes error.message, CLOSED_PORT_URL
  end

  def test_subscribe_without_a_started_store_is_unavailable
    store = Store.new(url: CLOSED_PORT_URL, solution: unique_solution)

    error = assert_raises(PubSub::Unavailable) { Sync { store.subscribe(["orders"], queue_size: 1) } }

    refute_includes error.message, CLOSED_PORT_URL
  end

  def test_stop_closes_subscriptions_with_shutdown_and_leaves_no_connection
    url = redis_url_or_skip
    probe = ::RedisClient.new(url: url)
    baseline = client_count(probe)
    store = Store.new(url: url, solution: unique_solution)

    Sync do
      store.start
      subscription = store.subscribe(["orders"], queue_size: 10)
      store.publish("orders", PubSub.encode(:x, {}, nil))
      subscription.pop(timeout: 1)

      store.stop
      store.stop

      assert_equal :shutdown, subscription.close_reason
      assert_equal baseline, client_count_after_settling(probe, baseline)
    end
  end

  def test_drain_refuses_new_subscriptions
    url = redis_url_or_skip
    store = Store.new(url: url, solution: unique_solution)

    in_reactor(store) do
      store.drain

      refute_predicate store, :available?
      assert_raises(PubSub::Unavailable) { store.subscribe(["orders"], queue_size: 1) }
    end
  end

  def test_publish_from_a_child_process_reaches_the_parent
    skip "fork is not available" unless Process.respond_to?(:fork)
    url = redis_url_or_skip
    solution = unique_solution
    ready_read, ready_write = IO.pipe
    pid = fork do
      ready_write.close
      ready_read.read # EOF means the parent is subscribed
      Store.new(url: url, solution: solution).publish("jobs", PubSub.encode(:done, { "from" => "child" }, nil))
      exit!(0)
    end
    ready_read.close

    begin
      store = Store.new(url: url, solution: solution)
      in_reactor(store) do
        subscription = store.subscribe(["jobs"], queue_size: 10)
        ready_write.close

        message = subscription.pop(timeout: 5)
        assert_equal :done, message.event
        assert_equal({ "from" => "child" }, message.data)
      end
    ensure
      ready_write.close unless ready_write.closed?
      Process.wait(pid)
    end
  end

  private

  def unique_solution = "test-#{SecureRandom.hex(4)}"

  # Stops the stores before the reactor ends: the reader fiber would keep Sync waiting otherwise.
  def in_reactor(*stores)
    Sync do
      stores.each(&:start)
      yield
    ensure
      stores.each(&:stop)
    end
  end

  def subscribers_of(client, wire)
    client.call("PUBSUB", "NUMSUB", wire).last
  end

  def client_count(client)
    client.call("CLIENT", "LIST").lines.size
  end

  # Redis closes the sockets a moment after the client does; the count is checked again until it settles.
  def client_count_after_settling(client, expected)
    WAIT_ATTEMPTS.times do
      count = client_count(client)
      return count if count == expected

      sleep(WAIT_STEP)
    end
    client_count(client)
  end

  def wait_until
    WAIT_ATTEMPTS.times do
      return if yield

      sleep(WAIT_STEP)
    end
    flunk "condition not reached"
  end
end
