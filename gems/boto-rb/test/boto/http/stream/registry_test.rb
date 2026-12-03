# frozen_string_literal: true

require "test_helper"

class StreamRegistryTest < Minitest::Test
  ROUTE = "/events"

  def new_registry(max_connections: 3, max_per_client: 2)
    Boto::Stream::Registry.new(max_connections: max_connections, max_per_client: max_per_client)
  end

  def test_reserve_refuses_past_max_connections
    registry = new_registry(max_connections: 2, max_per_client: 2)

    assert_kind_of Boto::Stream::Registry::Ticket, registry.reserve(ROUTE, "a")
    assert_kind_of Boto::Stream::Registry::Ticket, registry.reserve(ROUTE, "b")
    assert_equal :max_connections, registry.reserve(ROUTE, "c")
    assert_equal 2, registry.count
  end

  def test_reserve_refuses_a_client_past_max_per_client_without_affecting_others
    registry = new_registry(max_connections: 5, max_per_client: 1)
    registry.reserve(ROUTE, "a")

    assert_equal :max_per_client, registry.reserve(ROUTE, "a")
    assert_kind_of Boto::Stream::Registry::Ticket, registry.reserve(ROUTE, "b")
  end

  def test_client_key_can_be_a_hash
    registry = new_registry(max_connections: 5, max_per_client: 1)
    registry.reserve(ROUTE, { sub: 1 })

    assert_equal :max_per_client, registry.reserve(ROUTE, { sub: 1 })
  end

  def test_release_frees_the_slot
    registry = new_registry(max_connections: 1, max_per_client: 1)
    ticket = registry.reserve(ROUTE, "a")

    registry.release(ticket)

    assert_equal 0, registry.count
    assert_kind_of Boto::Stream::Registry::Ticket, registry.reserve(ROUTE, "a")
  end

  def test_release_is_idempotent_and_never_goes_negative
    registry = new_registry(max_connections: 5, max_per_client: 2)
    ticket = registry.reserve(ROUTE, "a")
    registry.reserve(ROUTE, "a")

    2.times { registry.release(ticket) }

    assert_equal 1, registry.count
    assert_kind_of Boto::Stream::Registry::Ticket, registry.reserve(ROUTE, "a")
    assert_equal :max_per_client, registry.reserve(ROUTE, "a")
  end

  def test_client_key_is_removed_after_its_last_release
    registry = new_registry
    ticket = registry.reserve(ROUTE, "a")

    registry.release(ticket)

    assert_empty registry.instance_variable_get(:@per_client)
  end

  def test_drain_refuses_new_streams
    registry = new_registry
    registry.drain!

    assert_predicate registry, :draining?
    assert_equal :draining, registry.reserve(ROUTE, "a")
  end

  def test_drain_calls_each_closer_once_with_shutdown
    registry = new_registry(max_connections: 5, max_per_client: 5)
    reasons = []
    attach(registry, registry.reserve(ROUTE, "a")) { |reason| reasons << reason }
    attach(registry, registry.reserve(ROUTE, "b")) { |reason| reasons << reason }

    registry.drain!

    assert_equal %i[shutdown shutdown], reasons
  end

  def test_drain_keeps_closing_when_a_closer_raises
    registry = new_registry(max_connections: 5, max_per_client: 5)
    reached = []
    attach(registry, registry.reserve(ROUTE, "a")) { raise "boom" }
    attach(registry, registry.reserve(ROUTE, "b")) { |reason| reached << reason }

    registry.drain!

    assert_equal [:shutdown], reached
  end

  def test_drain_twice_does_not_call_closers_again
    registry = new_registry
    calls = 0
    attach(registry, registry.reserve(ROUTE, "a")) { calls += 1 }

    registry.drain!
    registry.drain!

    assert_equal 1, calls
  end

  def test_fibers_returns_attached_open_fibers_only
    registry = new_registry(max_connections: 5, max_per_client: 5)
    fiber_a = Fiber.new { }
    fiber_b = Fiber.new { }
    ticket_a = registry.reserve(ROUTE, "a")
    registry.attach(ticket_a, fiber_a, ->(_reason) {})
    registry.attach(registry.reserve(ROUTE, "b"), fiber_b, ->(_reason) {})
    registry.reserve(ROUTE, "c")

    assert_equal [fiber_a, fiber_b], registry.fibers

    registry.release(ticket_a)

    assert_equal [fiber_b], registry.fibers
  end

  def test_a_stream_attached_after_the_drain_is_closed_at_once
    registry = new_registry
    ticket = registry.reserve(ROUTE, "a")
    registry.drain!
    reasons = []

    attach(registry, ticket) { |reason| reasons << reason }

    assert_equal [:shutdown], reasons
  end

  private

  def attach(registry, ticket, &closer)
    registry.attach(ticket, Fiber.new { }, closer)
  end
end
