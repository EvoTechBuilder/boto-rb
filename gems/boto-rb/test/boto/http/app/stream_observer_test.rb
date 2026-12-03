# frozen_string_literal: true

require "test_helper"
require "support/stream_app_fixtures"

class Boto::AppStreamObserverTest < Minitest::Test
  include StreamAppSupport::Helpers

  # Records every hook as [name, *args], the shape the assertions compare against.
  class RecordingObserver
    attr_reader :calls

    def initialize = @calls = []

    %i[opened rejected closed event_sent serialization_failed write_failed overflow].each do |hook|
      define_method(hook) { |*args, **kwargs| @calls << [hook, *args, *kwargs.values] }
    end

    def named(hook) = @calls.select { |name, *| name == hook }
  end

  def setup
    @error_output = StringIO.new
    @store = bind_store(Boto::PubSub::MemoryStore.new)
    @observer = RecordingObserver.new
  end

  # The subscription queue size comes from the project context, not from the App, so the overflow needs its own binding.
  def bind_queue_size(size)
    plugin = Boto::Plugins::PubSub.new(env_name: "test", store: @store, error_output: StringIO.new)
    context = Boto::ProjectContext.new(name: "shop", env_name: "test", env: nil, plugins: [plugin],
                                       streams: settings(queue_size: size))
    StreamAppShop.bind_app(context)
  end

  def test_opened_without_last_event_id_is_not_resumed
    app = build_app
    app.stream_observer = @observer

    app.call(env_for("/ticks"))[2].call(StreamAppSupport::FakeIO.new)

    assert_equal [[:opened, "/ticks", false]], @observer.named(:opened)
  end

  def test_opened_with_last_event_id_is_resumed
    app = build_app
    app.stream_observer = @observer

    app.call(env_for("/resume", "HTTP_LAST_EVENT_ID" => "7"))[2].call(StreamAppSupport::FakeIO.new)

    assert_equal [[:opened, "/resume", true]], @observer.named(:opened)
  end

  def test_observer_set_after_boot_is_read_on_each_stream
    app = build_app
    app.call(env_for("/ticks"))[2].call(StreamAppSupport::FakeIO.new)

    app.stream_observer = @observer
    app.call(env_for("/ticks"))[2].call(StreamAppSupport::FakeIO.new)

    assert_equal 1, @observer.named(:opened).size
    assert_same @observer, app.stream_observer
  end

  def test_full_connections_reject_once_with_max_connections
    app = build_app(streams: settings(max_connections: 1, max_per_client: 1))
    app.stream_observer = @observer
    app.call(env_for("/orders/1"))[2]

    app.call(env_for("/orders/1"))

    assert_equal [[:rejected, "/orders/:id", :max_connections]], @observer.named(:rejected)
  end

  def test_full_client_rejects_once_with_max_per_client
    app = build_app(streams: settings(max_connections: 5, max_per_client: 1))
    app.stream_observer = @observer
    app.call(env_for("/orders/1"))[2]

    app.call(env_for("/orders/1"))

    assert_equal [[:rejected, "/orders/:id", :max_per_client]], @observer.named(:rejected)
  end

  def test_draining_rejects_once_with_draining
    app = build_app
    app.stream_observer = @observer
    app.drain!

    app.call(env_for("/orders/1"))

    assert_equal [[:rejected, "/orders/:id", :draining]], @observer.named(:rejected)
  end

  def test_event_sent_once_per_event_and_closed_once_with_end
    app = build_app
    app.stream_observer = @observer

    app.call(env_for("/ticks"))[2].call(StreamAppSupport::FakeIO.new)

    assert_equal [[:event_sent, "/ticks"]], @observer.named(:event_sent)
    closed = @observer.named(:closed)
    assert_equal 1, closed.size
    assert_equal :end, closed.first[2]
    assert_kind_of Numeric, closed.first[3]
  end

  def test_overflow_reports_once_and_closes_with_overflow
    bind_queue_size(1)
    app = build_app
    app.stream_observer = @observer
    body = app.call(env_for("/orders/1"))[2]
    2.times { @store.publish("orders", Boto::PubSub.encode(:status, { state: "x" }, 1)) }

    body.call(StreamAppSupport::FakeIO.new)

    assert_equal [[:overflow, "/orders/:id"]], @observer.named(:overflow)
    assert_equal [:closed, "/orders/:id", :overflow], @observer.named(:closed).first.first(3)
  end

  def test_without_an_observer_streams_run_with_the_null_observer
    app = build_app

    io = StreamAppSupport::FakeIO.new
    app.call(env_for("/ticks"))[2].call(io)

    assert_same Boto::Stream::NullObserver, app.stream_observer
    assert_includes io.text, "event: boto.end"
  end
end
