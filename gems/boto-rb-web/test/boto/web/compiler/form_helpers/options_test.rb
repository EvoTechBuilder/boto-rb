# frozen_string_literal: true

require "test_helper"
require "support/templates/form_helpers_dish"
require "support/view_builder"

# The <option>s of a select: a constant read at boot (a Hash, pairs or values), or a state the browser loops over.
class FormHelpersOptionsTest < Minitest::Test
  include ViewBuilder

  BY_HASH = { "main" => "Prato principal", "<b>" => "A & B" }.freeze
  BY_PAIRS = [["main", "Prato principal"]].freeze
  BY_VALUES = %w[a b].freeze
  GROUPED = { "<b>" => { "apple" => "Maçã" }, "A & B" => { "grape" => "Uva" } }.freeze
  MIXED = { "Frutas" => { "apple" => "Maçã" }, "outro" => "Outro" }.freeze
  NESTED = { "Frutas" => { "fig" => { "deep" => "Figo" } } }.freeze
  NOT_A_LIST = 3

  class SupplierSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class OrderSchema < Boto::Schema
    field :category, String, required: false
    field :supplier_id, Integer, required: false
  end

  class OrderEndpoint < Boto::Endpoint
    post "/orders"
    body OrderSchema
  end

  class OrderView < Boto::View
    form :order, OrderEndpoint
    state :suppliers, [SupplierSchema], default: []

    action def save; end
  end

  def test_a_hash_gives_each_value_and_its_label_escaped
    assert_includes select_html("category, BY_HASH"),
                    %(<option value="main">Prato principal</option><option value="&lt;b&gt;">A &amp; B</option>)
  end

  def test_pairs_give_the_value_and_the_label
    assert_includes select_html("category, BY_PAIRS"), %(<option value="main">Prato principal</option>)
  end

  def test_plain_values_are_their_own_labels
    assert_includes select_html("category, BY_VALUES"), %(<option value="a">a</option><option value="b">b</option>)
  end

  def test_a_hash_inside_a_hash_is_an_optgroup_with_its_label_escaped
    assert_includes select_html("category, GROUPED"),
                    %(<optgroup label="&lt;b&gt;"><option value="apple">Maçã</option></optgroup>) +
                    %(<optgroup label="A &amp; B"><option value="grape">Uva</option></optgroup>)
  end

  def test_an_optgroup_and_a_plain_option_can_mix
    assert_includes select_html("category, MIXED"),
                    %(<optgroup label="Frutas"><option value="apple">Maçã</option></optgroup>) +
                    %(<option value="outro">Outro</option>)
  end

  def test_a_prompt_comes_before_the_optgroups
    assert_includes select_html(%(category, MIXED, prompt: "Escolha")),
                    %(<option value="">Escolha</option><optgroup label="Frutas">)
  end

  def test_an_optgroup_takes_one_level_of_options
    assert_refused("category, NESTED", "an optgroup takes one level of options")
  end

  def test_a_prompt_is_the_first_option_with_no_value
    assert_includes select_html(%(category, BY_VALUES, prompt: "Escolha")),
                    %(<option value="">Escolha</option><option value="a">a</option>)
  end

  def test_a_state_loops_over_its_items_with_value_and_label
    expected = %(<% suppliers.each do |item| %><option [attr.value]="item.id"><%= item.name %></option><% end %>)

    assert_includes select_html("supplier_id, suppliers, value: :id, label: :name"), expected
  end

  def test_the_select_takes_the_attributes_of_the_control_and_not_its_own_options
    html = select_html(%(category, BY_VALUES, prompt: "Escolha", class: "wide"))

    assert_includes html, %(<select name="category" id="order_category" [(model)]="category")
    assert_includes html, %(class="wide">)
    refute_includes html, "prompt="
  end

  def test_a_state_needs_its_value_and_its_label
    assert_refused("supplier_id, suppliers, value: :id", "a select of a state needs label: the name of a field")
  end

  def test_the_value_of_a_state_must_be_a_field_name
    assert_refused(%(supplier_id, suppliers, value: :"id x", label: :name), "value: takes the name of a field")
  end

  def test_a_constant_that_is_not_defined_is_refused
    assert_refused("category, MISSING", "MISSING is not a constant")
  end

  def test_a_constant_that_is_not_a_list_is_refused
    assert_refused("category, NOT_A_LIST", "NOT_A_LIST is not a Hash or an Array")
  end

  def test_the_error_carries_the_file_and_the_line
    error = assert_raises(Boto::Web::Compiler::Error) { rewrite(in_form(%(<%= f.select :category, MISSING %>))) }

    assert_includes error.message, "dish.html.erb:1: MISSING is not a constant"
  end

  def test_a_select_renders_its_options_on_the_server
    html = Boto::Component.render(build_view(FormHelpersFixture::Views::Dish))

    assert_includes html, %(<option value="">Escolha</option>)
    assert_includes html, %(<option value="dessert">Sobremesa</option>)
  end

  private

  def select_html(arguments) = rewrite(in_form(%(<%= f.select :#{arguments} %>)))

  def rewrite(source)
    Boto::Web::Compiler::FormHelpers.rewrite(source, path: "dish.html.erb", view: OrderView)
  end

  def in_form(body) = %(<%= form :order, submit: :save do |f| %>#{body}<% end %>)

  def assert_refused(arguments, message)
    error = assert_raises(Boto::Web::Compiler::Error) { select_html(arguments) }

    assert_includes error.message, message
  end
end
