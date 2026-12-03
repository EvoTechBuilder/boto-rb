# frozen_string_literal: true

require "test_helper"

module PluginLifecycleFakes
  # Records each lifecycle call, by name, into the events list the test holds.
  class Recorder
    def self.plugin_name = :recorder

    attr_reader :name

    def initialize(name, events)
      @name = name
      @events = events
    end

    def attach(_app) = @events << [:attach, @name]
    def start = @events << [:start, @name]
    def stop = @events << [:stop, @name]
    def drain = @events << [:drain, @name]
  end

  class FailingStart < Recorder
    def self.plugin_name = :failing

    def start = raise("boom")
  end

  class FailingStop < Recorder
    def stop = raise("no stop")
  end
end

class Boto::AppPluginLifecycleTest < Minitest::Test
  def setup
    @events = []
    @logged = []
  end

  def test_stop_before_start_does_nothing
    lifecycle_with(recorder(:a)).stop

    assert_empty @events
  end

  def test_start_attaches_then_starts_each_plugin_once
    lifecycle = lifecycle_with(recorder(:a), recorder(:b))
    lifecycle.start(:the_app)
    lifecycle.start(:the_app)

    assert_equal [[:attach, :a], [:attach, :b], [:start, :a], [:start, :b]], @events
  end

  def test_stop_runs_in_reverse_order
    lifecycle = lifecycle_with(recorder(:a), recorder(:b))
    lifecycle.start(:the_app)
    lifecycle.stop

    assert_equal [[:stop, :b], [:stop, :a]], @events.last(2)
  end

  def test_drain_tells_each_plugin_once
    lifecycle = lifecycle_with(recorder(:a), recorder(:b))
    lifecycle.drain!
    lifecycle.drain!

    assert_equal [[:drain, :a], [:drain, :b]], @events
  end

  def test_failing_start_stops_the_started_plugins_and_raises_boot_error
    lifecycle = lifecycle_with(recorder(:a), PluginLifecycleFakes::FailingStart.new(:f, @events))

    error = assert_raises(Boto::App::BootError) { lifecycle.start(:the_app) }

    assert_equal "plugin :failing failed to start: RuntimeError: boom", error.message
    assert_includes @events, [:stop, :a]
  end

  def test_failing_stop_is_logged_not_raised
    lifecycle = lifecycle_with(PluginLifecycleFakes::FailingStop.new(:x, @events))
    lifecycle.start(:the_app)
    lifecycle.stop

    assert_equal ["no stop"], @logged.map(&:message)
  end

  def test_plugins_include_the_auth_of_an_endpoint_that_is_not_declared
    declared = recorder(:a)
    auth = recorder(:auth)
    lifecycle = lifecycle_with(declared, auth_by_endpoint: { Object => auth })

    assert_equal [declared, auth], lifecycle.plugins
  end

  private

  def recorder(name) = PluginLifecycleFakes::Recorder.new(name, @events)

  def lifecycle_with(*plugins, auth_by_endpoint: {})
    Boto::App::PluginLifecycle.new(
      global_plugins: plugins, endpoint_plugins: [], auth_by_endpoint: auth_by_endpoint,
      log_error: ->(error) { @logged << error }
    )
  end
end
