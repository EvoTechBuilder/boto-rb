# frozen_string_literal: true

require "test_helper"
require "support/telemetry_test_support"
require "boto/database"

class SqlSpansTest < Minitest::Test
  include TelemetryTestSupport

  def setup
    @pool = Boto::Orm.connect("sqlite::memory:")
    Boto::Database::QueryHook.watch(@pool)
    @pool.execute("CREATE TABLE users (id INTEGER PRIMARY KEY)")
    @pool.execute("INSERT INTO users (id) VALUES (42)")
    @delivery = ManualDelivery.new
    @agent = build_agent(sample: 1, delivery: @delivery)
    @agent.start
  end

  def teardown
    @agent.stop
    Boto::Database::QueryHook.unwatch(@pool)
    @pool.disconnect
  end

  def sql_spans(batch)
    batch[:traces].first[:spans].select { |span| span[:kind] == "sql" }
  end

  def test_each_statement_of_a_sampled_request_adds_a_normalized_sql_span
    @agent.request(request_env, ->(_env) { @pool.select("SELECT id FROM users WHERE id = 42") && [200, {}, []] })
    @agent.flush

    spans = sql_spans(@delivery.last)
    assert_equal 1, spans.size
    assert_match(/FROM users/, spans.first[:name])
    assert_includes spans.first[:name], "?"
    refute_includes spans.first[:name], "42"
  end

  def test_a_statement_outside_a_request_is_not_recorded
    @pool.select("SELECT COUNT(*) FROM users")
    @agent.flush

    assert_empty @delivery.last[:traces]
  end

  def test_the_hook_is_dropped_when_the_last_agent_stops
    assert_predicate Boto::Database::QueryHook, :subscribed?

    @agent.stop
    refute_predicate Boto::Database::QueryHook, :subscribed?
    @agent.start
  end

  def test_two_agents_share_one_subscription_until_both_stop
    other = build_agent(sample: 1)
    other.start
    other.stop
    assert_predicate Boto::Database::QueryHook, :subscribed?
  end
end
