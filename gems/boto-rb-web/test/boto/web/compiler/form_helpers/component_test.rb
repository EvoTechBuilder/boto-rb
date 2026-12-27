# frozen_string_literal: true

require "test_helper"
require "support/templates/form_kit_button"
require "support/templates/form_kit_field"
require "support/templates/form_kit_plain"
require "support/templates/form_kit_select"
require "support/templates/form_kit_static"
require "support/templates/form_kit_wrapper"

# The form helpers with as: "selector": the field is drawn by a component, with its model and the props it declares,
# or, without a model, the native element goes inside the component's <%= content %>.
class FormHelpersComponentTest < Minitest::Test
  class KitSchema < Boto::Schema
    field :name, String, max: 80
    field :quantity, Integer, min: 1, required: false
    field :category, String
    field :vegan, Boto::Boolean, required: false
  end

  class SupplierSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class KitCreate < Boto::Endpoint
    post "/kits"
    body KitSchema
  end

  class KitView < Boto::View
    CATEGORIES = { "main" => "Prato principal" }.freeze

    form :kit, KitCreate
    state :categories, [String], default: []
    state :suppliers, [SupplierSchema], default: []

    action def save; end
  end

  REGISTRY = Boto::Web::Registry.new(
    components: [FormKitField, FormKitSelect, FormKitButton, FormKitPlain, FormKitStatic, FormKitWrapper]
  )

  OPEN = %(<%= form :kit, submit: :save do |f| %>)
  CLOSE = "<% end %>"

  def test_the_field_is_a_tag_bound_to_its_state_with_the_props_it_declares
    assert_includes rewrite(in_form(%(<%= f.input :name, as: "boto-kit-field" %>))),
                    %(<boto-kit-field [(model)]="name" name="name" id="kit_name" maxlength="80" [required]="true" ) +
                    %([error]="name_error"></boto-kit-field>)
  end

  def test_a_prop_the_component_does_not_declare_is_left_out
    html = rewrite(in_form(%(<%= f.input :quantity, as: "boto-kit-field" %>)))

    refute_includes html, "min"
    refute_includes html, "pattern"
  end

  def test_the_error_is_bound_to_the_error_state_of_the_field
    assert_includes rewrite(in_form(%(<%= f.input :name, as: "boto-kit-field" %>))), %([error]="name_error")
  end

  def test_the_options_of_a_select_are_a_constant_or_a_state
    assert_includes rewrite(in_form(%(<%= f.select :category, CATEGORIES, as: "boto-kit-select" %>))),
                    %(<boto-kit-select [(model)]="category" [options]="CATEGORIES"></boto-kit-select>)
    assert_includes rewrite(in_form(%(<%= f.select :category, categories, as: "boto-kit-select" %>))),
                    %([options]="categories")
  end

  def test_a_select_needs_its_options
    assert_refused(in_form(%(<%= f.select :category, as: "boto-kit-select" %>)), "f.select needs the options")
  end

  def test_the_text_of_submit_is_the_content_of_its_component
    assert_includes rewrite(in_form(%(<%= f.submit "Salvar", as: "boto-kit-button" %>))),
                    "<boto-kit-button>Salvar</boto-kit-button>"
  end

  def test_submit_needs_a_content_in_its_component
    assert_refused(in_form(%(<%= f.submit "Salvar", as: "boto-kit-plain" %>)), "has no <%= content %>")
  end

  def test_a_checkbox_takes_no_text_with_a_component
    assert_refused(in_form(%(<%= f.checkbox :vegan, "Vegetariano", as: "boto-kit-field" %>)), "takes no text")
  end

  def test_the_selector_must_be_a_component
    assert_refused(in_form(%(<%= f.input :name, as: "boto-nope" %>)), %(as: "boto-nope" is not a component))
  end

  def test_a_field_needs_a_component_with_a_model_or_a_content
    assert_refused(in_form(%(<%= f.input :name, as: "boto-kit-static" %>)),
                   "as: boto-kit-static has no model and no <%= content %>, so it cannot take a field")
  end

  def test_a_component_without_a_model_takes_the_native_element_as_its_content
    assert_includes rewrite(in_form(%(<%= f.input :name, as: "boto-kit-wrapper" %>))),
                    %(<boto-kit-wrapper><input )
  end

  def test_the_wrapper_holds_exactly_what_the_native_helper_writes
    assert_wrapped_like_native("input :name")
    assert_wrapped_like_native("textarea :name")
    assert_wrapped_like_native(%(select :category, CATEGORIES, prompt: "Escolha"))
    assert_wrapped_like_native(%(checkbox :vegan, "Vegetariano"))
  end

  def test_the_wrapper_takes_a_select_of_a_state
    assert_wrapped_like_native("select :category, suppliers, value: :id, label: :name")
  end

  def test_the_options_of_the_call_but_as_go_to_the_native_element
    html = rewrite(in_form(%(<%= f.input :name, as: "boto-kit-wrapper", class: "wide" %>)))

    assert_includes html, %(class="wide">)
    refute_includes html, %( as="boto-kit-wrapper")
  end

  def test_the_error_carries_the_file_and_the_line
    error = assert_raises(Boto::Web::Compiler::Error) do
      rewrite("#{OPEN}\n\n<%= f.input :name, as: \"boto-nope\" %>#{CLOSE}")
    end

    assert_includes error.message, "dish.html.erb:3: as: \"boto-nope\" is not a component"
  end

  private

  def rewrite(source)
    Boto::Web::Compiler::FormHelpers.rewrite(source, path: "dish.html.erb", view: KitView, registry: REGISTRY)
  end

  def in_form(body) = "#{OPEN}#{body}#{CLOSE}"

  # Unwrapping the component's tag from the output must give back the native helper's output.
  def assert_wrapped_like_native(helper)
    wrapped = rewrite(in_form(%(<%= f.#{helper}, as: "boto-kit-wrapper" %>)))
    native = rewrite(in_form(%(<%= f.#{helper} %>)))

    assert_equal native, wrapped.sub(%r{<boto-kit-wrapper>(.*)</boto-kit-wrapper>}m, '\1')
  end

  def assert_refused(source, message)
    error = assert_raises(Boto::Web::Compiler::Error) { rewrite(source) }

    assert_includes error.message, message
  end
end
