# frozen_string_literal: true

require "test_helper"

class ComponentItemSchema < Boto::Schema
  field :id, Integer
  field :name, String
  field :price, BigDecimal
end

class ComponentCart < Boto::Component
  selector "boto-cart"

  input :customer_id, Integer, required: true

  state :open, Boto::Boolean, default: false
  state :items, [ComponentItemSchema], default: []
  state :count, Integer, default: 0, max: 10
  state :discount, BigDecimal, default: 0
  state :note, String, required: false
  state :pinned, ComponentItemSchema, required: false

  computed def total = items.sum(&:price) - discount

  action def apply_coupon
    self.discount = BigDecimal("10")
  end

  subscribe { "orders:#{customer_id}" }
end

class ComponentCounter < Boto::Component
  state :n, Integer, default: 0

  def mount
    self.n = n + 1
  end
end

class ComponentLabel < Boto::Component
  input :title, String
end

class ComponentItemList < Boto::Component
  input :items, [ComponentItemSchema]
  input :pinned, ComponentItemSchema
end

class ComponentTest < Minitest::Test
  def item_attrs(id: 1, price: "10.5")
    { id:, name: "pen", price: }
  end

  def test_build_coerces_input_and_applies_defaults
    cart = ComponentCart.build(customer_id: "3")

    assert_equal 3, cart.customer_id
    assert_equal 0, cart.count
    assert_equal BigDecimal("0"), cart.discount
    assert_equal false, cart.open
  end

  def test_default_list_is_not_shared_between_instances
    first = ComponentCart.build(customer_id: 1)
    second = ComponentCart.build(customer_id: 1)
    first.items << ComponentItemSchema.coerce(item_attrs)

    assert_empty second.items
    refute_same first.items, second.items
  end

  def test_invalid_assignment_raises_invalid
    cart = ComponentCart.build(customer_id: 1)

    assert_raises(Boto::Types::Invalid) { cart.count = "abc" }
    assert_raises(Boto::Types::Invalid) { cart.count = 11 }
    assert_equal 0, cart.count
  end

  def test_nil_is_accepted_only_when_not_required
    cart = ComponentCart.build(customer_id: 1)

    cart.note = nil
    assert_nil cart.note
    assert_raises(Boto::Types::Invalid) { cart.count = nil }
  end

  def test_schema_instance_is_kept_without_coercion
    item = ComponentItemSchema.coerce(item_attrs)
    cart = ComponentCart.build(customer_id: 1, items: [item], pinned: item)

    assert_same item, cart.items.first
    assert_same item, cart.pinned
  end

  def test_action_is_only_the_marked_method
    assert ComponentCart.action?(:apply_coupon)
    refute ComponentCart.action?(:total)
    refute ComponentCart.action?(:mount)
  end

  def test_emit_accumulates_events
    cart = ComponentCart.build(customer_id: 1)
    cart.emit(:checked_out, order_id: 1)
    cart.emit(:checked_out, order_id: 2)

    assert_equal [{ name: :checked_out, data: { order_id: 1 } }, { name: :checked_out, data: { order_id: 2 } }],
                 cart.events
  end

  def test_computed_reads_the_state
    cart = ComponentCart.build(customer_id: 1, items: [item_attrs(price: "10"), item_attrs(id: 2, price: "5")])
    cart.discount = BigDecimal("3")

    assert_equal BigDecimal("12"), cart.total
  end

  def test_changed_states_lists_only_writes_after_build
    cart = ComponentCart.build(customer_id: 1, note: "hi")
    assert_empty cart.changed_states

    cart.count = 2
    cart.count = 3
    assert_equal [:count], cart.changed_states

    cart.clear_changes!
    assert_empty cart.changed_states
  end

  def test_name_repeated_between_state_and_action_raises
    error = assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        state :total, Integer
        action :total
      end
    end

    assert_match(/total/, error.message)
  end

  def test_name_repeated_between_input_and_computed_raises
    assert_raises(ArgumentError) do
      Class.new(Boto::Component) do
        input :id, Integer
        computed :id
      end
    end
  end

  def test_unknown_attribute_raises
    assert_raises(ArgumentError) { ComponentCart.build(customer_id: 1, bogus: 2) }
  end

  def test_missing_required_input_raises
    assert_raises(ArgumentError) { ComponentCart.build }
  end

  def test_missing_optional_input_is_nil
    assert_nil ComponentLabel.build.title
  end

  # A parent passes the schema instances of its own state to a child's input.
  def test_schema_instances_are_kept_in_an_input
    item = ComponentItemSchema.coerce(item_attrs)
    list = ComponentItemList.build(items: [item], pinned: item)

    assert_same item, list.items.first
    assert_same item, list.pinned
  end

  def test_optional_input_is_coerced_when_given
    assert_equal "Cart", ComponentLabel.build(title: "Cart").title
  end

  def test_default_refresh_calls_mount
    counter = ComponentCounter.build

    assert_equal 1, counter.n
    counter.refresh
    assert_equal 2, counter.n
  end

  def test_channels_evaluates_the_subscribe_block
    assert_equal ["orders:7"], ComponentCart.build(customer_id: 7).channels
    assert_empty ComponentCounter.build.channels
  end

  def test_definition_exposes_states_and_inputs
    state = ComponentCart.definition.states.fetch(:count)

    assert_equal :count, state.name
    assert_kind_of Boto::Types::Scalar, state.type
    assert_equal Integer, state.declared_type
    assert_equal 0, state.default
    assert state.required
    refute state.readonly
    assert_equal [:customer_id], ComponentCart.definition.inputs.keys
  end

  def test_prop_coerces_and_reads_without_a_writer
    label = Class.new(Boto::Component) { prop :title, String }
    instance = label.build(title: "Cart")

    assert_equal "Cart", instance.title
    assert_nil label.build.title
    refute_respond_to instance, :title=
    assert_empty label.definition.deprecated_inputs
  end

  def test_required_prop_raises_naming_the_prop
    cart = Class.new(Boto::Component) { prop :customer_id, Integer, required: true }
    error = assert_raises(ArgumentError) { cart.build }

    assert_equal "missing prop: customer_id", error.message
  end

  def test_input_is_an_alias_of_prop_that_records_its_declaration
    line = __LINE__ + 2
    label = Class.new(Boto::Component) do
      input :title, String
    end

    assert_equal "Cart", label.build(title: "Cart").title
    assert_equal [{ name: :title, path: __FILE__, line: }], label.definition.deprecated_inputs.map(&:to_h)
  end

  def test_component_has_no_route_dsl
    refute Boto::Component.respond_to?(:get)
    refute Boto::Component.respond_to?(:param)
    refute Boto::Component.respond_to?(:layout)
  end
end
