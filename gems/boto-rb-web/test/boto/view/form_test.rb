# frozen_string_literal: true

require "test_helper"

class ViewFormTest < Minitest::Test
  class AddressSchema < Boto::Schema
    field :street, String
  end

  class DishSchema < Boto::Schema
    field :name, String, max: 80
    field :quantity, Integer, min: 1, max: 120
    field :tags, [String], required: false
    field :address, AddressSchema, required: false
  end

  class SecretSchema < Boto::Schema
    field :name, String
    field :api_key, String
  end

  class CreateDish < Boto::Endpoint
    post "/dishes"
    body DishSchema
  end

  class FetchDishes < Boto::Endpoint
    get "/dishes"
    body DishSchema
  end

  class NoBodyEndpoint < Boto::Endpoint
    post "/dishes/none"
  end

  class SecretEndpoint < Boto::Endpoint
    post "/secrets"
    body SecretSchema
  end

  class DishView < Boto::View
    form :dish, CreateDish
  end

  class SessionDishView < Boto::View
    form :dish, CreateDish, store: :session
  end

  def test_each_scalar_field_becomes_a_state_of_the_field_type
    states = DishView.definition.states

    assert_equal 3, states[:quantity].coerce("3")
    assert_raises(Boto::Types::Invalid) { states[:quantity].coerce("200") }
    refute states[:quantity].required
    assert_equal "Dish", states[:name].coerce("Dish")
  end

  def test_each_field_gets_an_error_state_and_the_form_gets_its_errors
    states = DishView.definition.states

    assert_equal String, states[:quantity_error].declared_type
    refute states[:quantity_error].required
    assert_equal [String], states[:dish_errors].declared_type
  end

  def test_the_view_starts_with_empty_fields_and_no_errors
    view = DishView.build(nil)

    assert_nil view.quantity
    assert_nil view.name_error
    assert_equal [], view.dish_errors
  end

  def test_a_written_field_is_coerced_by_its_type
    view = DishView.build(nil)
    view.quantity = "7"

    assert_equal 7, view.quantity
  end

  def test_lists_and_nested_schemas_are_ignored
    states = DishView.definition.states

    refute states.key?(:tags)
    refute states.key?(:tags_error)
    refute states.key?(:address)
    refute states.key?(:address_error)
  end

  def test_the_store_is_passed_to_the_field_states_only
    states = SessionDishView.definition.states

    assert_equal :session, states[:name].store
    assert_equal :session, states[:quantity].store
    assert_nil states[:quantity_error].store
    assert_nil states[:dish_errors].store
  end

  def test_the_form_keeps_its_endpoint_and_is_found_by_name
    form = DishView.definition.forms.fetch(:dish)

    assert_equal CreateDish, form.endpoint
    assert_equal %i[name quantity], form.fields.map(&:name)
  end

  def test_a_field_named_like_a_secret_is_refused
    error = assert_raises(ArgumentError) { Class.new(Boto::View) { form :login, SecretEndpoint } }

    assert_includes error.message, "api_key"
  end

  def test_an_endpoint_without_body_is_refused
    error = assert_raises(ArgumentError) { Class.new(Boto::View) { form :dish, NoBodyEndpoint } }

    assert_includes error.message, "has no body"
  end

  def test_a_get_endpoint_is_refused
    error = assert_raises(ArgumentError) { Class.new(Boto::View) { form :dish, FetchDishes } }

    assert_includes error.message, "answers GET"
  end

  def test_a_name_already_declared_is_refused
    error = assert_raises(ArgumentError) do
      Class.new(Boto::View) do
        state :quantity, Integer
        form :dish, CreateDish
      end
    end

    assert_includes error.message, "quantity is already declared"
  end
end
