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
  OUTAGE_DELAY = 0.3
  LONG_DELAY = 10
  POLL_STEP = 0.05
  WAIT_SECONDS = 3
  STOP_SECONDS = 1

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

  # The boot starts the plugins before the server opens its reactor (boto deploy, and each worker of a pool).
  def test_start_outside_a_reactor_then_subscribe_inside_one
    url = redis_url_or_skip
    store = Store.new(url: -> { url }, solution: unique_solution).start

    assert_predicate store, :available?
    Sync { assert_delivered(store) }
  ensure
    store&.stop
  end

  # The parent of a worker pool starts and stops the apps before the fork; each worker starts them again.
  def test_start_after_stop_opens_the_store_again
    url = redis_url_or_skip
    store = Store.new(url: url, solution: unique_solution)
    store.start.stop
    store.start

    assert_predicate store, :available?
    Sync { assert_delivered(store) }
  ensure
    store&.stop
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

  # boto check and boto openapi build the app without REDIS_URL: a lambda is read on start, not on new.
  def test_lambda_url_is_read_on_start
    reads = 0
    store = Store.new(url: lambda {
      reads += 1
      CLOSED_PORT_URL
    }, solution: unique_solution)
    assert_equal 0, reads

    assert_raises(PubSub::Unavailable) { Sync { store.start } }
    assert_equal 1, reads
  end

  def test_lambda_url_that_is_not_a_string_raises_on_start
    store = Store.new(url: -> {}, solution: unique_solution)

    assert_raises(ArgumentError) { Sync { store.start } }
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
    solution = unique_solution
    store = Store.new(url: url, solution: solution)

    Sync do
      store.start
      subscription = store.subscribe(["orders"], queue_size: 10)
      store.publish("orders", PubSub.encode(:x, {}, nil))
      subscription.pop(timeout: 1)
      assert_operator store_connections(probe, solution), :>, 0

      store.stop
      store.stop

      assert_equal :shutdown, subscription.close_reason
      assert_equal 0, store_connections_after_settling(probe, solution)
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

  def test_connection_loss_closes_subscriptions_and_comes_back
    url = redis_url_or_skip
    store = Store.new(url: url, solution: unique_solution, backoff: Store::Backoff.new(initial: OUTAGE_DELAY))
    probe = ::RedisClient.new(url: url)

    in_reactor(store) do
      subscription = store.subscribe(["orders"], queue_size: 10)
      probe.call("CLIENT", "KILL", "TYPE", "pubsub")

      wait_for { subscription.closed? }
      assert_equal :pubsub, subscription.close_reason
      refute_predicate store, :available?
      assert_raises(PubSub::Unavailable) { store.subscribe(["orders"], queue_size: 1) }

      wait_for { store.available? }
      fresh = store.subscribe(["orders"], queue_size: 10)
      assert_equal 1, store.publish("orders", PubSub.encode(:back, {}, nil))
      assert_equal :back, fresh.pop(timeout: 1).event
    end
  end

  def test_stop_during_the_reconnect_wait_ends_at_once_and_leaves_no_connection
    url = redis_url_or_skip
    probe = ::RedisClient.new(url: url)
    solution = unique_solution
    store = Store.new(url: url, solution: solution, backoff: Store::Backoff.new(initial: LONG_DELAY))

    Sync do
      store.start
      store.subscribe(["orders"], queue_size: 10)
      probe.call("CLIENT", "KILL", "TYPE", "pubsub")
      wait_for { !store.available? }

      started = monotonic_now
      store.stop
      store.stop

      assert_operator monotonic_now - started, :<, STOP_SECONDS
      assert_equal 0, store_connections_after_settling(probe, solution)
    end
  end

  private

  def unique_solution = "test-#{SecureRandom.hex(4)}"

  # Polls with short sleeps; the reactor runs the reader fiber in between.
  def wait_for(seconds: WAIT_SECONDS)
    deadline = monotonic_now + seconds
    until yield
      flunk "condition not reached" if monotonic_now > deadline

      sleep(POLL_STEP)
    end
  end

  def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  # Stops the stores before the reactor ends: the reader fiber would keep Sync waiting otherwise.
  def assert_delivered(store)
    subscription = store.subscribe(["orders"], queue_size: 10)
    store.publish("orders", PubSub.encode(:created, { "id" => 1 }, "7"))

    assert_equal({ "id" => 1 }, subscription.pop(timeout: 1).data)
  end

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

  # Only the connections of this store's solution: other tests close theirs at their own pace.
  def store_connections(client, solution)
    name = format(Store::CLIENT_NAME_TEMPLATE, solution)
    client.call("CLIENT", "LIST").lines.count { it.include?(" name=#{name} ") }
  end

  # Redis closes the sockets a moment after the client does; the count is checked again until it settles.
  def store_connections_after_settling(client, solution)
    WAIT_ATTEMPTS.times do
      count = store_connections(client, solution)
      return count if count.zero?

      sleep(WAIT_STEP)
    end
    store_connections(client, solution)
  end

  def wait_until
    WAIT_ATTEMPTS.times do
      return if yield

      sleep(WAIT_STEP)
    end
    flunk "condition not reached"
  end
end
