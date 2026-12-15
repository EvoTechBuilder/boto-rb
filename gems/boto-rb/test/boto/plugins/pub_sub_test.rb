# frozen_string_literal: true

require "test_helper"

class Boto::Plugins::PubSubTest < Minitest::Test
  # Records the lifecycle calls it gets, so a test can see the plugin passes them on.
  class RecordingStore
    attr_reader :calls

    def initialize = @calls = []

    def start = record(:start)

    def drain = record(:drain)

    def stop = record(:stop)

    private

    def record(call)
      @calls << call
      self
    end
  end

  def test_is_registered_as_pubsub
    assert_equal :pubsub, Boto::Plugins::PubSub.plugin_name
    assert_same Boto::Plugins::PubSub, Boto::Configuration::PluginLookup.resolve(:pubsub)
  end

  def test_uses_the_store_given_by_option
    store = RecordingStore.new

    assert_same store, build(store: store).store
  end

  def test_creates_its_own_memory_store_without_option
    store = build.store

    assert_instance_of Boto::PubSub::MemoryStore, store
    refute_same store, build.store
  end

  def test_on_publish_error_defaults_to_raise
    assert_equal :raise, build.on_publish_error
  end

  def test_accepts_log_on_publish_error
    assert_equal :log, build(on_publish_error: :log).on_publish_error
  end

  def test_rejects_an_unknown_on_publish_error_at_boot
    error = assert_raises(ArgumentError) { build(on_publish_error: :ignore) }

    assert_equal Boto::Plugins::PubSub::ON_PUBLISH_ERROR_MESSAGE, error.message
  end

  def test_start_drain_and_stop_pass_through_to_the_store
    store = RecordingStore.new
    plugin = build(store: store)

    plugin.start
    plugin.drain
    plugin.stop

    assert_equal %i[start drain stop], store.calls
  end

  # Two projects share one store, so each one's start, drain and stop reaches it: the store must take them all.
  def test_shared_memory_store_takes_lifecycle_calls_from_several_plugins
    store = Boto::PubSub::MemoryStore.new
    plugins = Array.new(2) { build(store: store) }

    plugins.each(&:start)
    plugins.each(&:drain)
    plugins.each(&:stop)
    plugins.each(&:stop)

    refute_predicate store, :available?
    assert_equal 0, store.channel_count
  end

  def test_has_no_request_handling
    refute_predicate build, :handles_requests?
  end

  # Stands for a store whose Redis is down: it reports itself unavailable.
  class DownStore
    def available? = false
  end

  def test_health_check_follows_the_store_availability
    store = Boto::PubSub::MemoryStore.new
    check = build(store: store).health_checks.fetch(:pubsub)

    assert check.call
    store.drain
    refute check.call
  end

  def test_health_check_reports_an_unavailable_store
    check = build(store: DownStore.new).health_checks.fetch(:pubsub)

    refute check.call
  end

  def test_no_health_check_for_a_store_that_does_not_report_availability
    assert_equal({}, build(store: RecordingStore.new).health_checks)
  end

  private

  def build(**)
    Boto::Plugins::PubSub.new(env_name: "test", **)
  end
end
