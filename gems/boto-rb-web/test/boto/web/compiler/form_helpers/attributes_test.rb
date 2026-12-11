# frozen_string_literal: true

require "test_helper"

# The attributes of each field's control, read from the field and the JSON Schema of its type.
class FormHelpersAttributesTest < Minitest::Test
  class AttributesSchema < Boto::Schema
    field :name, String, max: 80, pattern: /\A[a-z]+\z/
    field :quantity, Integer, min: 1, max: 20
    field :price, BigDecimal, precision: 6, scale: 2, min: 0
    field :count, BigDecimal, precision: 4, scale: 0
    field :vegan, Boto::Boolean
    field :serves_on, Date
    field :opens_at, Time, required: false
    field :notes, String, max: 500, required: false
  end

  class AttributesEndpoint < Boto::Endpoint
    post "/attributes"
    body AttributesSchema
  end

  class AttributesView < Boto::View
    form :dish, AttributesEndpoint

    action def save; end
  end

  FORM = AttributesView.definition.forms.fetch(:dish)
  Attributes = Boto::Web::Compiler::FormHelpers::Attributes

  def test_an_integer_is_a_number_with_its_bounds
    attrs = attributes_of(:quantity).input

    assert_equal ["number", 1, 20], attrs.values_at("type", "min", "max")
    refute attrs.key?("step")
  end

  def test_a_decimal_with_scale_two_steps_by_a_hundredth
    attrs = attributes_of(:price).input

    assert_equal ["number", "0.01", 0], attrs.values_at("type", "step", "min")
  end

  def test_a_decimal_with_scale_zero_steps_by_one
    assert_equal "1", attributes_of(:count).input["step"]
  end

  def test_a_boolean_is_a_checkbox_without_required
    attrs = attributes_of(:vegan).checkbox

    assert_equal "checkbox", attrs["type"]
    refute attrs.key?("required")
  end

  def test_a_date_and_a_time_have_their_own_types
    assert_equal "date", attributes_of(:serves_on).input["type"]
    assert_equal "datetime-local", attributes_of(:opens_at).input["type"]
  end

  def test_a_string_has_its_length_and_its_pattern
    attrs = attributes_of(:name).input

    assert_equal ["text", 80, "^[a-z]+$"], attrs.values_at("type", "maxlength", "pattern")
  end

  def test_a_textarea_has_no_type_and_only_its_length
    attrs = attributes_of(:notes).textarea

    refute attrs.key?("type")
    assert_equal 500, attrs["maxlength"]
    refute attrs.key?("pattern")
  end

  def test_every_control_is_bound_to_its_state_and_its_error
    attrs = attributes_of(:quantity).input

    assert_equal ["quantity", "dish_quantity", "quantity", "quantity_error ? true : nil", "dish_quantity-error"],
                 attrs.values_at("name", "id", "[(model)]", "[attr.aria-invalid]", "aria-describedby")
  end

  def test_a_field_that_is_not_required_has_no_required
    refute attributes_of(:notes).input["required"]
  end

  def test_the_attributes_of_the_call_win
    html = rewrite(in_form(%(<%= f.input :quantity, min: 2 %>)))

    assert_includes html, %( min="2")
    refute_includes html, %( min="1")
  end

  def test_required_false_in_the_call_drops_required
    refute_includes rewrite(in_form(%(<%= f.input :name, required: false %>))), " required"
  end

  def test_an_input_renders_its_attributes_in_order
    expected = %(<input name="name" id="dish_name" type="text" maxlength="80" pattern="^[a-z]+$" required) +
               %( [(model)]="name" [attr.aria-invalid]="name_error ? true : nil") +
               %( aria-describedby="dish_name-error" class="input">)

    assert_includes rewrite(in_form(%(<%= f.input :name, class: "input" %>))), expected
  end

  def test_a_textarea_renders_without_a_type
    expected = %(<textarea name="notes" id="dish_notes" maxlength="500" [(model)]="notes") +
               %( [attr.aria-invalid]="notes_error ? true : nil" aria-describedby="dish_notes-error" rows="4">) +
               "</textarea>"

    assert_includes rewrite(in_form(%(<%= f.textarea :notes, rows: 4 %>))), expected
  end

  def test_a_checkbox_wraps_its_input_and_escapes_its_text
    expected = %(<label><input name="vegan" id="dish_vegan" type="checkbox" [(model)]="vegan") +
               %( [attr.aria-invalid]="vegan_error ? true : nil" aria-describedby="dish_vegan-error">) +
               " Vegetariano &amp; &lt;b&gt;</label>"

    assert_includes rewrite(in_form(%(<%= f.checkbox :vegan, "Vegetariano & <b>" %>))), expected
  end

  def test_a_model_written_by_hand_is_refused
    assert_refused(in_form(%(<%= f.input :name, "[(model)]": "x" %>)), "is not an option name")
  end

  private

  def attributes_of(name) = Attributes.new(FORM.fields.find { _1.name == name }, FORM)

  def rewrite(source)
    Boto::Web::Compiler::FormHelpers.rewrite(source, path: "dish.html.erb", view: AttributesView)
  end

  def in_form(body) = %(<%= form :dish, submit: :save do |f| %>#{body}<% end %>)

  def assert_refused(source, message)
    error = assert_raises(Boto::Web::Compiler::Error) { rewrite(source) }

    assert_includes error.message, message
  end
end
