# frozen_string_literal: true

require "test_helper"

# An action that declares `event` gets the DOM event that fired it, read as untrusted input (see View::Event).
class ComponentActionEventTest < Minitest::Test
  class Gallery < Boto::Component
    selector "gallery-test"
    state :picked, String, default: ""

    action def choose(event) = self.picked = event.target.id.to_s

    action def reset = self.picked = ""
  end

  def test_an_action_that_declares_the_event_is_marked
    assert Gallery.definition.action_event?(:choose)
    refute Gallery.definition.action_event?(:reset)
  end

  def test_an_action_takes_only_the_event_as_positional_parameter
    error = assert_raises(ArgumentError) { Class.new(Boto::Component) { action def pick(item) = item } }

    assert_includes error.message, "takes only the event as a positional parameter"
    assert_raises(ArgumentError) { Class.new(Boto::Component) { action def pick(_event, item) = item } }
  end

  def test_the_event_is_built_from_the_fields_the_browser_sent
    event = Boto::View::Event.from(
      "type" => "click", "value" => "3", "checked" => true, "key" => "Enter", "ctrl" => false, "shift" => true,
      "alt" => false, "meta" => false, "x" => 10, "y" => 20.6, "button" => 0,
      "target" => { "id" => "row-3", "name" => "qty", "tag" => "button", "data" => { "id" => "3" } }
    )

    assert_equal "click", event.type
    assert_equal "3", event.value
    assert_equal true, event.checked
    assert_equal "Enter", event.key
    assert_equal [false, true], [event.ctrl, event.shift]
    assert_equal [10, 21, 0], [event.x, event.y, event.button]
    assert_equal "row-3", event.target.id
    assert_equal({ id: "3" }, event.target.data)
    assert_predicate event.target.data, :frozen?
  end

  def test_a_field_of_the_wrong_type_is_nil_and_nothing_raises
    event = Boto::View::Event.from("type" => 5, "checked" => "yes", "x" => "10", "y" => Float::INFINITY,
                                   "target" => "row")

    assert_nil event.type
    assert_nil event.checked
    assert_nil event.x
    assert_nil event.y
    assert_nil event.target.id
    assert_empty event.target.data
  end

  def test_a_missing_or_non_object_event_has_all_fields_nil
    event = Boto::View::Event.from(nil)

    assert_nil event.type
    assert_nil event.target.id
    assert_empty event.target.data
  end

  def test_a_value_too_big_is_nil_but_a_textarea_value_keeps_the_larger_limit
    assert_nil Boto::View::Event.from("type" => "x" * 1025).type
    assert_nil Boto::View::Event.from("value" => "x" * (Boto::Web::Untrusted::MAX_VALUE + 1)).value
    assert_equal "x" * 2000, Boto::View::Event.from("value" => "x" * 2000).value
  end

  # The first 32 pairs are read; among them the value too big and the number are dropped.
  def test_data_reads_at_most_32_pairs_and_drops_the_invalid_ones
    data = { "huge" => "x" * 1025, "number" => 7 }.merge((1..40).to_h { ["k#{it}", "v"] })
    kept = Boto::View::Event.from("target" => { "data" => data }).target.data

    assert_equal 30, kept.size
    assert_equal "v", kept[:k1]
    refute_includes kept.keys, :huge
    refute_includes kept.keys, :number
    refute_includes kept.keys, :k31
  end

  # The browser's dataset is camelCase: itemId is the data-item-id attribute, read as :item_id.
  def test_data_keys_become_snake_case_symbols
    data = { "itemId" => "9", "id" => "3", "item-id" => "x", "under_score" => "y", "a" * 65 => "z" }
    kept = Boto::View::Event.from("target" => { "data" => data }).target.data

    assert_equal({ item_id: "9", id: "3" }, kept)
    assert_predicate kept, :frozen?
  end
end
