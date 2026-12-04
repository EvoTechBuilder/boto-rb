# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

# Named outside Commands: any constant there is listed as a command by the runner.
class Boto::CLI::CheckPubSubWarningsTest < Minitest::Test
  include CheckCommandHelpers

  STREAM_MESSAGE = format(Boto::CLI::Warnings::StreamPubSub::MESSAGE, project: "orders")

  PUB_SUB_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :pubsub
    end
  RUBY

  PUB_SUB_STORE_PLUGINS = <<~RUBY
    Boto::Plugin.configure do |plugin|
      plugin.use :pubsub, store: Boto::PubSub::MemoryStore.new
    end
  RUBY

  TICK_SCHEMA = <<~RUBY
    class Orders::Tick < Boto::Schema
      field :n, Integer
    end
  RUBY

  TICKS_ENDPOINT = <<~RUBY
    class Orders::Ticks < Boto::Endpoint
      get "/ticks"
      events tick: Orders::Tick

      def call = {}
    end
  RUBY

  def test_endpoint_with_events_without_pubsub_warns_without_failing
    Dir.mktmpdir do |cwd|
      write_streaming_orders(cwd)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_equal "#{STREAM_MESSAGE}\n", err
    end
  end

  def test_endpoint_with_events_and_pubsub_does_not_warn
    Dir.mktmpdir do |cwd|
      write_streaming_orders(cwd)
      write(cwd, "apps/orders/config/plugins.rb", PUB_SUB_PLUGINS)

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      refute_includes err, STREAM_MESSAGE
    end
  end

  def test_pubsub_without_store_warns_when_production_has_several_processes
    Dir.mktmpdir do |cwd|
      write_pub_sub_orders(cwd, PUB_SUB_PLUGINS, processes: "2")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "#{memory_message("2")}\n", err
    end
  end

  def test_pubsub_without_store_warns_when_production_runs_auto_processes
    Dir.mktmpdir do |cwd|
      write_pub_sub_orders(cwd, PUB_SUB_PLUGINS, processes: "auto")

      _status, _out, err = check_result(cwd)

      assert_includes err, memory_message("auto")
    end
  end

  def test_pubsub_without_store_does_not_warn_with_a_single_process
    Dir.mktmpdir do |cwd|
      write_pub_sub_orders(cwd, PUB_SUB_PLUGINS, processes: "1")

      _status, _out, err = check_result(cwd)

      refute_includes err, "BOTO_PROCESSES"
    end
  end

  def test_pubsub_without_store_does_not_warn_without_the_variable
    Dir.mktmpdir do |cwd|
      write_pub_sub_orders(cwd, PUB_SUB_PLUGINS)

      _status, _out, err = check_result(cwd)

      assert_empty err
    end
  end

  def test_pubsub_with_explicit_store_does_not_warn_with_several_processes
    Dir.mktmpdir do |cwd|
      write_pub_sub_orders(cwd, PUB_SUB_STORE_PLUGINS, processes: "2")

      _status, _out, err = check_result(cwd)

      refute_includes err, "BOTO_PROCESSES"
    end
  end

  private

  def memory_message(value)
    format(Boto::CLI::Warnings::MemoryPubSub::MESSAGE, project: "orders", value: value)
  end

  def write_streaming_orders(cwd)
    write_solution(cwd)
    write(cwd, "apps/orders/src/schemas/tick.rb", TICK_SCHEMA)
    write(cwd, "apps/orders/src/endpoints/ticks.rb", TICKS_ENDPOINT)
  end

  def write_pub_sub_orders(cwd, plugins, processes: nil)
    write_solution(cwd)
    write(cwd, "apps/orders/config/plugins.rb", plugins)
    write(cwd, "apps/orders/.env.production", "BOTO_PROCESSES=#{processes}\n") if processes
  end
end
